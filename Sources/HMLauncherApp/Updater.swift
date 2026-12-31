import AppKit
import Security
import SwiftUI
import HMLauncherCore

/// Looks for a newer version on GitHub and replaces the app with it.
@MainActor
final class Updater: ObservableObject {
    enum State: Equatable {
        case idle, checking, upToDate, installing
        case downloading(Double)
        case failed(String)
    }

    @Published private(set) var state = State.idle
    @Published private(set) var update: AppUpdate?
    private var timer: Timer?

    /// Nil when the app runs outside its bundle (development).
    static let version = Dev.env("HM_UPDATE_CURRENT") ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    static let releases = URL(string: "https://github.com/hynemusic/hyne-asm/releases/latest")!

    var isBusy: Bool {
        switch state {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    /// Now and then once a day, as long as `allowed` says so.
    func start(allowed: @escaping () -> Bool) {
        #if DEBUG
        if Dev.env("HM_UPDATE_FEED") == nil { return } // test runs stay off the network
        #endif
        let look: @MainActor () -> Void = { [weak self] in
            guard allowed(), let self, !self.isBusy else { return }
            Task { await self.check(byHand: false) }
        }
        look()
        let timer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { _ in MainActor.assumeIsolated(look) }
        timer.tolerance = 600
        self.timer = timer
    }

    /// A check nobody asked for stays silent when it fails.
    func check(byHand: Bool) async {
        guard !isBusy else { return }
        state = .checking
        do {
            var request = URLRequest(url: Dev.env("HM_UPDATE_FEED").flatMap(URL.init(string:)) ?? Updates.list, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("HYNE-ASM", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: request)
            update = try Updates.newest(in: data, for: .mac, current: Self.version ?? "")
            state = update == nil ? .upToDate : .idle
        } catch {
            state = byHand ? .failed(Loc.t("GitHub ist gerade nicht erreichbar. Versuch es später noch einmal.", "GitHub can't be reached right now. Try again later.")) : .idle
        }
    }

    func install() async {
        guard let update, !isBusy else { return }
        state = .downloading(0)
        do {
            let file = try await download(update)
            defer { try? FileManager.default.removeItem(at: file) }
            state = .installing
            let app = Bundle.main.bundleURL
            try await Task.detached(priority: .userInitiated) { try AppReplacer.replace(app, withArchive: file, update: update) }.value
            AppReplacer.reopen(app, after: ProcessInfo.processInfo.processIdentifier)
            NSApp.terminate(nil)
        } catch let error as AppReplacer.Failure {
            state = .failed(error.text)
        } catch {
            state = .failed(Loc.t("Das Laden hat nicht geklappt. Prüf deine Internetverbindung und versuch es noch einmal.", "The download didn't work. Check your internet connection and try again."))
        }
    }

    private func download(_ update: AppUpdate) async throws -> URL {
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("hyneasm-\(UUID().uuidString).zip")
        if let local = Dev.env("HM_UPDATE_FILE") {
            try FileManager.default.copyItem(at: URL(fileURLWithPath: local), to: target)
            return target
        }
        var watch: NSKeyValueObservation?
        defer { watch?.invalidate() }
        return try await withCheckedThrowingContinuation { done in
            let task = URLSession.shared.downloadTask(with: update.download) { file, response, error in
                do {
                    guard let file, (response as? HTTPURLResponse)?.statusCode == 200 else { throw error ?? URLError(.badServerResponse) }
                    try FileManager.default.moveItem(at: file, to: target) // the file is gone after this block
                    done.resume(returning: target)
                } catch { done.resume(throwing: error) }
            }
            watch = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
                let part = progress.fractionCompleted
                Task { @MainActor in if case .downloading = self?.state { self?.state = .downloading(part) } }
            }
            task.resume()
        }
    }
}

/// Swaps the installed app for the one in a downloaded zip. Nothing is touched before every check has passed.
enum AppReplacer {
    struct Failure: Error { let text: String }

    /// Every release is signed with this certificate (`scripts/verify-release.sh` checks the same one).
    private static let signature = "identifier \"local.hm.launcher\" and certificate leaf = H\"1522e1ab3fcffe7da02402f3456cd2f7154bc0b6\""

    static func replace(_ app: URL, withArchive archive: URL, update: AppUpdate) throws {
        let fm = FileManager.default
        let damaged = Failure(text: Loc.t("Die geladene Datei ist nicht in Ordnung. Es wurde nichts verändert.", "The downloaded file isn't right. Nothing was changed."))
        let blocked = Failure(text: Loc.t("HYNE ASM darf sich hier nicht selbst ersetzen. Lade die neue Version herunter und zieh sie in „Programme“.",
                                          "HYNE ASM can't replace itself here. Download the new version and drag it into Applications."))
        guard let data = try? Data(contentsOf: archive, options: .mappedIfSafe), Updates.sha256(data) == update.sha256 else { throw damaged }
        // Opened straight from the download, macOS runs a copy from a read-only place.
        guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"),
              fm.isWritableFile(atPath: app.deletingLastPathComponent().path),
              let work = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { throw blocked }
        defer { try? fm.removeItem(at: work) }

        // A zip, not the disk image people download: macOS doesn't let an app read a disk it mounted itself without asking.
        let unpacked = work.appendingPathComponent("new"), old = work.appendingPathComponent("old.app")
        guard run("/usr/bin/ditto", ["-x", "-k", archive.path, unpacked.path]),
              let new = (try? fm.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: nil))?.first(where: { $0.pathExtension == "app" }),
              isGenuine(new), Bundle(url: new)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == update.version else { throw damaged }

        do { try fm.moveItem(at: app, to: old) } catch { throw blocked }
        do { try fm.moveItem(at: new, to: app) } catch {
            try? fm.moveItem(at: old, to: app)
            throw blocked
        }
    }

    static func isGenuine(_ app: URL) -> Bool {
        var code: SecStaticCode?, requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(signature as CFString, [], &requirement) == errSecSuccess else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    /// Opens the app once this process is gone.
    static func reopen(_ app: URL, after pid: Int32) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$0\"", app.path, String(pid)]
        try? p.run()
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}

/// Card on the Connection page.
struct UpdatesCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updater: Updater

    var body: some View {
        SettingsCard("Updates", symbol: "arrow.down.circle", setting: .updates) {
            HStack(alignment: .center, spacing: DS.Space.l) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                    if let detail { SettingsCaption(detail) }
                }
                Spacer(minLength: DS.Space.m)
                if updater.isBusy { ProgressView().controlSize(.small) }
                if updater.update == nil {
                    Button(Loc.t("Jetzt suchen", "Check Now")) { Task { await updater.check(byHand: true) } }.disabled(updater.isBusy)
                } else {
                    Button(Loc.t("Jetzt aktualisieren", "Update Now")) { Task { await updater.install() } }
                        .buttonStyle(.borderedProminent).tint(.brandBlue).disabled(updater.isBusy)
                }
            }
            if let update = updater.update, !update.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(text: Loc.t("Was ist neu", "What's new"))
                    ForEach(update.notes, id: \.self) { note in
                        Text("•  " + note).font(DS.Font.secondary).foregroundColor(DS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if case .failed(let text) = updater.state {
                HStack {
                    SettingsWarning(text)
                    Spacer()
                    Button(Loc.t("Download-Seite öffnen", "Open Download Page")) { NSWorkspace.shared.open(updater.update?.page ?? Updater.releases) }.controlSize(.small)
                }
            }
            SettingsDivider()
            SettingsSwitch(Loc.t("Einmal am Tag nach Updates suchen", "Look for updates once a day"),
                           Loc.t("Fragt GitHub nach der neuesten Version. Über dich wird nichts gesendet.", "Asks GitHub for the newest version. Nothing about you is sent."),
                           isOn: Binding(get: { model.config.checksForUpdates }, set: { model.config.checksForUpdates = $0 }))
        }
    }

    private var title: String {
        if let update = updater.update { return Loc.t("Version \(update.version) ist da", "Version \(update.version) is here") }
        return updater.state == .upToDate ? Loc.t("Du hast die neueste Version", "You have the newest version") : "HYNE ASM \(Updater.version ?? "")"
    }

    private var detail: String? {
        switch updater.state {
        case .checking: return Loc.t("Suche nach Updates …", "Looking for updates …")
        case .downloading(let part): return Loc.t("Wird geladen … \(Int(part * 100)) %", "Downloading … \(Int(part * 100)) %")
        case .installing: return Loc.t("Wird geprüft und installiert …", "Checking and installing …")
        default:
            guard updater.update != nil else { return updater.state == .upToDate ? "Version \(Updater.version ?? "")" : nil }
            return Loc.t("HYNE ASM startet dabei kurz neu. Dein Menü bleibt, wie es ist.", "HYNE ASM restarts for a moment. Your menu stays as it is.")
        }
    }
}
