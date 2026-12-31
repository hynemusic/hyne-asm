import Foundation

/// The pages of the settings window, in the order of the sidebar.
public enum SettingsPage: String, CaseIterable, Sendable {
    case library, profiles, appearance, open, insert, search, stats, connection

    public var title: String {
        switch self {
        case .library: return Loc.t("Bibliothek", "Library")
        case .profiles: return Loc.t("Profile", "Profiles")
        case .appearance: return Loc.t("Aussehen", "Appearance")
        case .open: return Loc.t("Öffnen & Tasten", "Open & Shortcuts")
        case .insert: return Loc.t("Einfügen & Fenster", "Insert & Windows")
        case .search: return Loc.t("Suche & Projekte", "Search & Projects")
        case .stats: return Loc.t("Statistik", "Stats")
        case .connection: return Loc.t("Verbindung", "Connection")
        }
    }

    public var group: SettingsGroup {
        switch self {
        case .library, .profiles, .appearance: return .menu
        case .open, .insert, .search: return .live
        case .stats, .connection: return .app
        }
    }
}

/// The headings in the sidebar.
public enum SettingsGroup: CaseIterable, Sendable {
    case menu, live, app

    public var title: String {
        switch self {
        case .menu: return Loc.t("Dein Menü", "Your Menu")
        case .live: return Loc.t("In Live", "In Live")
        case .app: return Loc.t("App", "App")
        }
    }

    public var pages: [SettingsPage] { SettingsPage.allCases.filter { $0.group == self } }
}
