import Foundation

/// The look of the settings window, the panel and the quick search.
public enum AppTheme: String, Codable, CaseIterable, Sendable {
    case original, ableton, hyne, light, retro

    public var title: String {
        switch self {
        case .original: return "Original"
        case .ableton: return "Ableton"
        case .hyne: return "HYNE"
        case .light: return Loc.t("Hell", "Light")
        case .retro: return "Retro PS1"
        }
    }

    public var subtitle: String {
        switch self {
        case .original: return Loc.t("Warmes Schwarz, leuchtende Pads in Orange", "Warm black, glowing pads in orange")
        case .ableton: return Loc.t("Lives Grau mit Orange", "Live's grey with orange")
        case .hyne: return Loc.t("Aus deinem Live-Theme", "From your Live theme")
        case .light: return Loc.t("Weiß und klar", "White and clean")
        case .retro: return Loc.t("PS1-Konsolengrau, Türkis & Blau, Logofarben", "PS1 console grey, teal & blue, logo colours")
        }
    }
}

/// Base colours of the theme the user replaced ("#RRGGBB"); nil keeps the theme's own. Every other colour of the
/// palette (secondary text, strokes, pad gradients) is mixed from these, so the theme stays consistent.
public struct ThemeColors: Codable, Equatable, Sendable {
    /// Lit pads, the open category, highlights.
    public var accent: String?
    /// Panel and settings background.
    public var background: String?
    /// Pads and list rows.
    public var pads: String?
    /// Text.
    public var text: String?

    public init(accent: String? = nil, background: String? = nil, pads: String? = nil, text: String? = nil) {
        self.accent = accent; self.background = background; self.pads = pads; self.text = text
    }

    public var isEmpty: Bool { accent == nil && background == nil && pads == nil && text == nil }
}

public extension LauncherConfig {
    /// `themeColors` with nil for "nothing changed", so the file stays clean.
    var themeColorSettings: ThemeColors {
        get { themeColors ?? ThemeColors() }
        set { themeColors = newValue.isEmpty ? nil : newValue }
    }
}
