import Foundation

/// The mouse click in Live that opens the panel.
public enum MenuClick: String, Codable, CaseIterable, Sendable {
    case doubleRight, tripleRight, altRight, middle, button4, button5, off

    /// 1 = right, 2 = middle, 3 and 4 = the side buttons (macOS numbering); nil = no click opens it.
    public var button: Int? {
        switch self {
        case .doubleRight, .tripleRight, .altRight: return 1
        case .middle: return 2
        case .button4: return 3
        case .button5: return 4
        case .off: return nil
        }
    }

    public var presses: Int {
        switch self {
        case .doubleRight: return 2
        case .tripleRight: return 3
        default: return 1
        }
    }

    /// Whether a press of `button` with these keys held counts.
    public func matches(button: Int, modifiers: ModifierSet) -> Bool {
        guard button == self.button else { return false }
        switch self {
        case .doubleRight, .tripleRight: return true
        case .altRight: return modifiers == [.alt]
        default: return modifiers.isEmpty
        }
    }

    public var label: String {
        switch self {
        case .doubleRight: return Loc.t("Doppelter Rechtsklick", "Double right-click")
        case .tripleRight: return Loc.t("Dreifacher Rechtsklick", "Triple right-click")
        case .altRight: return Loc.t("⌥ + Rechtsklick", "⌥ + right-click")
        case .middle: return Loc.t("Mittlere Maustaste", "Middle mouse button")
        case .button4: return Loc.t("Seitentaste 4 (Zurück)", "Side button 4 (Back)")
        case .button5: return Loc.t("Seitentaste 5 (Vor)", "Side button 5 (Forward)")
        case .off: return Loc.t("Aus", "Off")
        }
    }
}

/// How the panel opens in Live. Stored as an optional block in the config, so files without it keep their exact form.
public struct OpenMenuSettings: Codable, Equatable, Sendable {
    public var click = MenuClick.doubleRight
    /// Opens (or closes) the panel at the pointer; empty = off (the default).
    public var keys: [KeyCombo] = []

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        click = try c.decodeIfPresent(MenuClick.self, forKey: .click) ?? .doubleRight
        keys = try c.decodeIfPresent([KeyCombo].self, forKey: .keys) ?? []
    }

    public static let `default` = OpenMenuSettings()

    /// "Double right-click", "Middle mouse button / ⌥Space"; nil when nothing opens it.
    public func summary(describe: (KeyCombo) -> String) -> String? {
        let ways = (click == .off ? [] : [click.label]) + keys.map(describe)
        return ways.isEmpty ? nil : ways.joined(separator: " / ")
    }
}

public extension LauncherConfig {
    /// "Open the menu"; checked before every other shortcut.
    func isOpenMenuShortcut(keyCode: UInt16, modifiers: ModifierSet) -> Bool {
        openMenuSettings.keys.contains(KeyCombo(keyCode: keyCode, modifiers: modifiers))
    }
}
