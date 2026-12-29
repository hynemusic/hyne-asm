import AppKit
import ApplicationServices
import HMLauncherCore

enum Permissions {
    static var isTrusted: Bool {
        #if DEBUG
        if denied { return false }
        #endif
        return AXIsProcessTrusted()
    }
    #if DEBUG
    /// Developer aid: HM_DENIED=1 acts as if macOS didn't allow the clicks.
    nonisolated(unsafe) static var denied = Dev.env("HM_DENIED") != nil
    #endif

    static var systemVersion: OperatingSystemVersion {
        // Developer aid: HM_MACOS=27.3 shows the texts of another macOS.
        if let v = Dev.env("HM_MACOS")?.split(separator: ".").compactMap({ Int($0) }), v.count == 2 {
            return OperatingSystemVersion(majorVersion: v[0], minorVersion: v[1], patchVersion: 0)
        }
        return ProcessInfo.processInfo.operatingSystemVersion
    }

    static var pane: ClickPermission { ClickPermission.pane(for: systemVersion) }

    /// Shows macOS's own question. Since 27.3 nothing appears, but the app then stands under "Recently Requested" for a while.
    static func prompt() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openSettings() {
        prompt()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
