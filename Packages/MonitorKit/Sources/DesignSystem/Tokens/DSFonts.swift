import CoreText
import Foundation
import os

/// Fontes embarcadas no pacote (OFL, `Resources/Fonts`): Newsreader e Inter (variáveis) e IBM Plex Mono.
///
/// O registro é por processo e acontece sozinho na primeira vez que um `DSTextStyle` monta a sua fonte;
/// o App também chama `registerIfNeeded()` no launch para não pagar isso na primeira tela.
public enum DSFonts {
    /// Nomes PostScript usados pelo DS (instâncias nomeadas das fontes variáveis).
    public enum Name {
        public static let serifBold = "NewsreaderRoman-Bold"
        public static let sansRegular = "Inter-Regular"
        public static let sansSemiBold = "Inter-Regular_SemiBold"
        public static let sansBold = "Inter-Regular_Bold"
        public static let monoRegular = "IBMPlexMono-Regular"
        public static let monoMedium = "IBMPlexMono-Medium"
        public static let monoSemiBold = "IBMPlexMono-SemiBold"

        public static let all = [serifBold, sansRegular, sansSemiBold, sansBold, monoRegular, monoMedium, monoSemiBold]
    }

    /// Registra as fontes do pacote no processo (idempotente e seguro entre threads).
    public static func registerIfNeeded() {
        _ = registration
    }

    /// Arquivos registrados (diagnóstico e teste).
    public static var registeredFiles: [String] { registration }

    private static let logger = Logger(subsystem: "dev.monitorcidadao.app", category: "DSFonts")

    private static let registration: [String] = {
        // `.process` achata as pastas do recurso; a subpasta cobre o caso de ela ser preservada.
        let urls = (Bundle.module.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [])
            + (Bundle.module.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [])
        var registered: [String] = []
        for url in urls {
            var error: Unmanaged<CFError>?
            if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                registered.append(url.lastPathComponent)
            } else if let cfError = error?.takeRetainedValue(),
                      CFErrorGetCode(cfError) == CTFontManagerError.alreadyRegistered.rawValue {
                registered.append(url.lastPathComponent)
            } else {
                logger.error("fonte não registrada: \(url.lastPathComponent, privacy: .public)")
            }
        }
        return Set(registered).sorted()
    }()
}
