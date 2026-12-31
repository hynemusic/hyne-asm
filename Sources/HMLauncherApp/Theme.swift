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

    /// Low rows (`PanelSize.compactHeight`): the stripe runs down the right edge, the row gets tighter.
    private var compact: Bool { Double(height) < PanelSize.compactHeight }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CGFloat(compact ? 6 : 8).themedRadius)
        HStack(spacing: compact ? 6 : 9) {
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
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 4) { badges() }
        }
        .padding(.leading, compact ? 7 : 10)
        .padding(.trailing, compact ? 13 : 10)
        .padding(.bottom, compact ? 0 : 2)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .overlay(alignment: compact ? .trailing : .bottom) {
            if compact {
                PadStripe(active: active, color: color, width: 3, height: max(height - 12, 8)).padding(.trailing, 5)
            } else {
                PadStripe(active: active, color: color, width: 64, height: 3).padding(.bottom, 4)
            }
        }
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
    /// An emptied field counts as a new (empty) name instead of cancelling.
    let allowsEmpty: Bool
    @State private var text: String
    @State private var done = false
    @FocusState private var focused: Bool

    init(initial: String, allowsEmpty: Bool = false, onCommit: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.initial = initial
        self.onCommit = onCommit
        self.onCancel = onCancel
        self.allowsEmpty = allowsEmpty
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
        if (name.isEmpty && !allowsEmpty) || name == initial { onCancel() } else { onCommit(name) }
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
            ForEach(MenuColors.labels) { label in
                if let def = ColorPalette.color(label.id) {
                    Button { onPick(def.id) } label: {
                        Label { Text(label.name + (current == label.id ? "  ✓" : "")) } icon: { colorDot(def) }
                    }
                }
            }
            Button(Loc.t("Neue Farbe …", "New Color …")) {
                let start = current.flatMap(ColorPalette.color).map { ColorHex.format(($0.red, $0.green, $0.blue)) }
                // Previews live; on Done the colour joins the menu (Settings → Appearance names it) and is used.
                ColorWell.shared.open(initial: start, onChange: { onPick($0) }, onClose: { final in
                    guard let final, let id = MenuColors.add(final) else { return }
                    onPick(id)
                })
            }
            Divider()
            Button(Loc.t("Keine Farbe", "No Color")) { onPick(ColorPalette.noneID) }
            if allowInherit {
                Button(Loc.t("Farbe zurücksetzen (Regel)", "Reset Color (use rule)")) { onPick(nil) }
            }
        }
    }
}

/// The colour menu's colours (Settings → Appearance). `AppModel` keeps `ColorPalette.active` in sync and sets `add`.
@MainActor
enum MenuColors {
    static var labels: [ColorLabel] { ColorPalette.active ?? ColorPalette.defaultLabels }
    /// Adds a colour to the menu; returns its id.
    static var add: (String) -> String? = { _ in nil }
}

/// A small floating colour picker next to the mouse (`SimpleColorPicker`): every change is applied right away;
/// `onClose` hears the last colour when the picker closes (Done, Esc or the close button).
@MainActor
final class ColorWell: NSObject, NSWindowDelegate {
    static let shared = ColorWell()
    private var panel: NSPanel?
    private var onChange: ((String) -> Void)?
    private var last: String?
    private var onClose: ((String?) -> Void)?

    /// `onClose` gets the last colour picked (nil when nothing was changed).
    func open(initial: String?, onChange: @escaping (String) -> Void, onClose: ((String?) -> Void)? = nil) {
        close()
        self.onChange = onChange
        self.onClose = onClose
        last = nil
        var recent: [String] = []
        for hex in MenuColors.labels.map(\.hex) where !recent.contains(where: { $0.caseInsensitiveCompare(hex) == .orderedSame }) { recent.append(hex) }
        let view = SimpleColorPicker(initial: initial ?? "#FF8C1A", recent: recent,
                                     onChange: { [weak self] hex in self?.last = hex; self?.onChange?(hex) },
                                     onDone: { [weak self] in self?.close() })
            .themedColorScheme()
        let host = PickerHostingView(rootView: view)
        host.setFrameSize(host.fittingSize)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                            styleMask: [.titled, .closable, .fullSizeContentView, .utilityWindow],
                            backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        // Only the top edge moves the window: dragging in the colour field or on the hue bar picks the colour.
        panel.isMovableByWindowBackground = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = NSColor(Palette.current.surface)
        panel.contentView = host
        panel.delegate = self
        // Next to the mouse, inside the screen.
        let mouse = NSEvent.mouseLocation
        var frame = panel.frame
        frame.origin = NSPoint(x: mouse.x + 12, y: mouse.y - frame.height / 2)
        if let visible = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame {
            frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        }
        panel.setFrame(frame, display: true)
        self.panel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        guard let panel else { return }
        self.panel = nil
        panel.delegate = nil
        panel.close()
        finish()
    }

    func windowWillClose(_ notification: Notification) {
        panel = nil
        finish()
    }

    private func finish() {
        let close = onClose, final = last
        last = nil
        onChange = nil
        onClose = nil
        close?(final)
    }
}

/// Easy colour picking: a saturation/brightness field, a hue bar, the eyedropper, a HEX field and the recent colours.
struct SimpleColorPicker: View {
    let recent: [String]
    let onChange: (String) -> Void
    let onDone: () -> Void
    @State private var hue: Double
    @State private var saturation: Double
    @State private var brightness: Double
    @State private var hexText: String
    @FocusState private var hexFocused: Bool

    private static let fieldSize = CGSize(width: 248, height: 200)

    init(initial: String, recent: [String], onChange: @escaping (String) -> Void, onDone: @escaping () -> Void) {
        self.recent = recent
        self.onChange = onChange
        self.onDone = onDone
        let c = (Palette.rgb(initial) ?? .orange).usingColorSpace(.sRGB) ?? .orange
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        _hue = State(initialValue: Double(h))
        _saturation = State(initialValue: Double(s))
        _brightness = State(initialValue: Double(b))
        _hexText = State(initialValue: ColorHex.parse(initial).map(ColorHex.format) ?? "#FF8C1A")
    }

    private var current: NSColor { NSColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1) }
    private var currentHex: String {
        let c = current.usingColorSpace(.sRGB) ?? current
        return ColorHex.format((Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            field
            HStack(spacing: 12) {
                Button { pickFromScreen() } label: {
                    Image(systemName: "eyedropper").font(.system(size: 13, weight: .medium))
                        .frame(width: 30, height: 30)
                        .background(Circle().strokeBorder(DS.hairline))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(Loc.t("Farbe vom Bildschirm nehmen", "Pick a colour from the screen"))
                hueBar
            }
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: current))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(DS.hairline))
                    .frame(width: 28, height: 22)
                Text("HEX").font(DS.Font.caption).foregroundColor(DS.textTertiary)
                TextField("#RRGGBB", text: $hexText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .focused($hexFocused)
                    .onSubmit(applyHex)
                    .onChange(of: hexText) { _ in if hexFocused, ColorHex.parse(normalizedHex) != nil { applyHex() } }
            }
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Loc.t("Zuletzt", "Recent")).font(DS.Font.caption).foregroundColor(DS.textTertiary)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 7), count: 8), alignment: .leading, spacing: 7) {
                        ForEach(recent, id: \.self) { hex in
                            Button { set(hex: hex) } label: {
                                Circle().fill(Palette.rgb(hex).map { Color(nsColor: $0) } ?? .clear)
                                    .overlay(Circle().strokeBorder(hex.caseInsensitiveCompare(currentHex) == .orderedSame ? Color.accent : DS.hairline,
                                                                   lineWidth: hex.caseInsensitiveCompare(currentHex) == .orderedSame ? 2 : 1))
                                    .frame(width: 22, height: 22)
                            }
                            .buttonStyle(.plain)
                            .help(hex)
                        }
                    }
                }
            }
            HStack {
                Spacer()
                Button(Loc.t("Fertig", "Done"), action: onDone).keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 14).padding(.top, 30)
        .frame(width: Self.fieldSize.width + 28)
        .background(DS.surface)
        .onExitCommand(perform: onDone)
    }

    /// Saturation left → right, brightness bottom → top, for the current hue.
    private var field: some View {
        let size = Self.fieldSize
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Color(hue: hue, saturation: 1, brightness: 1))
            Rectangle().fill(LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing))
            Rectangle().fill(LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom))
            Circle().strokeBorder(Color.white, lineWidth: 2)
                .background(Circle().fill(Color(nsColor: current)))
                .shadow(color: .black.opacity(0.5), radius: 2)
                .frame(width: 16, height: 16)
                .offset(x: saturation * size.width - 8, y: (1 - brightness) * size.height - 8)
                .allowsHitTesting(false)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            saturation = min(max(v.location.x / size.width, 0), 1)
            brightness = 1 - min(max(v.location.y / size.height, 0), 1)
            changed()
        })
    }

    private var hueBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: stride(from: 0.0, through: 1.0, by: 1.0 / 6).map { Color(hue: $0, saturation: 1, brightness: 1) },
                                              startPoint: .leading, endPoint: .trailing))
                Circle().strokeBorder(Color.white, lineWidth: 2.5)
                    .background(Circle().fill(Color(hue: hue, saturation: 1, brightness: 1)))
                    .shadow(color: .black.opacity(0.4), radius: 1.5)
                    .frame(width: 16, height: 16)
                    .offset(x: hue * (geo.size.width - 16))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                hue = min(max((v.location.x - 8) / (geo.size.width - 16), 0), 0.9999)
                changed()
            })
        }
        .frame(height: 16)
    }

    private var normalizedHex: String {
        let t = hexText.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("#") ? t : "#" + t
    }

    private func applyHex() {
        guard ColorHex.parse(normalizedHex) != nil else { hexText = currentHex; return }
        set(hex: normalizedHex, updateText: false)
    }

    private func set(hex: String, updateText: Bool = true) {
        guard let c = Palette.rgb(hex)?.usingColorSpace(.sRGB) else { return }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        // Greys have no hue: keep the bar where it is.
        if s > 0.001 { hue = Double(h) }
        saturation = Double(s)
        brightness = Double(b)
        if updateText { hexText = currentHex }
        onChange(currentHex)
    }

    private func changed() {
        hexFocused = false
        hexText = currentHex
        onChange(currentHex)
    }

    private func pickFromScreen() {
        NSColorSampler().show { picked in
            guard let c = picked?.usingColorSpace(.sRGB) else { return }
            Task { @MainActor in set(hex: ColorHex.format((Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)))) }
        }
    }
}

/// Hosting view of the colour picker that never drags the window (clicks and drags belong to the colour controls).
private final class PickerHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { false }
}
