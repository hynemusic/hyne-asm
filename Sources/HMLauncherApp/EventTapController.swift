import AppKit
import HMLauncherCore

/// Global session event tap: the click that opens the menu (double right-click by default) → panel, keys → panel while open, close-window shortcuts.
/// Active only while Ableton Live is frontmost. Handlers return true to swallow the event.
@MainActor
final class EventTapController {
    var onMenuClick: ((CGPoint) -> Void)?
    /// Which click opens the menu.
    var menuClick: (() -> MenuClick)?
    var isMenuKey: ((UInt16, ModifierSet) -> Bool)?
    /// One physical press that arrived twice.
    var onDuplicateClick: (() -> Void)?
    /// A plain or ⇧ left click in Live (screen coordinates, origin top left, and whether ⇧ is held);
    /// true swallows it, with its drags and mouse-up.
    var onClick: ((CGPoint, Bool) -> Bool)?
    var isPanelVisible: (() -> Bool)?
    var isPointInPanel: ((CGPoint) -> Bool)?
    var panelKeyHandler: ((PanelKey) -> Bool)?
    var panelBindings: (() -> PanelKeyBindings)?
    var shortcutHandler: ((UInt16, ModifierSet) -> Bool)?
    /// Cursor keys go to the text (quick search) before the panel's bindings.
    var movesTextCursor: (() -> Bool)?

    /// Every right-click that arrives, and whether it was in Live: tells a missing permission from a slow double-click.
    var onRightClick: ((Bool) -> Void)?

    private let monitor: LiveAppMonitor
    private var detector = DoubleRightClickDetector(interval: NSEvent.doubleClickInterval)
    private var detectorClick = MenuClick.doubleRight
    /// The button whose last press was swallowed: its release goes with it.
    private var swallowUpOf: Int?
    private var swallowedLast = false
    private var swallowingLeftClick = false
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    init(monitor: LiveAppMonitor) { self.monitor = monitor }

    /// Follows the permission: starts listening once it is there, stops when it is taken away (a tap left behind can
    /// freeze the mouse, and stays deaf when the permission comes back). Returns whether it listens.
    @discardableResult
    func check() -> Bool {
        guard Permissions.isTrusted else { stop(); return false }
        if let tap, !CGEvent.tapIsEnabled(tap: tap) { stop() }
        return start()
    }

    var isListening: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    private func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
        swallowUpOf = nil
        swallowingLeftClick = false
    }

    private func start() -> Bool {
        guard tap == nil else { return true }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                    .otherMouseDown, .otherMouseUp, .keyDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: eventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    #if DEBUG
    /// Developer aid: as if the event had come through the tap.
    func feed(_ type: CGEventType, _ event: CGEvent) -> Bool { handle(type, event) }
    #endif

    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if !Permissions.isTrusted { stop() } else if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .leftMouseDown:
            detector.reset()
            swallowingLeftClick = leftMouseDown(event)
            return swallowingLeftClick
        case .leftMouseDragged:
            return swallowingLeftClick
        case .leftMouseUp:
            defer { swallowingLeftClick = false }
            return swallowingLeftClick
        case .rightMouseDown:
            return menuButtonDown(1, event)
        case .otherMouseDown:
            return menuButtonDown(Int(event.getIntegerValueField(.mouseEventButtonNumber)), event)
        case .rightMouseUp:
            return menuButtonUp(1, event)
        case .otherMouseUp:
            return menuButtonUp(Int(event.getIntegerValueField(.mouseEventButtonNumber)), event)
        case .keyDown:
            detector.reset()
            return keyDown(event)
        default:
            return false
        }
    }

    /// ⌥, ⌘ and ⌃ clicks always reach Live untouched, so its own controls stay usable.
    private func leftMouseDown(_ event: CGEvent) -> Bool {
        let mods = Self.modifiers(event.flags)
        guard mods.isEmpty || mods == [.shift], monitor.isLiveFrontmost,
              !(isPointInPanel?(NSEvent.mouseLocation) ?? false) else { return false }
        return onClick?(event.location, mods == [.shift]) ?? false
    }

    private func menuButtonDown(_ button: Int, _ event: CGEvent) -> Bool {
        let click = menuClick?() ?? .doubleRight
        if click != detectorClick || detector.interval != NSEvent.doubleClickInterval {
            detector = DoubleRightClickDetector(interval: NSEvent.doubleClickInterval, presses: click.presses)
            detectorClick = click
        }
        guard button == 1 || button == click.button else { detector.reset(); return false }
        // Like key presses: the notification that Live is in front can be late or missing.
        monitor.refresh(target: pid_t(event.getIntegerValueField(.eventTargetUnixProcessID)))
        if button == 1 { onRightClick?(monitor.isLiveFrontmost) }
        guard click.matches(button: button, modifiers: Self.modifiers(event.flags)), monitor.isLiveFrontmost,
              !(isPointInPanel?(NSEvent.mouseLocation) ?? false) else { detector.reset(); return false }
        switch detector.rightMouseDown(at: Self.time(of: event), x: event.location.x, y: event.location.y) {
        case .passThrough:
            swallowedLast = false
            return false
        case .duplicate: // goes wherever the press it repeats went
            onDuplicateClick?()
            if swallowedLast { swallowUpOf = button }
            return swallowedLast
        case .openPanel:
            swallowedLast = true
            swallowUpOf = button
            if click.presses > 1 { closeLiveContextMenu() }
            onMenuClick?(NSEvent.mouseLocation)
            return true
        }
    }

    private func menuButtonUp(_ button: Int, _ event: CGEvent) -> Bool {
        if button == detectorClick.button { detector.rightMouseUp(at: Self.time(of: event)) }
        guard swallowUpOf == button else { return false }
        swallowUpOf = nil
        return true
    }

    /// Clicks made by other apps can come without a time.
    private static func time(of event: CGEvent) -> TimeInterval {
        event.timestamp == 0 ? ProcessInfo.processInfo.systemUptime : Double(event.timestamp) / 1_000_000_000
    }

    /// The first right-click already opened Live's context menu; Escape closes it.
    private func closeLiveContextMenu() {
        guard let pid = monitor.livePID else { return }
        for down in [true, false] {
            CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.postToPid(pid)
        }
    }

    private func keyDown(_ event: CGEvent) -> Bool {
        let mods = Self.modifiers(event.flags)
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        // Before the open panel, which would take it as typing (⌥Space): the same keys close it again.
        if isPanelVisible?() == true, isMenuKey?(keyCode, mods) != true {
            if movesTextCursor?() == true, let key = Self.cursorKey(keyCode, mods) {
                return panelKeyHandler?(key) ?? false
            }
            if let key = panelBindings?().key(for: KeyCombo(keyCode: keyCode, modifiers: mods)) {
                return panelKeyHandler?(key) ?? false
            }
            if let key = Self.editKey(keyCode, mods, event) {
                return panelKeyHandler?(key) ?? false
            }
            if mods.isDisjoint(with: [.cmd, .ctrl]), let key = Self.textKey(keyCode, event) {
                return panelKeyHandler?(key) ?? false
            }
        }
        monitor.refresh(target: pid_t(event.getIntegerValueField(.eventTargetUnixProcessID)))
        guard monitor.isLiveFrontmost else { return false }
        // Held down, the menu key would open and close the panel over and over.
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0, isMenuKey?(keyCode, mods) == true { return true }
        return shortcutHandler?(keyCode, mods) ?? false
    }

    static func modifiers(_ flags: CGEventFlags) -> ModifierSet {
        var m: ModifierSet = []
        if flags.contains(.maskCommand) { m.insert(.cmd) }
        if flags.contains(.maskAlternate) { m.insert(.alt) }
        if flags.contains(.maskShift) { m.insert(.shift) }
        if flags.contains(.maskControl) { m.insert(.ctrl) }
        return m
    }

    /// macOS text-field editing for the filter / quick search: ⌘A select all, ⌥⌫ delete word, ⌘⌫ delete to start.
    /// (Without this, ⌘A would reach Live and select everything in the set.)
    static func editKey(_ keyCode: UInt16, _ mods: ModifierSet, _ event: CGEvent) -> PanelKey? {
        if keyCode == 51 {
            if mods.contains(.cmd) { return .deleteToStart }
            if mods.contains(.alt) { return .deleteWord }
            return nil
        }
        if mods == [.cmd], NSEvent(cgEvent: event)?.charactersIgnoringModifiers?.lowercased() == "a" { return .selectAll }
        return nil
    }

    /// Moving in the quick search's text: arrows, by word with ⌥ or ⌃, Home / End (also ⌘ + arrows), forward delete.
    static func cursorKey(_ keyCode: UInt16, _ mods: ModifierSet) -> PanelKey? {
        switch (keyCode, mods.subtracting(.shift)) {
        case (123, []): return .left
        case (124, []): return .right
        case (123, [.alt]), (123, [.ctrl]): return .wordLeft
        case (124, [.alt]), (124, [.ctrl]): return .wordRight
        case (123, [.cmd]), (115, []): return .home
        case (124, [.cmd]), (119, []): return .end
        case (117, []): return .deleteForward
        default: return nil
        }
    }

    /// Fixed panel keys: ⌫ edits the filter, digits pick rows, everything printable filters.
    /// Navigation keys come from the rebindable PanelKeyBindings.
    static func textKey(_ keyCode: UInt16, _ event: CGEvent) -> PanelKey? {
        switch keyCode {
        case 51: return .backspace
        case 36, 76, 48, 53, 115...117, 119, 121, 123...126: return nil // unbound navigation keys do nothing
        default:
            guard let ch = NSEvent(cgEvent: event)?.characters?.first,
                  !ch.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
            if let d = ch.wholeNumberValue, ch.isASCII { return .digit(d) }
            // ⇧ + a digit key (pinned mode) types "!" etc.; it still picks the row.
            if event.flags.contains(.maskShift), let d = DigitKeys.digit(forKeyCode: keyCode) { return .digit(d) }
            return .character(ch)
        }
    }
}

private func eventTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let controller = Unmanaged<EventTapController>.fromOpaque(refcon).takeUnretainedValue()
    let swallow = MainActor.assumeIsolated { controller.handle(type, event) }
    return swallow ? nil : Unmanaged.passUnretained(event)
}
