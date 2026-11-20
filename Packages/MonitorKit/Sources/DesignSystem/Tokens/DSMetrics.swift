import CoreGraphics

/// Espaçamentos (tokens.json `space`: 4, 8, 12, 16, 24).
public enum DSSpace {
    public static let xs: CGFloat = 4
    public static let sm: CGFloat = 8
    public static let md: CGFloat = 12
    public static let lg: CGFloat = 16
    public static let xl: CGFloat = 24

    // Métricas de componente (fora da escala do tokens.json; vêm do protótipo Hibrido-Perfil).
    /// Respiro horizontal do texto dentro de um chip.
    public static let chipHorizontal: CGFloat = 10
    /// Distância entre chips de um `StatusChipsGroup`.
    public static let chipGap: CGFloat = 6
}

/// Raios de canto (tokens.json `radius`).
public enum DSRadius {
    public static let sm: CGFloat = 9
    public static let md: CGFloat = 12
    public static let card: CGFloat = 14
    public static let lg: CGFloat = 16
    public static let pill: CGFloat = 22
}

/// Alvo de toque mínimo de componente do DS (a11y-nativo §12): 44 pt no iOS, mais rígido que a AA (24).
public enum DSTouch {
    public static let minimum: CGFloat = 44
}
