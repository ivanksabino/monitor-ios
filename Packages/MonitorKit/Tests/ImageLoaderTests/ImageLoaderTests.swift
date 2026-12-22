import Foundation
@testable import ImageLoader
import Network
import SwiftUI
import Testing
import TestSupport
import UIKit

@Suite("ImageLoader: downsampling, cache em memória, dedup, prioridade e prefetch")
struct ImageLoaderTests {
    private let url = URL(string: "https://imagens.monitorcidadao.invalid/avatar/cam-1001.png")!

    // MARK: - Downsampling

    @Test("Reduz para o lado maior pedido, mantendo a proporção")
    func downsamplingMantemProporcao() throws {
        let png = Self.png(width: 400, height: 200)
        let image = try #require(ImageDownsampler.downsample(png, maxPixelSize: 100))
        let cgImage = try #require(image.cgImage)
        #expect(cgImage.width == 100)
        #expect(cgImage.height == 50)
    }

    @Test("Bytes que não são imagem devolvem nil")
    func downsamplingDeLixo() {
        #expect(ImageDownsampler.downsample(Data("não é imagem".utf8), maxPixelSize: 100) == nil)
    }

    @Test("Carrega pela rede e entrega a imagem já reduzida")
    func carregaReduzida() async throws {
        let transport = ControllableTransport()
        let loader = ImageLoader(transport: transport)

        async let image = loader.image(for: url, maxPixelSize: 64)
        try await transport.waitForPending(1)
        let call = try #require(await transport.pendingCalls.first)
        await transport.respond(to: call.id, body: Self.png(width: 256, height: 256))

        let cgImage = try #require(try await image.cgImage)
        #expect(cgImage.width == 64)
        #expect(call.priority == .alta)
        #expect(call.request.url == url)
    }

    // MARK: - Cache e dedup

    @Test("Segunda carga da mesma URL e tamanho sai da memória, sem rede")
    func cacheEmMemoria() async throws {
        let transport = ControllableTransport()
        let loader = ImageLoader(transport: transport)

        async let first = loader.image(for: url, maxPixelSize: 32)
        try await transport.waitForPending(1)
        await transport.respond(to: try #require(await transport.pendingCalls.first).id, body: Self.png(width: 64, height: 64))
        _ = try await first

        let second = try await loader.image(for: url, maxPixelSize: 32)
        #expect(second.cgImage?.width == 32)
        #expect(await transport.calls.count == 1)
        #expect(await loader.cachedImage(for: url, maxPixelSize: 32) != nil)
        #expect(await loader.cachedImage(for: url, maxPixelSize: 16) == nil)
    }

    @Test("removeAll esvazia a memória e o URLCache em disco do transporte (Apagar dados deste aparelho)")
    func removeAll() async throws {
        let transport = ControllableTransport()
        let loader = ImageLoader(transport: transport)
        async let first = loader.image(for: url, maxPixelSize: 32)
        try await transport.waitForPending(1)
        await transport.respond(to: try #require(await transport.pendingCalls.first).id, body: Self.png(width: 64, height: 64))
        _ = try await first
        await loader.removeAll()
        #expect(await loader.cachedImage(for: url, maxPixelSize: 32) == nil)

        // Transporte de verdade: a resposta guardada no URLCache some.
        let disco = ImageLoader.makeTransport(memoryCapacity: 1024 * 1024, diskCapacity: 0, cacheDirectoryName: nil)
        let cache = try #require(disco.session.configuration.urlCache)
        let request = URLRequest(url: url)
        let resposta = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        cache.storeCachedResponse(CachedURLResponse(response: resposta, data: Data([1, 2, 3])), for: request)
        #expect(cache.cachedResponse(for: request) != nil)
        await ImageLoader(transport: disco).removeAll()
        #expect(cache.cachedResponse(for: request) == nil)
    }

    @Test("Duas cargas simultâneas da mesma URL viram um download só")
    func dedupDeDownload() async throws {
        let transport = ControllableTransport()
        let loader = ImageLoader(transport: transport)

        async let a = loader.image(for: url, maxPixelSize: 32)
        async let b = loader.image(for: url, maxPixelSize: 48)
        try await transport.waitForPending(1)
        try await Task.sleep(for: .milliseconds(50))   // dá tempo da segunda carga se juntar
        let pendentes = await transport.pendingCalls
        #expect(pendentes.count == 1)

        await transport.respond(to: try #require(pendentes.first).id, body: Self.png(width: 96, height: 96))
        let (imageA, imageB) = try await (a, b)
        #expect(imageA.cgImage?.width == 32)
        #expect(imageB.cgImage?.width == 48)
        #expect(await transport.calls.count == 1)
    }

    // MARK: - Erros

    @Test("Status fora de 2xx vira ImageLoaderError.http")
    func erroHTTP() async throws {
        let transport = ControllableTransport()
        let loader = ImageLoader(transport: transport)

        let target = url
        let image = Task { try await loader.image(for: target, maxPixelSize: 32) }
        try await transport.waitForPending(1)
        await transport.respond(to: try #require(await transport.pendingCalls.first).id, status: 404, body: Data())

        await #expect(throws: ImageLoaderError.http(status: 404)) { try await image.value }
    }

    @Test("Resposta que não é imagem vira ImageLoaderError.decodificacao")
    func erroDecodificacao() async throws {
        let transport = ControllableTransport()
        let loader = ImageLoader(transport: transport)

        let target = url
        let image = Task { try await loader.image(for: target, maxPixelSize: 32) }
        try await transport.waitForPending(1)
        await transport.respond(to: try #require(await transport.pendingCalls.first).id, body: Data("{}".utf8))

        await #expect(throws: ImageLoaderError.decodificacao) { try await image.value }
    }

    @Test("Sem rede vira ImageLoaderError.rede(.semRede)")
    func erroDeRede() async throws {
        let transport = ControllableTransport()
        let loader = ImageLoader(transport: transport)

        let target = url
        let image = Task { try await loader.image(for: target, maxPixelSize: 32) }
        try await transport.waitForPending(1)
        await transport.fail(try #require(await transport.pendingCalls.first).id, with: .notConnectedToInternet)

        await #expect(throws: ImageLoaderError.rede(.semRede)) { try await image.value }
    }

    // MARK: - Prefetch

    @Test("Prefetch baixa em prioridade utilidade e deixa a imagem em memória")
    func prefetchEmUtilidade() async throws {
        let transport = ControllableTransport()
        let loader = ImageLoader(transport: transport)

        await loader.prefetch([url], maxPixelSize: 40)
        try await transport.waitForPending(1)
        let call = try #require(await transport.pendingCalls.first)
        #expect(call.priority == .utilidade)

        await transport.respond(to: call.id, body: Self.png(width: 80, height: 80))
        try await Self.waitUntil { await loader.prefetchCount == 0 }
        #expect(await loader.cachedImage(for: url, maxPixelSize: 40)?.cgImage?.width == 40)
    }

    @Test("Cancelar o prefetch cancela o download quando ninguém mais espera a URL")
    func cancelarPrefetch() async throws {
        let transport = ControllableTransport()
        let loader = ImageLoader(transport: transport)

        await loader.prefetch([url], maxPixelSize: 40)
        try await transport.waitForPending(1)
        await loader.cancelPrefetch([url], maxPixelSize: 40)

        try await transport.waitForCancelled(1)
        #expect(await transport.cancelledCallIDs.count == 1)
        try await Self.waitUntil { await loader.prefetchCount == 0 }
    }

    @Test("Carga visível que se junta a um prefetch sobrevive ao cancelamento do prefetch")
    func cargaSobreviveAoCancelamentoDoPrefetch() async throws {
        let transport = ControllableTransport()
        let loader = ImageLoader(transport: transport)

        await loader.prefetch([url], maxPixelSize: 40)
        try await transport.waitForPending(1)
        async let visible = loader.image(for: url, maxPixelSize: 40)
        try await Task.sleep(for: .milliseconds(50))   // a carga visível entra no mesmo voo
        await loader.cancelPrefetch([url], maxPixelSize: 40)
        try await Task.sleep(for: .milliseconds(50))

        let pendentes = await transport.pendingCalls
        #expect(pendentes.count == 1)
        #expect(await transport.cancelledCallIDs.isEmpty)
        await transport.respond(to: try #require(pendentes.first).id, body: Self.png(width: 80, height: 80))
        #expect(try await visible.cgImage?.width == 40)
    }

    @Test("Carga visível em alta promove o prefetch que ainda espera vaga: passa à frente e sai em alta")
    func cargaVisivelPromovePrefetch() async throws {
        let transport = ControllableTransport()
        let loader = ImageLoader(transport: transport, scheduler: RequestScheduler(maxConcurrentPerHost: 1))
        let base = "https://imagens.monitorcidadao.invalid/avatar/"
        let urls = (1...3).map { URL(string: "\(base)cam-\($0).png")! }

        await loader.prefetch([urls[0]], maxPixelSize: 40)   // sozinha: prefetches do mesmo lote não têm ordem
        try await transport.waitForPending(1)
        await loader.prefetch(urls, maxPixelSize: 40)        // 1 no ar; 2 e 3 esperam vaga em utilidade
        let primeira = try #require(await transport.pendingCalls.first)
        #expect(primeira.request.url == urls[0])
        #expect(primeira.priority == .utilidade)

        async let visible = loader.image(for: urls[2], maxPixelSize: 40, priority: .alta)
        try await Task.sleep(for: .milliseconds(50))         // a carga visível entra no voo do prefetch da 3

        await transport.respond(to: primeira.id, body: Self.png(width: 80, height: 80))
        try await Self.waitUntil { await transport.pendingCalls.contains { $0.id != primeira.id } }
        let promovida = try #require(await transport.pendingCalls.first { $0.id != primeira.id })
        #expect(promovida.request.url == urls[2], "a URL visível passa à frente da 2")
        #expect(promovida.priority == .alta)

        await transport.respond(to: promovida.id, body: Self.png(width: 80, height: 80))
        #expect(try await visible.cgImage?.width == 40)
        await loader.cancelPrefetch(urls, maxPixelSize: 40)
    }

    @Test("Cancelar a tarefa de quem carrega devolve .cancelado e cancela o download")
    func cancelarCarga() async throws {
        let transport = ControllableTransport()
        let loader = ImageLoader(transport: transport)
        let target = url

        let task = Task { try await loader.image(for: target, maxPixelSize: 32) }
        try await transport.waitForPending(1)
        task.cancel()

        await #expect(throws: ImageLoaderError.cancelado) { try await task.value }
        try await transport.waitForCancelled(1)
    }

    // MARK: - RemoteImage

    @Test("RemoteImage pede o lado maior × escala da tela, arredondado para cima")
    func tamanhoPedidoPelaView() {
        #expect(RemoteImage<EmptyViewPlaceholder>.maxPixelSize(for: CGSize(width: 96, height: 96), scale: 3) == 288)
        #expect(RemoteImage<EmptyViewPlaceholder>.maxPixelSize(for: CGSize(width: 100.2, height: 40), scale: 2) == 201)
        #expect(RemoteImage<EmptyViewPlaceholder>.maxPixelSize(for: CGSize(width: 10, height: 20), scale: 0) == 20)
    }

    // MARK: - Apoio

    static func png(width: Int, height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        return renderer.pngData { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    static func waitUntil(timeout: Duration = .seconds(5), _ condition: @Sendable () async -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while await !condition() {
            guard clock.now < deadline else { throw StubURLProtocol.StubTimeout() }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

private typealias EmptyViewPlaceholder = EmptyView
