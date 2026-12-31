import AppKit
import SwiftUI
import HMLauncherCore

/// One line of a right-click menu in the settings. Ticks and colours keep the menu open, so several can be set in one go.
@MainActor
enum MenuLine {
    case separator
    case header(String)
    case action(String, String, destructive: Bool = false, enabled: Bool = true, () -> Void)
    /// A switch: `isOn` is asked again after every click.
    case tick(() -> String, String?, isOn: () -> Bool, set: (Bool) -> Void)
    /// A row of colour dots. `pick` gets a colour's id or `ColorPalette.noneID`; nil takes the own colour away again.
    case colors(String, current: String?, allowInherit: Bool, pick: (String?) -> Void)
    case submenu(String, String, [MenuLine])

    static func insertStyle(_ model: AppModel, _ targets: [StyleTarget]) -> [MenuLine] {
        guard !targets.isEmpty else { return [] }
        func tick(_ title: String, _ symbol: String, _ key: WritableKeyPath<InsertStyle, Bool>) -> MenuLine {
            .tick({ title }, symbol, isOn: { model.config.hasInsertStyle(key, targets) }, set: { model.config.setInsertStyle(key, $0, for: targets) })
        }
        return [.separator, .header(Loc.t("Beim Einfügen", "When Inserting")), tick(InsertStyle.foldTitle, InsertStyle.foldSymbol, \.fold)]
            + (targets.contains(where: \.hasWindow) ? [tick(InsertStyle.closedTitle, InsertStyle.closedSymbol, \.keepClosed)] : [])
    }

    static func moveToCategory(_ categories: [(UUID, String)], _ move: @escaping (UUID) -> Void) -> [MenuLine] {
        categories.isEmpty ? [] : [.submenu(Loc.t("In Kategorie verschieben", "Move to Category"), "square.grid.2x2", categories.map { id, name in .action(name, "folder") { move(id) } })]
    }

    static func ruleColor(_ rule: ColorRule, current: String?, set: @escaping (String?) -> Void) -> MenuLine {
        let title: String
        switch rule {
        case .liveDevices: title = Loc.t("Farbe für alle Live-Devices", "Color for All Live Devices")
        case .vendor(let v): title = Loc.t("Farbe für alle von \(v)", "Color for All by \(v)")
        }
        return .colors(title, current: current, allowInherit: false) { set($0 == ColorPalette.noneID ? nil : $0) }
    }
}

extension View {
    /// The settings' right-click menu; built when it opens.
    func rowMenu(_ lines: @escaping @MainActor () -> [MenuLine]) -> some View {
        background(RowMenuArea(lines: lines))
            .accessibilityAction(.showMenu) { RowMenu.open(RowMenu.make(lines()), at: NSEvent.mouseLocation) }
    }
}

private struct RowMenuArea: NSViewRepresentable {
    let lines: @MainActor () -> [MenuLine]
    func makeNSView(context: Context) -> RowMenuView { RowMenuView() }
    func updateNSView(_ view: RowMenuView, context: Context) { view.lines = lines }
}

/// Marks where a row is. The clicks are picked up by one monitor, so dragging and selecting stay untouched.
final class RowMenuView: NSView {
    var lines: @MainActor () -> [MenuLine] = { [] }
    private static let all = NSHashTable<RowMenuView>.weakObjects()
    private static var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return Self.all.remove(self) }
        Self.all.add(self)
        guard Self.monitor == nil else { return }
        Self.monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            guard event.type == .rightMouseDown || event.modifierFlags.contains(.control),
                  let row = MainActor.assumeIsolated({ event.window.flatMap { Self.row(at: event.locationInWindow, in: $0) } }) else { return event }
            // After the event is done: a menu runs its own event loop.
            DispatchQueue.main.async { row.open(at: event.locationInWindow) }
            return nil
        }
    }

    static func row(at point: NSPoint, in window: NSWindow) -> RowMenuView? {
        // A name being edited keeps its own menu (Copy, Paste …).
        if let text = window.firstResponder as? NSTextView, shows(text, point) { return nil }
        return all.allObjects.first { $0.window === window && !$0.isHiddenOrHasHiddenAncestor && shows($0, point) }
    }

    /// `visibleRect` alone is not enough: views don't clip any more, so it reaches over the whole list around the row.
    private static func shows(_ view: NSView, _ point: NSPoint) -> Bool {
        view.bounds.intersection(view.visibleRect).contains(view.convert(point, from: nil))
    }

    func open(at point: NSPoint) {
        guard let window else { return }
        RowMenu.open(RowMenu.make(lines()), at: window.convertPoint(toScreen: point))
    }
}

@MainActor
enum RowMenu {
    /// Moves up as far as needed: the system would cut the menu off at the bottom of the screen.
    static func open(_ menu: NSMenu, at point: NSPoint) {
        let screen = NSScreen.screens.first { $0.frame.contains(point) }?.visibleFrame ?? .zero
        menu.popUp(positioning: nil, at: NSPoint(x: point.x, y: max(point.y, min(screen.minY + menu.size.height + 8, screen.maxY))), in: nil)
    }

    static func make(_ lines: [MenuLine]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = KeyFocus.shared
        for line in lines {
            if case .separator = line, menu.items.last?.isSeparatorItem ?? true { continue }   // none at the top, never two
            menu.addItem(item(line))
        }
        if let last = menu.items.last, last.isSeparatorItem { menu.removeItem(last) }
        return menu
    }

    private static func item(_ line: MenuLine) -> NSMenuItem {
        switch line {
        case .separator: return .separator()
        case .header(let title):
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.view = MenuHeaderView(title)
            return item
        case .action(let title, let symbol, let destructive, let enabled, let run):
            let item = ActionItem(title, run)
            item.isEnabled = enabled
            item.symbol = symbol
            if destructive, enabled { item.isRed = true } else { item.image = image(symbol) }
            return item
        case .tick(let title, let symbol, let isOn, let set):
            // The item's own action is for the Return key; a click is handled by the view and leaves the menu open.
            let item = ActionItem(title()) { set(!isOn()) }
            item.view = MenuTickView(title: title, symbol: symbol, isOn: isOn, set: set)
            return item
        case .colors(let title, let current, let allowInherit, let pick):
            let item = ActionItem(title) {}   // with an action, so the arrow keys reach it
            item.view = MenuColorView(title: title, current: current, allowInherit: allowInherit, pick: pick)
            return item
        case .submenu(let title, let symbol, let lines):
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.image = image(symbol)
            item.submenu = make(lines)
            return item
        }
    }

    nonisolated static func image(_ symbol: String, tint: NSColor? = nil) -> NSImage? {
        var look = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        if let tint { look = look.applying(.init(paletteColors: [tint])) }
        guard let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(look) else { return nil }
        // All on the same width, so the titles start on one line.
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { rect in
            let scale = min(1, rect.width / icon.size.width, rect.height / icon.size.height)
            let size = NSSize(width: icon.size.width * scale, height: icon.size.height * scale)
            icon.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
            return true
        }
        image.isTemplate = tint == nil
        return image
    }

    /// Hands the keyboard to our own rows: the system leaves Space, Return and ←/→ to them.
    private final class KeyFocus: NSObject, NSMenuDelegate {
        static let shared = KeyFocus()
        func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
            for other in menu.items {
                other.view?.needsDisplay = true
                // Red can't be read on the highlight.
                if let red = other as? ActionItem, red.isDestructive { red.isRed = other !== item }
            }
            guard let view = item?.view, view.acceptsFirstResponder else { return }
            view.window?.makeFirstResponder(view)
        }
    }

    private final class ActionItem: NSMenuItem {
        private let run: () -> Void
        var symbol = ""
        private(set) var isDestructive = false
        var isRed = false {
            didSet {
                isDestructive = isDestructive || isRed
                image = RowMenu.image(symbol, tint: isRed ? .systemRed : nil)
                attributedTitle = NSAttributedString(string: title, attributes: [
                    .foregroundColor: isRed ? NSColor.systemRed : .selectedMenuItemTextColor, .font: NSFont.menuFont(ofSize: 0)])
            }
        }
        init(_ title: String, _ run: @escaping () -> Void) {
            self.run = run
            super.init(title: title, action: #selector(fire), keyEquivalent: "")
            target = self
        }
        required init(coder: NSCoder) { fatalError() }
        @objc private func fire() { run() }
    }
}

/// Where the system draws its menu items, so our own rows line up with them.
private enum MenuMetrics {
    static let isNew: Bool = { if #available(macOS 26, *) { return true } else { return false } }()
    static let iconCenter: CGFloat = isNew ? 24 : 22
    static let text: CGFloat = isNew ? 40 : 36
    static let trailing: CGFloat = isNew ? 16 : 14
    static let row: CGFloat = isNew ? 24 : 22
    static let inset: CGFloat = 5
    static let radius: CGFloat = isNew ? 8 : 4
}

/// The small title above a group.
private final class MenuHeaderView: NSView {
    static let look: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold), .foregroundColor: NSColor.secondaryLabelColor]
    private let title: String
    init(_ title: String) {
        self.title = title
        super.init(frame: NSRect(x: 0, y: 0, width: ceil((title as NSString).size(withAttributes: Self.look).width) + MenuMetrics.iconCenter + MenuMetrics.trailing, height: 22))
        autoresizingMask = .width
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) { (title as NSString).draw(at: NSPoint(x: MenuMetrics.iconCenter - 7.5, y: 3), withAttributes: Self.look) }
}

/// A menu row with a switch. A click flips it and leaves the menu open.
final class MenuTickView: NSView {
    private let title: () -> String, symbol: String?, isOn: () -> Bool, set: (Bool) -> Void
    private var hovered = false { didSet { if hovered != oldValue { needsDisplay = true } } }
    private static let knob = NSSize(width: 26, height: 15)

    init(title: @escaping () -> String, symbol: String?, isOn: @escaping () -> Bool, set: @escaping (Bool) -> Void) {
        self.title = title; self.symbol = symbol; self.isOn = isOn; self.set = set
        let width = (title() as NSString).size(withAttributes: [.font: NSFont.menuFont(ofSize: 0)]).width
        super.init(frame: NSRect(x: 0, y: 0, width: ceil(width) + (symbol == nil ? MenuMetrics.iconCenter - 8 : MenuMetrics.text) + 24 + Self.knob.width + MenuMetrics.trailing,
                                 height: MenuMetrics.row))
        autoresizingMask = .width
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); hovered = false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Kept here: passed on, the menu would take the press for a click on an ordinary item.
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { flip() }
    // Held down with the right button and released here.
    override func rightMouseUp(with event: NSEvent) { flip() }

    override var acceptsFirstResponder: Bool { true }
    override var focusRingType: NSFocusRingType { get { .none } set {} }
    override func keyDown(with event: NSEvent) {
        if [36, 49, 76].contains(event.keyCode) { flip() } else { super.keyDown(with: event) }
    }

    func flip() {
        set(!isOn())
        superview?.needsDisplay = true
        // The other rows may have changed with it (a track type opens only one category).
        enclosingMenuItem?.menu?.items.forEach { $0.view?.needsDisplay = true }
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    override func accessibilityLabel() -> String? { title() }
    override func accessibilityValue() -> Any? { isOn() ? 1 : 0 }
    override func accessibilityPerformPress() -> Bool { flip(); return true }

    override func draw(_ dirtyRect: NSRect) {
        let lit = hovered || enclosingMenuItem?.isHighlighted == true, on = isOn()
        if lit {
            NSColor.labelColor.withAlphaComponent(0.09).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: MenuMetrics.inset, dy: 0), xRadius: MenuMetrics.radius, yRadius: MenuMetrics.radius).fill()
        }
        if let symbol, let image = RowMenu.image(symbol, tint: on ? NSColor(Color.accent) : NSColor.labelColor.withAlphaComponent(0.85)) {
            image.draw(in: NSRect(x: MenuMetrics.iconCenter - image.size.width / 2, y: bounds.midY - image.size.height / 2, width: image.size.width, height: image.size.height))
        }
        let text = NSAttributedString(string: title(), attributes: [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.labelColor])
        text.draw(at: NSPoint(x: symbol == nil ? MenuMetrics.iconCenter - 8 : MenuMetrics.text, y: bounds.midY - text.size().height / 2))

        let track = NSRect(x: bounds.maxX - MenuMetrics.trailing - Self.knob.width, y: bounds.midY - Self.knob.height / 2, width: Self.knob.width, height: Self.knob.height)
        (on ? NSColor(Color.accent) : NSColor.labelColor.withAlphaComponent(0.2)).setFill()
        NSBezierPath(roundedRect: track, xRadius: track.height / 2, yRadius: track.height / 2).fill()
        let d = track.height - 4
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: on ? track.maxX - d - 2 : track.minX + 2, y: track.minY + 2, width: d, height: d)).fill()
    }
}

/// A row of colour dots under its title. The title names the dot under the mouse.
final class MenuColorView: NSView {
    private enum Dot { case none, color(ColorDef, String), new }
    private let title: String, allowInherit: Bool, pick: (String?) -> Void
    private var current: String?
    private let dots: [Dot]
    private var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }
    private static let step: CGFloat = 23, size: CGFloat = 15, perRow = 11
    private static let top: CGFloat = 24

    init(title: String, current: String?, allowInherit: Bool, pick: @escaping (String?) -> Void) {
        self.title = title; self.current = current; self.allowInherit = allowInherit; self.pick = pick
        dots = [.none] + MenuColors.labels.compactMap { l in ColorPalette.color(l.id).map { .color($0, l.name) } } + [.new]
        let rows = (dots.count + Self.perRow - 1) / Self.perRow
        let font = NSFont.menuFont(ofSize: NSFont.smallSystemFontSize)
        let text = (title as NSString).size(withAttributes: [.font: font]).width
        super.init(frame: NSRect(x: 0, y: 0, width: max(CGFloat(min(dots.count, Self.perRow)) * Self.step, ceil(text)) + MenuMetrics.iconCenter + MenuMetrics.trailing - 8,
                                 height: Self.top + CGFloat(rows) * Self.step + 3))
        autoresizingMask = .width
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { hovered = index(event) }
    override func mouseEntered(with event: NSEvent) { hovered = index(event) }
    override func mouseExited(with event: NSEvent) { hovered = nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { if let i = index(event) { choose(i) } }
    override func rightMouseUp(with event: NSEvent) { if let i = index(event) { choose(i) } }

    override var acceptsFirstResponder: Bool { true }
    override var focusRingType: NSFocusRingType { get { .none } set {} }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123: hovered = max(0, (hovered ?? 1) - 1)
        case 124: hovered = min(dots.count - 1, (hovered ?? -1) + 1)
        case 36, 49, 76: if let hovered { choose(hovered) }
        default: super.keyDown(with: event)
        }
    }
    override func resignFirstResponder() -> Bool { hovered = nil; return true }

    /// The square a dot can be clicked in.
    private func cell(_ i: Int) -> NSRect {
        NSRect(x: MenuMetrics.iconCenter - Self.step / 2 + CGFloat(i % Self.perRow) * Self.step, y: Self.top + CGFloat(i / Self.perRow) * Self.step, width: Self.step, height: Self.step)
    }
    private func index(_ event: NSEvent) -> Int? {
        let p = convert(event.locationInWindow, from: nil)
        return dots.indices.first { cell($0).contains(p) }
    }

    private func id(_ dot: Dot) -> String? {
        switch dot {
        case .none: return ColorPalette.noneID
        case .color(let def, _): return def.id
        case .new: return nil
        }
    }
    private func isCurrent(_ dot: Dot) -> Bool {
        guard let id = id(dot) else { return false }
        return id == current || (id == ColorPalette.noneID && current == nil && !allowInherit)
    }

    func choose(_ i: Int) {
        guard let id = id(dots[i]) else {
            let pick = pick, start = current.flatMap(ColorPalette.color).map { ColorHex.format(($0.red, $0.green, $0.blue)) }
            enclosingMenuItem?.menu?.cancelTracking()
            // Previews live; on Done the colour joins the menu (Settings → Appearance names it) and is used.
            DispatchQueue.main.async {
                ColorWell.shared.open(initial: start, onChange: { pick($0) }, onClose: { final in
                    guard let final, let id = MenuColors.add(final) else { return }
                    pick(id)
                })
            }
            return
        }
        // The chosen colour again: back to no colour of its own (a rule may colour it then).
        current = isCurrent(dots[i]) ? nil : id
        pick(current ?? (allowInherit ? nil : ColorPalette.noneID))
        needsDisplay = true
    }

    private var caption: String {
        guard let hovered else { return title }
        switch dots[hovered] {
        case .none: return title + ": " + Loc.t("keine", "None")
        case .new: return Loc.t("Neue Farbe …", "New Color …")
        case .color(_, let name): return title + ": " + name
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSAttributedString(string: caption, attributes: MenuHeaderView.look)
            .draw(at: NSPoint(x: MenuMetrics.iconCenter - Self.size / 2, y: 6))
        for (i, dot) in dots.enumerated() {
            let c = cell(i), size = hovered == i ? Self.size + 2 : Self.size
            let r = NSRect(x: c.midX - size / 2, y: c.midY - size / 2, width: size, height: size)
            let circle = NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5))
            circle.lineWidth = 1.2
            switch dot {
            case .color(let def, _):
                NSColor(srgbRed: def.red, green: def.green, blue: def.blue, alpha: 1).setFill()
                circle.fill()
                NSColor.labelColor.withAlphaComponent(0.18).setStroke()
                circle.stroke()
            case .none, .new:
                NSColor.secondaryLabelColor.setStroke()
                circle.stroke()
                let line = NSBezierPath()
                line.lineWidth = 1.2
                if case .none = dot {
                    line.move(to: NSPoint(x: r.minX + 3.2, y: r.maxY - 3.2)); line.line(to: NSPoint(x: r.maxX - 3.2, y: r.minY + 3.2))
                } else {
                    line.move(to: NSPoint(x: r.midX - 3.5, y: r.midY)); line.line(to: NSPoint(x: r.midX + 3.5, y: r.midY))
                    line.move(to: NSPoint(x: r.midX, y: r.midY - 3.5)); line.line(to: NSPoint(x: r.midX, y: r.midY + 3.5))
                }
                line.stroke()
            }
            if isCurrent(dot) {
                let ring = NSBezierPath(ovalIn: r.insetBy(dx: -2.5, dy: -2.5))
                ring.lineWidth = 1.8
                NSColor(Color.accent).setStroke()
                ring.stroke()
            }
        }
    }
}

#if DEBUG
extension RowMenuView {
    /// Developer aid: opens the menu of the nth row, saves pictures of it before and after flipping its
    /// switches (or pressing HM_MENU_KEYS), and says whether it stayed open.
    static func snapshotMenu(row: Int, to path: String) {
        let rows = all.allObjects.filter { $0.window != nil && !$0.visibleRect.isEmpty }.sorted {
            let a = $0.convert($0.bounds, to: nil), b = $1.convert($1.bounds, to: nil)
            return abs(a.minX - b.minX) > 100 ? a.minX < b.minX : a.maxY != b.maxY ? a.maxY > b.maxY : a.minX < b.minX
        }
        // HM_MENU_CHECK: does a right-click on each row find that row, and only that one?
        if Dev.env("HM_MENU_CHECK") != nil {
            var checked = 0, wrong = 0
            for row in rows {
                let shown = row.convert(row.bounds.intersection(row.visibleRect), to: nil).insetBy(dx: 2, dy: 2)
                guard !shown.isEmpty, let window = row.window else { continue }
                for p in [NSPoint(x: shown.midX, y: shown.midY), NSPoint(x: shown.minX, y: shown.minY), NSPoint(x: shown.maxX, y: shown.maxY)] {
                    checked += 1
                    if self.row(at: p, in: window) !== row || all.allObjects.filter({ $0.window === window && shows($0, p) }).count != 1 { wrong += 1 }
                }
            }
            print("rows \(rows.count), points \(checked), wrong \(wrong)")
            exit(0)
        }
        guard rows.indices.contains(row) else { return print("rows: \(rows.count)") }
        func menuWindows() -> [NSWindow] { NSApp.windows.filter { $0.isVisible && $0.level == .popUpMenu } }
        func views(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(views) }
        func save(_ name: String) {
            typealias Shot = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
            guard let window = menuWindows().last, let f = dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImage"),
                  let image = unsafeBitCast(f, to: Shot.self)(.null, 8, UInt32(window.windowNumber), 0)?.takeRetainedValue() else { return print("no picture, windows: \(menuWindows().count)") }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + name + ".png"))
        }
        var step = 0, ticks: [MenuTickView] = []
        let timer = Timer(timeInterval: 0.9, repeats: true) { timer in
            MainActor.assumeIsolated {
                step += 1
                if step == 1 { ticks = menuWindows().flatMap { views($0.contentView!) }.compactMap { $0 as? MenuTickView } }
                switch step {
                case 1: save("-1")
                case 2 where Dev.env("HM_MENU_KEYS") != nil:   // e.g. "125,125,49": down, down, space
                    for code in Dev.env("HM_MENU_KEYS")!.split(separator: ",").compactMap({ UInt16($0) }) {
                        for type in [NSEvent.EventType.keyDown, .keyUp] {
                            let text = code == 125 ? "\u{F701}" : code == 124 ? "\u{F703}" : code == 36 ? "\r" : " "
                            if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                                        context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) { NSApp.postEvent(e, atStart: false) }
                        }
                    }
                case 2: ticks.forEach { $0.flip() }
                case 3: print("switches: \(ticks.count), on: \(ticks.filter { $0.accessibilityValue() as? Int == 1 }.count), menu still open: \(!menuWindows().isEmpty)"); save("-2")
                default: timer.invalidate(); exit(0)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        let r = rows[row].convert(rows[row].bounds, to: nil)
        var menu = RowMenu.make(rows[row].lines())
        if let title = Dev.env("HM_MENU_SUB"), let sub = menu.items.first(where: { $0.title == title })?.submenu { menu.items.first { $0.title == title }?.submenu = nil; menu = sub }
        RowMenu.open(menu, at: rows[row].window!.convertPoint(toScreen: NSPoint(x: r.midX, y: r.midY)))
    }
}
#endif
