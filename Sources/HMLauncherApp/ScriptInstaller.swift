import AppKit
import HMLauncherCore

/// Puts the app's copy of the Live script into the User Library Live uses.
enum ScriptInstaller {
    /// Version of the Live that is open, e.g. "12.4.7" (its settings folder is named after it).
    static var runningLiveVersion: String? {
        guard let url = NSWorkspace.shared.runningApplications.first(where: LiveAppMonitor.isLive)?.bundleURL,
              let version = Bundle(url: url)?.infoDictionary?["CFBundleShortVersionString"] as? String else { return nil }
        return version.split(separator: " ").first.map(String.init)
    }

    @MainActor static var userLibrary: URL { LibraryLocations.userLibrary(liveVersion: runningLiveVersion) }

    private static var source: URL { (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent(LiveScript.name) }

    static func state(in library: URL) -> LiveScript.State { LiveScript.state(source: source, library: library) }

    /// A copy of the script to put into Live by hand, in the app's own support folder.
    static func exportCopy() throws -> URL { try LiveScript.export(from: source, to: ConfigStore.defaultURL.deletingLastPathComponent()) }

    static func install(into library: URL) throws { try LiveScript.install(from: source, into: library) }
}
