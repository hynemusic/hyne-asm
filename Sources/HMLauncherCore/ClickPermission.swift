import Foundation

/// Where macOS keeps the permission to notice clicks and keys in other apps.
/// Up to 27.2 the app asks and the user flips a switch under "Accessibility". Since 27.3 that list is for assistive apps;
/// others are added by hand under "System & App Protection Override", and asking shows nothing.
public enum ClickPermission: Sendable {
    case accessibility, protectionOverride

    public static func pane(for version: OperatingSystemVersion) -> ClickPermission {
        (version.majorVersion, version.minorVersion) >= (27, 3) ? .protectionOverride : .accessibility
    }

    public var paneName: String {
        switch self {
        case .accessibility: return Loc.t("Bedienungshilfen", "Accessibility")
        case .protectionOverride: return "System & App Protection Override"
        }
    }

    /// What to do in System Settings → Privacy & Security, in order.
    public var steps: [String] {
        switch self {
        case .accessibility:
            return [Loc.t("Öffne Datenschutz & Sicherheit → Bedienungshilfen.", "Open Privacy & Security → Accessibility."),
                    Loc.t("Schalte „HYNE Ableton Shortcuts Manager“ ein.", "Switch on “HYNE Ableton Shortcuts Manager”.")]
        case .protectionOverride:
            return [Loc.t("Öffne Datenschutz & Sicherheit → System & App Protection Override.",
                          "Open Privacy & Security → System & App Protection Override."),
                    Loc.t("Klick auf + und wähle „HYNE Ableton Shortcuts Manager“.", "Click + and choose “HYNE Ableton Shortcuts Manager”."),
                    Loc.t("Klick auf den grauen Knopf „Override System Protections“ (oder „Bypass …“). Mit „Choose Apps“ kommen die Klicks nicht an.",
                          "Click the grey button “Override System Protections” (or “Bypass …”). With “Choose Apps” the clicks don't arrive."),
                    Loc.t("Bestätige die Punkte und gib dein Passwort ein.", "Confirm the items and enter your password.")]
        }
    }
}
