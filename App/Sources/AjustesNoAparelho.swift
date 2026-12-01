import Database
import Domain
import Foundation
import ImageLoader
import Observation
import os
import Storage
import SwiftUI

/// Escolhas da aba Você nas `Preferences` do aparelho (telas/05-voce.md). Observável: a raiz do app lê `tema` e
/// aplica `preferredColorScheme` na hora em que a aba Você muda (ou o "Apagar dados" volta ao automático).
@MainActor @Observable
final class AjustesNasPreferencias: AjustesDoAparelho {
    static let chaveTema = Storage.PreferenceKey<TemaDoApp>("tema", default: .auto)
    static let chaveModoDados = Storage.PreferenceKey<Bool>("modo_dados", default: false)
    static func chave(_ tipo: TipoNotificacao) -> Storage.PreferenceKey<Bool> {
        Storage.PreferenceKey("notif_\(tipo.rawValue)", default: tipo.padrao)
    }

    @ObservationIgnored private let preferences: any Preferences
    /// Espelho observável de `Preferences.tema`.
    private(set) var temaAtual: TemaDoApp

    init(preferences: any Preferences) {
        self.preferences = preferences
        temaAtual = preferences.value(for: Self.chaveTema)
    }

    func notificacao(_ tipo: TipoNotificacao) -> Bool { preferences.value(for: Self.chave(tipo)) }

    func definirNotificacao(_ tipo: TipoNotificacao, ligada: Bool) { preferences.set(ligada, for: Self.chave(tipo)) }

    var modoDados: Bool {
        get { preferences.value(for: Self.chaveModoDados) }
        set { preferences.set(newValue, for: Self.chaveModoDados) }
    }

    var tema: TemaDoApp {
        get { temaAtual }
        set {
            preferences.set(newValue, for: Self.chaveTema)
            temaAtual = newValue
        }
    }

    /// Esquema forçado na raiz: `nil` segue o aparelho.
    var colorScheme: ColorScheme? {
        switch temaAtual {
        case .auto: nil
        case .claro: .light
        case .escuro: .dark
        }
    }

    /// Relê depois de `Preferences.removeAll()` (o tema volta ao do aparelho na hora).
    func recarregar() {
        temaAtual = preferences.value(for: Self.chaveTema)
    }
}

/// "Apagar dados deste aparelho" (D-37): cache do banco, imagens (memória e disco), cache HTTP da API e
/// `Preferences`. Não mexe em `seguido`/`fila_envio` (quem você segue) nem nas chaves de Debug (argumentos de launch).
@MainActor
final class ApagarDadosNoAparelho: ApagarDadosDoAparelho {
    private let database: AppDatabase
    private let imageLoader: ImageLoader
    private let preferences: any Preferences
    private let ajustes: AjustesNasPreferencias
    private let urlCache: URLCache?

    init(database: AppDatabase, imageLoader: ImageLoader, preferences: any Preferences, ajustes: AjustesNasPreferencias, urlCache: URLCache?) {
        self.database = database
        self.imageLoader = imageLoader
        self.preferences = preferences
        self.ajustes = ajustes
        self.urlCache = urlCache
    }

    func apagar() async {
        do {
            try await database.apagarCache()
        } catch {
            // Banco indisponível: o resto continua (as preferências e as imagens ainda saem).
            AppContainer.logger.error("cache do banco não apagado: \(String(describing: error), privacy: .public)")
        }
        await imageLoader.removeAll()
        urlCache?.removeAllCachedResponses()
        preferences.removeAll()
        ajustes.recarregar()
    }
}
