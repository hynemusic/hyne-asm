import AppKit
import SwiftUI
import HMLauncherCore

/// All colours (and a few shape/type choices) of one theme. Every colour token in the app reads from
/// `Palette.current`, so switching the theme re-colours the settings, the panel and the quick search.
struct Palette {
    var isDark: Bool
    // Settings surfaces, darkest (dark themes) / lightest (light theme) first.
    var canvas: Color
    var sidebar: Color
    var surface: Color
    var raised: Color
    var hover: Color
    var hairline: Color
    var textPrimary: Color
    var textSecondary: Color
    var textTertiary: Color
    /// Highlights: active marks, folder/star icons, caret, text buttons.
    var accent: Color
    /// Prominent buttons, selection, lit keys. `onAccentStrong` is the text on it.
    var accentStrong: Color
    var onAccentStrong: Color = .white
    /// Text on `accent` (dark on the yellow/orange accents).
    var onAccent: Color = .white
    var success = Color(red: 0.30, green: 0.80, blue: 0.50)
    var warning = Color(red: 1.0, green: 0.75, blue: 0.30)
    // Panel, quick search, folder list.
    var panelSurface: Color
    var panelRow: Color
    var panelStroke: Color
    /// Neutral ink for small tints on surfaces (key caps, chips): white on dark themes, black on the light one.
    var ink: Color
    var keyboardBase: Color
    var keyFill: Color
    /// Retro: the four PlayStation logo colours (stripe on top of the windows, 1–9 key caps).
    var logoColors: [Color] = []
    /// Pads: top of the pad's gradient (bottom is `panelRow`), the unlit stripe / page dot, text on a lit pad.
    var padTop: Color? = nil
    var padStripe: Color = Color.white.opacity(0.12)
    var onLitPad: Color = Color(white: 0.08)
    var radiusScale: CGFloat = 1
    /// Face for display roles (titles, labels, names, key caps); reading text always uses the standard face.
    var displayDesign: Font.Design = .default

    private static func hex(_ v: UInt32, _ alpha: Double = 1) -> Color {
        Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: alpha)
    }

    static func make(_ theme: AppTheme) -> Palette {
        switch theme {
        case .original:
            // Warm black like a pad controller's housing, Ableton orange for the lit pad and the active category.
            return Palette(isDark: true,
                           canvas: hex(0x0C0B0A), sidebar: hex(0x141311), surface: hex(0x121110),
                           raised: hex(0x1D1C1A), hover: hex(0x262421), hairline: Color.white.opacity(0.07),
                           textPrimary: hex(0xEEEAE4), textSecondary: hex(0xB5AFA6), textTertiary: hex(0x8D877E),
                           accent: hex(0xFF8C1A), accentStrong: hex(0xFF8C1A), onAccentStrong: hex(0x15120E), onAccent: hex(0x15120E),
                           panelSurface: hex(0x121110), panelRow: hex(0x1D1C1A), panelStroke: Color.white.opacity(0.07),
                           ink: .white, keyboardBase: hex(0x0C0B0A), keyFill: hex(0x262421),
                           padTop: hex(0x262421), padStripe: hex(0x34312D), onLitPad: hex(0x15120E))
        case .ableton:
            // Live 12's neutral dark greys with its orange highlight and light-blue selection.
            return Palette(isDark: true,
                           canvas: hex(0x1E1E1E), sidebar: hex(0x262626), surface: hex(0x2C2C2C),
                           raised: hex(0x3A3A3A), hover: hex(0x464646), hairline: Color.white.opacity(0.08),
                           textPrimary: hex(0xE6E6E6), textSecondary: hex(0xB3B3B3), textTertiary: hex(0x8C8C8C),
                           accent: hex(0xFFA529), accentStrong: hex(0xFF8C1A), onAccentStrong: hex(0x111111), onAccent: hex(0x111111),
                           panelSurface: hex(0x242424), panelRow: hex(0x363636), panelStroke: Color.white.opacity(0.10),
                           ink: .white, keyboardBase: hex(0x161616), keyFill: hex(0x3A3A3A))
        case .hyne:
            // From "HYNE Theme Final.ask": SurfaceArea #171717, Desktop #222222, SurfaceBackground #2a2a2a,
            // DetailViewBackground #3a3a3a, SurfaceHighlight #424242, ChosenDefault #3cabf7, ViewControlOn #ffb901.
            return Palette(isDark: true,
                           canvas: hex(0x171717), sidebar: hex(0x222222), surface: hex(0x2A2A2A),
                           raised: hex(0x3A3A3A), hover: hex(0x424242), hairline: Color.white.opacity(0.07),
                           textPrimary: .white, textSecondary: hex(0xC9C9C9), textTertiary: hex(0x8C8C8C),
                           accent: hex(0xFFB901), accentStrong: hex(0x3CABF7), onAccentStrong: hex(0x0D0D0D), onAccent: hex(0x0D0D0D),
                           warning: hex(0xF34C40),
                           panelSurface: hex(0x1F1F1F), panelRow: hex(0x2A2A2A), panelStroke: Color.white.opacity(0.09),
                           ink: .white, keyboardBase: hex(0x131313), keyFill: hex(0x3A3A3A))
        case .light:
            return Palette(isDark: false,
                           canvas: hex(0xF5F5F7), sidebar: hex(0xEBEBEE), surface: .white,
                           raised: hex(0xF0F0F3), hover: hex(0xE4E4E9), hairline: Color.black.opacity(0.09),
                           textPrimary: hex(0x1D1D1F), textSecondary: hex(0x55555C), textTertiary: hex(0x7A7A82),
                           accent: hex(0xE0442F), accentStrong: hex(0x3D5AFE),
                           success: hex(0x1F9D55), warning: hex(0xC77700),
                           panelSurface: .white, panelRow: hex(0xF2F2F5), panelStroke: Color.black.opacity(0.10),
                           ink: .black, keyboardBase: hex(0xDADADF), keyFill: .white)
        case .retro:
            // PS1: light grey console plastic (lighter lid, darker side modules and seams), turquoise like the
            // "POWER" label, blue like "OPEN", the green power LED, and the four PlayStation logo colours
            // (red #DF0024, yellow #F3C300, teal #00AC9F, blue #2E6DB4) on the stripe and the 1–9 keys.
            let red = hex(0xDF0024), yellow = hex(0xF3C300), teal = hex(0x00AC9F), blue = hex(0x2E6DB4)
            return Palette(isDark: false,
                           canvas: hex(0xBFBFC1), sidebar: hex(0xA9A9AC), surface: hex(0xCBCBCD),
                           raised: hex(0xD6D6D8), hover: hex(0xDFDFE1), hairline: Color.black.opacity(0.16),
                           textPrimary: hex(0x1C1C20), textSecondary: hex(0x45454C), textTertiary: hex(0x5E5E66),
                           accent: hex(0x0E8C87), accentStrong: hex(0x2D6FB7),
                           success: hex(0x3DA516), warning: hex(0xB07A00),
                           panelSurface: hex(0xC2C2C4), panelRow: hex(0xD3D3D5), panelStroke: Color.black.opacity(0.22),
                           ink: .black, keyboardBase: hex(0x9C9C9F), keyFill: hex(0xD3D3D5),
                           logoColors: [red, yellow, teal, blue],
                           radiusScale: 0.5, displayDesign: .rounded)
        }
    }

    /// Read from every view's body (main thread); written only by `apply`.
    nonisolated(unsafe) static private(set) var current = Palette.make(.original)
    nonisolated(unsafe) static private(set) var theme: AppTheme = .original

    nonisolated(unsafe) static private(set) var colors: ThemeColors?

    /// Switches the palette and the window appearance (menus, alerts, text fields follow light/dark).
    /// `colors` are the base colours the user changed (Settings → Appearance); the rest is mixed from them.
    @MainActor static func apply(_ theme: AppTheme, colors: ThemeColors? = nil) {
        guard theme != self.theme || colors != self.colors || NSApp.appearance == nil else { return }
        self.theme = theme
        self.colors = colors
        current = make(theme).applying(colors)
        NSApp.appearance = NSAppearance(named: current.isDark ? .darkAqua : .aqua)
    }

    /// The palette with the user's base colours. Derived colours (secondary text, strokes, hover, pad gradient,
    /// text on the accent) are mixed from them, so any combination stays readable.
    func applying(_ colors: ThemeColors?) -> Palette {
        guard let colors, !colors.isEmpty else { return self }
        var p = self
        if let bg = colors.background.flatMap(Self.rgb) {
            let dark = Self.luminance(bg) < 0.5
            if dark != p.isDark && colors.text == nil {
                // The background flipped light/dark: keep the text readable.
                p.textPrimary = Color(nsColor: dark ? NSColor(white: 0.93, alpha: 1) : NSColor(white: 0.11, alpha: 1))
                p.textSecondary = Color(nsColor: dark ? NSColor(white: 0.72, alpha: 1) : NSColor(white: 0.34, alpha: 1))
                p.textTertiary = Color(nsColor: dark ? NSColor(white: 0.55, alpha: 1) : NSColor(white: 0.48, alpha: 1))
            }
            p.isDark = dark
            p.ink = dark ? .white : .black
            p.hairline = p.ink.opacity(dark ? 0.08 : 0.10)
            p.panelStroke = p.ink.opacity(dark ? 0.09 : 0.12)
            p.panelSurface = Color(nsColor: bg)
            p.surface = Color(nsColor: bg)
            p.canvas = Color(nsColor: Self.mix(bg, .black, dark ? 0.25 : 0.04))
            p.sidebar = Color(nsColor: Self.mix(bg, dark ? .white : .black, 0.04))
            p.keyboardBase = p.canvas
            if colors.pads == nil {
                let pads = Self.mix(bg, dark ? .white : .black, dark ? 0.07 : 0.05)
                p.setPads(pads, dark: dark)
            }
        }
        if let pads = colors.pads.flatMap(Self.rgb) { p.setPads(pads, dark: p.isDark) }
        if let text = colors.text.flatMap(Self.rgb) {
            let base = colors.background.flatMap(Self.rgb) ?? NSColor(p.panelSurface)
            p.textPrimary = Color(nsColor: text)
            p.textSecondary = Color(nsColor: Self.mix(text, base, 0.28))
            p.textTertiary = Color(nsColor: Self.mix(text, base, 0.45))
        }
        if let accent = colors.accent.flatMap(Self.rgb) {
            let on = Self.luminance(accent) > 0.55 ? NSColor(white: 0.08, alpha: 1) : .white
            p.accent = Color(nsColor: accent)
            p.accentStrong = Color(nsColor: accent)
            p.onAccent = Color(nsColor: on)
            p.onAccentStrong = Color(nsColor: on)
            p.onLitPad = Color(nsColor: on)
        }
        return p
    }

    private mutating func setPads(_ pads: NSColor, dark: Bool) {
        let ink: NSColor = dark ? .white : .black
        panelRow = Color(nsColor: pads)
        raised = Color(nsColor: pads)
        keyFill = Color(nsColor: pads)
        hover = Color(nsColor: Self.mix(pads, ink, 0.06))
        if padTop != nil { padTop = Color(nsColor: Self.mix(pads, ink, 0.05)) }
        padStripe = Color(nsColor: Self.mix(pads, ink, 0.12))
    }

    static func rgb(_ hex: String) -> NSColor? {
        ColorHex.parse(hex).map { NSColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: 1) }
    }

    static func mix(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
        let a = a.usingColorSpace(.sRGB) ?? a, b = b.usingColorSpace(.sRGB) ?? b
        return NSColor(srgbRed: a.redComponent + (b.redComponent - a.redComponent) * t,
                       green: a.greenComponent + (b.greenComponent - a.greenComponent) * t,
                       blue: a.blueComponent + (b.blueComponent - a.blueComponent) * t, alpha: 1)
    }

    static func luminance(_ c: NSColor) -> CGFloat {
        let c = c.usingColorSpace(.sRGB) ?? c
        return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
    }
}

extension Font {
    /// System font in the theme's display design (for icons sized alongside display text).
    static func themed(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: Palette.current.displayDesign)
    }
}

extension CGFloat {
    /// A corner radius scaled for the theme (blockier in Retro).
    var themedRadius: CGFloat { self * Palette.current.radiusScale }
}

/// The PlayStation-logo stripe of the Retro theme (nothing in the other themes).
struct LogoStripe: View {
    var height: CGFloat = 3
    var body: some View {
        if !Palette.current.logoColors.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(Palette.current.logoColors.enumerated()), id: \.offset) { _, c in Rectangle().fill(c) }
            }
            .frame(height: height)
        }
    }
}
