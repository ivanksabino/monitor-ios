import Foundation
import ImageIO
import Network
import UIKit

/// Falha ao carregar uma imagem remota.
public enum ImageLoaderError: Error, Sendable, Equatable {
    /// Falha da camada de rede (sem rede, timeout, segurança de transporte...).
    case rede(NetworkError)
    /// O servidor respondeu fora de 2xx.
    case http(status: Int)
    /// Os bytes não são uma imagem que o ImageIO saiba decodificar.
    case decodificacao
    /// Quem pediu desistiu (a view sumiu, o prefetch foi cancelado).
    case cancelado
}

/// Carregador de imagens próprio (contracts/arquitetura.md §6):
///
/// - **disco**: `URLCache` da sessão de imagens (o transporte é criado por `makeTransport`);
/// - **memória**: `NSCache` com a imagem já decodificada e reduzida, por URL + tamanho;
/// - **downsampling** com ImageIO fora da main thread (a imagem nunca é decodificada no tamanho original);
/// - **dedup**: o download de uma URL em voo é um só (`RequestScheduler.deduplicated`), e a decodificação
///   de uma mesma URL + tamanho também;
/// - **prioridade e teto por host** pelo `RequestScheduler`: tela visível usa `alta`, prefetch usa `utilidade`.
///   Se a tela pede em `alta` uma URL que um prefetch já pôs na fila, o voo é **promovido**: passa à frente
///   na fila do host e a `URLSessionTask` sai em `alta` (se a tarefa já estava no ar, segue como saiu);
/// - **prefetch/cancelamento**: `prefetch` começa downloads em `utilidade`, `cancelPrefetch` desiste deles.
///   Quem cancela só sai da espera; o download só para quando ninguém mais quer aquela URL.
public actor ImageLoader {
    /// Carregador padrão do ambiente SwiftUI (`EnvironmentValues.imageLoader`), para previews e views fora
    /// da raiz. O App injeta o seu. Este **não usa disco**: assim nunca divide o diretório `ImagensRemotas`
    /// com o carregador do `AppContainer` (duas `URLCache` no mesmo armazenamento).
    public static let shared = ImageLoader(transport: ImageLoader.makeTransport(diskCapacity: 0, cacheDirectoryName: nil))

    private let transport: any HTTPTransport
    private let scheduler: RequestScheduler
    private let memory: MemoryImageCache
    private var decodes: [ImageKey: Task<UIImage, any Error>] = [:]
    private var prefetches: [ImageKey: PrefetchHandle] = [:]
    /// Prioridade de cada download em voo, por URL. Um pedido mais prioritário promove o voo inteiro.
    /// Contagem de interessados: a entrada vive enquanto alguém espera aquele download.
    private var downloadPriorities: [URL: (priority: SharedPriority, interessados: Int)] = [:]

    /// - Parameters:
    ///   - transport: de onde vêm os bytes. O padrão é um `URLSessionTransport` com `URLCache` em disco.
    ///   - scheduler: fila com prioridade, teto por host e dedup. Própria do carregador por padrão.
    ///   - memoryCostLimit: teto do cache em memória, em bytes decodificados (RGBA).
    public init(
        transport: any HTTPTransport = ImageLoader.makeTransport(),
        scheduler: RequestScheduler = RequestScheduler(maxConcurrentPerHost: 6),
        memoryCostLimit: Int = 64 * 1024 * 1024
    ) {
        self.transport = transport
        self.scheduler = scheduler
        memory = MemoryImageCache(costLimit: memoryCostLimit)
    }

    /// Transporte padrão das imagens: `URLSession` com cache em disco próprio e a mesma `TransportSecurity` do app.
    /// - Parameter cacheDirectoryName: pasta em `Caches/` do `URLCache`; `nil` = só memória. Use **uma pasta por
    ///   carregador vivo**: duas `URLCache` no mesmo diretório disputam o mesmo armazenamento.
    public static func makeTransport(
        security: TransportSecurity = .default,
        memoryCapacity: Int = 4 * 1024 * 1024,
        diskCapacity: Int = 150 * 1024 * 1024,
        cacheDirectoryName: String? = "ImagensRemotas"
    ) -> URLSessionTransport {
        let directory = cacheDirectoryName.flatMap { name in
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
                .appending(path: name, directoryHint: .isDirectory)
        }
        let cache = URLCache(memoryCapacity: memoryCapacity, diskCapacity: diskCapacity, directory: directory)
        return URLSessionTransport(security: security) { configuration in
            configuration.urlCache = cache
            configuration.requestCachePolicy = .useProtocolCachePolicy
        }
    }

    // MARK: - Carregar

    /// Imagem de `url` reduzida para caber em `maxPixelSize` pixels no lado maior.
    /// - Parameter maxPixelSize: tamanho de exibição × escala da tela (a `RemoteImage` calcula).
    public func image(
        for url: URL,
        maxPixelSize: Int,
        priority: RequestPriority = .alta
    ) async throws(ImageLoaderError) -> UIImage {
        let key = ImageKey(url: url, maxPixelSize: maxPixelSize)
        if let cached = memory.image(for: key) { return cached }

        do {
            let data = try await download(url, priority: priority)
            try Task.checkCancellation()
            let image = try await decode(data, key: key)
            try Task.checkCancellation()
            return image
        } catch let error as ImageLoaderError {
            throw error
        } catch is CancellationError {
            throw .cancelado
        } catch {
            throw Self.map(error)
        }
    }

    /// Imagem já decodificada em memória, sem rede (para a primeira renderização não piscar).
    public func cachedImage(for url: URL, maxPixelSize: Int) -> UIImage? {
        memory.image(for: ImageKey(url: url, maxPixelSize: maxPixelSize))
    }

    /// Esvazia o cache em memória (o disco fica com o `URLCache`).
    public func removeAllFromMemory() {
        memory.removeAll()
    }

    /// Esvazia memória **e** disco ("Apagar dados deste aparelho", D-37): o `URLCache` do transporte, quando ele
    /// é um `URLSessionTransport`.
    public func removeAll() {
        memory.removeAll()
        (transport as? URLSessionTransport)?.session.configuration.urlCache?.removeAllCachedResponses()
    }

    // MARK: - Prefetch

    /// Começa a baixar e decodificar as imagens em prioridade `utilidade` (ex.: próximas linhas da lista).
    public func prefetch(_ urls: [URL], maxPixelSize: Int) {
        for url in urls {
            let key = ImageKey(url: url, maxPixelSize: maxPixelSize)
            guard prefetches[key] == nil, memory.image(for: key) == nil else { continue }
            let id = UUID()
            let task = Task { [weak self] in
                _ = try? await self?.image(for: url, maxPixelSize: maxPixelSize, priority: .utilidade)
                await self?.finishPrefetch(key, id: id)
            }
            prefetches[key] = PrefetchHandle(id: id, task: task)
        }
    }

    /// Desiste do prefetch dessas URLs. Um `image(for:)` que esteja esperando a mesma URL continua.
    public func cancelPrefetch(_ urls: [URL], maxPixelSize: Int) {
        for url in urls {
            prefetches.removeValue(forKey: ImageKey(url: url, maxPixelSize: maxPixelSize))?.task.cancel()
        }
    }

    /// Quantos prefetches estão em andamento (diagnóstico e teste).
    public var prefetchCount: Int { prefetches.count }

    private func finishPrefetch(_ key: ImageKey, id: UUID) {
        if prefetches[key]?.id == id { prefetches[key] = nil }
    }

    // MARK: - Etapas

    private func download(_ url: URL, priority: RequestPriority) async throws -> Data {
        let transport = transport
        let scheduler = scheduler
        let host = url.host() ?? ""
        let shared = joinPriority(for: url, raisingTo: priority)
        defer { leavePriority(for: url) }
        let response = try await scheduler.deduplicated(key: "imagem|\(url.absoluteString)") {
            try await scheduler.withSlot(host: host, priority: shared) {
                try await transport.send(URLRequest(url: url), priority: shared.value)
            }
        }
        guard response.isSuccess else { throw ImageLoaderError.http(status: response.status) }
        return response.data
    }

    /// Prioridade compartilhada do download em voo dessa URL, já promovida para `priority`.
    private func joinPriority(for url: URL, raisingTo priority: RequestPriority) -> SharedPriority {
        if let existing = downloadPriorities[url] {
            existing.priority.raise(to: priority)
            downloadPriorities[url] = (existing.priority, existing.interessados + 1)
            return existing.priority
        }
        let created = SharedPriority(priority)
        downloadPriorities[url] = (created, 1)
        return created
    }

    private func leavePriority(for url: URL) {
        guard let entry = downloadPriorities[url] else { return }
        downloadPriorities[url] = entry.interessados > 1 ? (entry.priority, entry.interessados - 1) : nil
    }

    /// Decodificação deduplicada por URL + tamanho, fora do actor e da main thread.
    private func decode(_ data: Data, key: ImageKey) async throws -> UIImage {
        if let running = decodes[key] { return try await running.value }
        let task = Task.detached(priority: .userInitiated) { () throws -> UIImage in
            guard let image = ImageDownsampler.downsample(data, maxPixelSize: key.maxPixelSize) else {
                throw ImageLoaderError.decodificacao
            }
            return image
        }
        decodes[key] = task
        defer { decodes[key] = nil }
        let image = try await task.value
        memory.insert(image, for: key)
        return image
    }

    private static func map(_ error: any Error) -> ImageLoaderError {
        switch NetworkError.from(error) {
        case .cancelado: .cancelado
        case let other: .rede(other)
        }
    }

    private struct PrefetchHandle {
        let id: UUID
        let task: Task<Void, Never>
    }
}

/// Chave do cache em memória: a mesma URL em tamanhos diferentes são imagens diferentes.
struct ImageKey: Hashable, Sendable {
    let url: URL
    let maxPixelSize: Int

    var cacheKey: NSString { "\(maxPixelSize)|\(url.absoluteString)" as NSString }
}

/// `NSCache` é seguro entre threads; o custo é o tamanho decodificado (RGBA).
final class MemoryImageCache: @unchecked Sendable {
    private let cache = NSCache<NSString, UIImage>()

    init(costLimit: Int) {
        cache.totalCostLimit = costLimit
    }

    func image(for key: ImageKey) -> UIImage? {
        cache.object(forKey: key.cacheKey)
    }

    func insert(_ image: UIImage, for key: ImageKey) {
        let pixels = Int(image.size.width * image.scale * image.size.height * image.scale)
        cache.setObject(image, forKey: key.cacheKey, cost: pixels * 4)
    }

    func removeAll() {
        cache.removeAllObjects()
    }
}

/// Redução com ImageIO: decodifica direto no tamanho final, sem passar pela imagem cheia em memória.
public enum ImageDownsampler {
    /// - Returns: imagem com o lado maior ≤ `maxPixelSize` (escala 1; a view redimensiona), ou `nil` se os bytes
    ///   não forem uma imagem.
    public static func downsample(_ data: Data, maxPixelSize: Int) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
              CGImageSourceGetCount(source) > 0 else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,      // decodifica aqui, fora da main thread
            kCGImageSourceCreateThumbnailWithTransform: true, // respeita a orientação EXIF
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize),
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }
}
