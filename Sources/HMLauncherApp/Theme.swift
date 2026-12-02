import AppKit
import SwiftUI
import HMLauncherCore

/// Colours of the panel and the settings, taken from the current theme (`Palette`).
/// Original theme = the pad look: warm black #121110, pads #262421→#1D1C1A, Ableton orange #FF8C1A.
extension Color {
    /// Prominent buttons, selection (brand blue in the original theme).
    static var brandBlue: Color { Palette.current.accentStrong }
    /// Highlights: active marks, caret, folder/star icons, text buttons (brand coral in the original theme).
    static var brandCoral: Color { Palette.current.accent }
    /// Text on `brandBlue`.
    static var onBrandBlue: Color { Palette.current.onAccentStrong }
    /// Text on `brandCoral`/`accent`.
    static var onAccent: Color { Palette.current.onAccent }
    /// White on dark themes, black on the light one — for small neutral tints.
    static var ink: Color { Palette.current.ink }

    static var panelBackground: Color { Palette.current.surface }
    static var panelSidebar: Color { Palette.current.sidebar }
    static var rowBackground: Color { Palette.current.raised }
    static var rowHighlight: Color { Palette.current.accentStrong.opacity(0.35) }
    static var accent: Color { brandCoral }
    static var dimText: Color { Palette.current.textTertiary }
}

/// Surfaces of the floating panel, quick search and folder list.
extension Color {
    static var panelSurface: Color { Palette.current.panelSurface }
    static var panelRow: Color { Palette.current.panelRow }
    static var panelStroke: Color { Palette.current.panelStroke }
}

/// Background, border and shadow shared by the panel, the quick search and the folder side list.
struct PanelChrome: ViewModifier {
    var radius: CGFloat = 12 * Palette.current.radiusScale
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius).fill(Color.panelSurface))
            .overlay(alignment: .top) { LogoStripe() }
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.panelStroke))
    }
}

/// One entry as a pad of the panel's 3×3 blocks, styled like a lit hardware pad: a dark pad with a soft top
/// highlight, key number top left, badges top right, icon and name centred, and a stripe along the bottom.
/// The color label colors only the icon and the stripe (which glows); unlabeled pads get a dim stripe.
/// Hover or the keyboard highlight lights the whole pad in its label color (the accent when it has none).
struct LauncherPad<Badges: View>: View {
    let number: Int?
    let symbol: String
    let title: String
    var height: CGFloat = 66
    var active = false
    var available = true
    var color: Color? = nil
    @ViewBuilder var badges: () -> Badges

    /// Text and marks on a lit pad.
    private static var onLit: Color { Palette.current.onLitPad }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CGFloat(8).themedRadius)
        let lit = color ?? Color.accent
        VStack(spacing: 6) {
            Image.icon(symbol, size: 18)
                .font(.themed(17, .medium))
                .foregroundColor(active ? Self.onLit.opacity(0.75) : (color ?? DS.textTertiary))
                .frame(height: 20)
            Text(title)
                .font(DS.Font.padTitle)
                .foregroundColor(active ? Self.onLit : (available ? DS.textPrimary : DS.textTertiary))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.9)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 6)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .overlay(alignment: .topLeading) {
            if let number, number < 9 {
                Text("\(number + 1)")
                    .font(DS.Font.numeric)
                    .foregroundColor(active ? Self.onLit.opacity(0.65) : DS.textTertiary)
                    .padding(.top, 5).padding(.leading, 7)
            }
        }
        .overlay(alignment: .topTrailing) { HStack(spacing: 3) { badges() }.padding(5) }
        .overlay(alignment: .bottom) { PadStripe(active: active, color: color).padding(.bottom, 6) }
        .modifier(PadSurface(active: active, lit: lit, shape: shape))
    }
}

/// The pads' body, shared by grid pads and list rows: a dark top-lit plate, or filled with `lit` (with a glow)
/// while active. Light catches the top edge and a shade runs along the bottom, so it reads as raised.
struct PadSurface<S: InsettableShape>: ViewModifier {
    let active: Bool
    let lit: Color
    let shape: S

    func body(content: Content) -> some View {
        content
            .background {
                if active {
                    // The glow is drawn only behind a lit pad; unlit pads carry no shadow pass at all.
                    shape.fill(lit).shadow(color: lit.opacity(0.45), radius: 9)
                } else {
                    shape.fill(LinearGradient(colors: [Palette.current.padTop ?? Color.panelRow.mix(.white, 0.045), Color.panelRow],
                                              startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(active ? 0.35 : 0.07), .clear, .black.opacity(0.35)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .contentShape(shape)
    }
}

/// The color label as a short stripe centred at the bottom: a soft glow in the label's color, dim when
/// there is none.
struct PadStripe: View {
    let active: Bool
    let color: Color?
    var width: CGFloat = 72
    var height: CGFloat = 3.5

    var body: some View {
        // A labeled stripe keeps its color and glow when the pad lights up; on the pad's own color it shows a
        // touch brighter so it stays visible. Unlabeled stripes stay dim.
        let fill: Color = color.map { active ? $0.mix(.white, 0.45) : $0 }
            ?? (active ? Palette.current.onLitPad.opacity(0.3) : Palette.current.padStripe)
        let capsule = Capsule().fill(fill).frame(width: width, height: height)
        if let color {
            capsule.shadow(color: color.opacity(active ? 0.9 : 0.55), radius: active ? 5 : 4)
        } else {
            capsule   // dim stripe: no glow, no shadow pass
        }
    }
}

/// One entry as a row of the panel's list style: the same plate, stripe and lit state as a pad, laid out
/// left to right — key number, icon in the label color, name, badges.
struct LauncherListRow<Badges: View>: View {
    let number: Int?
    let symbol: String
    let title: String
    var height: CGFloat = 42
    var active = false
    var available = true
    var color: Color? = nil
    /// Second line under the name (quick search: where the result comes from).
    var subtitle: String? = nil
    /// The list has a key column (panel); without one (quick search) the icon starts the row.
    var showsNumber = true
    @ViewBuilder var badges: () -> Badges

    private static var onLit: Color { Palette.current.onLitPad }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CGFloat(8).themedRadius)
        HStack(spacing: 9) {
            if showsNumber {
                Text(number.map { $0 < 9 ? "\($0 + 1)" : "" } ?? "")
                    .font(DS.Font.numeric)
                    .foregroundColor(active ? Self.onLit.opacity(0.65) : DS.textTertiary)
                    .frame(width: 12, alignment: .leading)
            }
            Image.icon(symbol, size: 16)
                .font(.themed(15, .medium))
                .foregroundColor(active ? Self.onLit.opacity(0.75) : (color ?? DS.textTertiary))
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(DS.Font.padTitle)
                    .foregroundColor(active ? Self.onLit : (available ? DS.textPrimary : DS.textTertiary))
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(DS.Font.caption)
                        .foregroundColor(active ? Self.onLit.opacity(0.7) : (available ? DS.textTertiary : DS.warning))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 4) { badges() }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .overlay(alignment: .bottom) { PadStripe(active: active, color: color, width: 64, height: 3).padding(.bottom, 4) }
        .modifier(PadSurface(active: active, lit: color ?? Color.accent, shape: shape))
    }
}

extension Color {
    /// This color blended toward `other` by `amount` (0–1).
    func mix(_ other: Color, _ amount: Double) -> Color {
        let a = NSColor(self).usingColorSpace(.sRGB) ?? .gray
        let b = NSColor(other).usingColorSpace(.sRGB) ?? .gray
        return Color(red: a.redComponent + (b.redComponent - a.redComponent) * amount,
                     green: a.greenComponent + (b.greenComponent - a.greenComponent) * amount,
                     blue: a.blueComponent + (b.blueComponent - a.blueComponent) * amount)
    }
}

/// Inline rename field with its own text state: keystrokes only redraw this field, not the whole settings window.
/// Focuses itself, commits on Return or when focus leaves, cancels on Esc.
struct InlineNameField: View {
    let initial: String
    let onCommit: (String) -> Void
    let onCancel: () -> Void
    @State private var text: String
    @State private var done = false
    @FocusState private var focused: Bool

    init(initial: String, onCommit: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.initial = initial
        self.onCommit = onCommit
        self.onCancel = onCancel
        _text = State(initialValue: initial)
    }

    var body: some View {
        TextField("", text: $text, onCommit: commit)
            .textFieldStyle(.roundedBorder)
            .focused($focused)
            .onExitCommand { done = true; onCancel() }
            .onAppear { DispatchQueue.main.async { focused = true } }
            .onChange(of: focused) { isFocused in if !isFocused { commit() } }
    }

    private func commit() {
        guard !done else { return }
        done = true
        let name = text.trimmingCharacters(in: .whitespaces)
        if name.isEmpty || name == initial { onCancel() } else { onCommit(name) }
    }
}

extension Color {
    /// The label color for a `ColorPalette` id (nil for none/unknown).
    init?(label id: String?) {
        guard let def = ColorPalette.color(id) else { return nil }
        self.init(red: def.red, green: def.green, blue: def.blue)
    }
}

/// A colored dot for menus (menus draw template images grey, so this one is not a template).
func colorDot(_ def: ColorDef) -> Image {
    let size = NSSize(width: 12, height: 12)
    let image = NSImage(size: size, flipped: false) { rect in
        NSColor(red: def.red, green: def.green, blue: def.blue, alpha: 1).setFill()
        NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
        return true
    }
    image.isTemplate = false
    return Image(nsImage: image)
}

/// "Color ▸" submenu: the palette, "None", and optionally "Like the rule" (own color removed).
struct ColorMenu: View {
    let title: String
    var current: String? = nil
    var allowInherit = true
    let onPick: (String?) -> Void

    var body: some View {
        Menu(title) {
            ForEach(ColorPalette.all, id: \.id) { def in
                Button { onPick(def.id) } label: {
                    Label { Text(def.label + (current == def.id ? "  ✓" : "")) } icon: { colorDot(def) }
                }
            }
            if !CustomColors.list.isEmpty {
                Divider()
                ForEach(CustomColors.list, id: \.self) { hex in
                    if let def = ColorPalette.color(hex) {
                        Button { onPick(def.id) } label: {
                            Label { Text(hex + (current?.caseInsensitiveCompare(hex) == .orderedSame ? "  ✓" : "")) } icon: { colorDot(def) }
                        }
                    }
                }
            }
            Button(Loc.t("Eigene Farbe …", "Custom Color …")) {
                ColorWell.shared.open(initial: current.flatMap(ColorPalette.color).map { ColorHex.format(($0.red, $0.green, $0.blue)) }) { onPick($0) }
            }
            Divider()
            Button(Loc.t("Keine Farbe", "No Color")) { onPick(ColorPalette.noneID) }
            if allowInherit {
                Button(Loc.t("Farbe zurücksetzen (Regel)", "Reset Color (use rule)")) { onPick(nil) }
            }
        }
    }
}


/// The user's own colours for the colour menus (kept in sync with the config by `AppModel`).
@MainActor
enum CustomColors {
    static var list: [String] = []
    /// Remembers a colour mixed in the colour panel (newest first in the menus).
    static var remember: (String) -> Void = { _ in }
}

/// The system colour panel (colour wheel) for a custom colour: every change is applied right away, and the last one
/// is remembered under "Custom colours" when the panel closes.
@MainActor
final class ColorWell: NSObject {
    static let shared = ColorWell()
    private var onChange: ((String) -> Void)?
    private var last: String?
    private var rememberOnClose = true
    private var closeObserver: NSObjectProtocol?
    private var active = false

    func open(initial: String?, remember: Bool = true, onChange: @escaping (String) -> Void) {
        finish()
        self.onChange = onChange
        rememberOnClose = remember
        last = nil
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.mode = .wheel
        if let initial, let c = Palette.rgb(initial) { panel.color = c }
        panel.setTarget(self)
        active = true
        panel.setAction(#selector(changed(_:)))
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish() }
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFront(nil)
    }

    @objc private func changed(_ sender: NSColorPanel) {
        guard let c = sender.color.usingColorSpace(.sRGB) else { return }
        let hex = ColorHex.format((Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)))
        last = hex
        onChange?(hex)
    }

    private func finish() {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        if rememberOnClose, let last { CustomColors.remember(last) }
        last = nil
        onChange = nil
        if active { NSColorPanel.shared.setTarget(nil); NSColorPanel.shared.setAction(nil) }
        active = false
    }
}
