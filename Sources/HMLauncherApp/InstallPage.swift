import AppKit
import SwiftUI
import HMLauncherCore

/// Settings page "Install": puts the Live script into Live's User Library, shows where it went, and helps when Live doesn't connect.
struct InstallPage: View {
    @ObservedObject var model: AppModel
    @State private var error: String?
    @State private var justInstalled = false
    @State private var copied = false
    private let poll = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    static let helpURL = URL(string: "https://github.com/hynemusic/hyne-asm#connect-live")!
    static let feedbackURL = URL(string: "https://www.reddit.com/r/ableton/comments/1y0o0ar/i_built_an_opensource_ableton_shortcut_manager/")!

    var body: some View {
        PageContainer(title: Loc.t("Installation", "Install"),
                      subtitle: Loc.t("HYNE ASM spricht mit Live über das kleine Live-Script ASMbridge.",
                                      "HYNE ASM talks to Live through the small Live script ASMbridge."),
                      maxWidth: 780) { EmptyView() } content: {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                card(Loc.t("Live verbinden", "Connect Live"), symbol: "link") { steps }
                card(Loc.t("Menü öffnen", "Opening the menu"), symbol: "cursorarrow.click.2") { clicks }
                card(Loc.t("Klappt es nicht?", "Not working?"), symbol: "questionmark.circle") { help }
            }
            .padding(.bottom, DS.Space.l)
        }
        .onAppear { model.refreshScript() }
        .onChange(of: model.isConnected) { connected in if !connected { justInstalled = false } }   // Live was closed
        .onReceive(poll) { _ in if NSApp.isActive { model.refreshScript() } }
    }

    // MARK: Steps

    @ViewBuilder private var steps: some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            step(1, done: model.scriptState == .installed || runsFromElsewhere, Loc.t("ASMbridge installieren", "Install ASMbridge"), scriptText)
            Spacer(minLength: 0)
            Button(buttonTitle) { install() }
                .buttonStyle(.borderedProminent).tint(.brandBlue)
        }
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            Text(LiveScript.folder(in: model.scriptLibrary).path)
                .font(DS.Font.caption).foregroundColor(DS.textTertiary).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Button(Loc.t("Im Finder zeigen", "Show in Finder")) { showFolder() }.controlSize(.small)
            Text(Loc.t("Lieber von Hand? Kopier den Ordner ASMbridge in „Remote Scripts“ in deiner User Library. Mehr brauchst du nicht einzustellen: Nach dem Neustart von Live findet HYNE ASM es von selbst.",
                       "Rather do it by hand? Copy the ASMbridge folder into “Remote Scripts” in your User Library. There is nothing else to set: after Live restarts, HYNE ASM finds it by itself."))
                .font(DS.Font.caption).foregroundColor(DS.textTertiary).fixedSize(horizontal: false, vertical: true).padding(.top, DS.Space.s)
            HStack(spacing: DS.Space.s) {
                Button(Loc.t("ASMbridge zum Kopieren zeigen", "Show ASMbridge to copy")) { showForCopying() }
                Button(Loc.t("„Remote Scripts“ öffnen", "Open “Remote Scripts”")) { ScriptInstaller.openScriptsFolder(in: model.scriptLibrary) }
            }
            .controlSize(.small)
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(DS.Font.caption).foregroundColor(DS.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, 30)
        divider
        step(2, done: model.isConnected && !justInstalled, Loc.t("Live neu starten", "Restart Live"),
             Loc.t("Live liest neue Scripts nur beim Start ein.", "Live only picks up new scripts when it starts."))
        divider
        step(3, done: model.isConnected, Loc.t("ASMbridge in Live wählen", "Choose ASMbridge in Live"),
             model.isConnected
             ? Loc.t("Verbunden mit Live \(model.liveVersion ?? "")", "Connected to Live \(model.liveVersion ?? "")")
             : Loc.t("Live → Einstellungen → Link, Tempo & MIDI → in einer freien Zeile unter „Control Surface“ ASMbridge wählen. Input und Output bleiben auf „None“.",
                     "Live → Settings → Link, Tempo & MIDI → choose ASMbridge in a free row under “Control Surface”. Leave Input and Output on “None”."))
    }

    /// Live is connected although the script isn't in the expected folder: put there by hand, in another library.
    private var runsFromElsewhere: Bool { model.scriptState == .missing && model.isConnected }

    private var scriptText: String {
        if runsFromElsewhere { return Loc.t("Läuft in Live, aus einem anderen Ordner als dem hier.", "Running in Live, from a different folder than this one.") }
        switch model.scriptState {
        case .missing: return Loc.t("Noch nicht installiert.", "Not installed yet.")
        case .outdated: return Loc.t("Installiert, aber nicht die Version dieser App. Bitte aktualisieren.", "Installed, but not this app's version. Please update it.")
        case .installed: return Loc.t("Installiert und aktuell.", "Installed and up to date.")
        }
    }

    private var buttonTitle: String {
        switch model.scriptState {
        case .missing: return Loc.t("Installieren", "Install")
        case .outdated: return Loc.t("Aktualisieren", "Update")
        case .installed: return Loc.t("Neu installieren", "Reinstall")
        }
    }

    private func install() {
        do {
            try model.installScript()
            error = nil
            justInstalled = true
        } catch {
            self.error = Loc.t("Installation fehlgeschlagen: ", "Installation failed: ") + error.localizedDescription
        }
    }

    /// The script's folder, or the closest one that exists.
    private func showFolder() {
        let script = LiveScript.folder(in: model.scriptLibrary)
        if FileManager.default.fileExists(atPath: script.path) { NSWorkspace.shared.activateFileViewerSelecting([script]); return }
        var folder = script
        while !FileManager.default.fileExists(atPath: folder.path), folder.path != "/" { folder.deleteLastPathComponent() }
        NSWorkspace.shared.open(folder)
    }

    private func showForCopying() {
        do {
            try ScriptInstaller.showCopy()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: Double right-click

    @ViewBuilder private var clicks: some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            step(1, done: model.hasPermission, Loc.t("Klicks in Live erlauben", "Allow clicks in Live"),
                 model.hasPermission ? Loc.t("Erlaubt.", "Allowed.")
                 : Loc.t("macOS lässt HYNE ASM die Klicks noch nicht bemerken.", "macOS doesn't let HYNE ASM notice the clicks yet."))
            Spacer(minLength: 0)
            Button(Loc.t("Systemeinstellungen öffnen", "Open System Settings")) { Permissions.openSettings() }
        }
        if !model.hasPermission || (!model.panelOpened && model.rightClicks.all == 0) {
            PermissionSteps().padding(.leading, 30)
        }
        divider
        step(2, done: model.panelOpened, Loc.t("Ausprobieren in Live: ", "Try it in Live: ") + (openWays ?? Loc.t("nichts eingestellt", "nothing set")), clickText)
    }

    private var openWays: String? { model.config.openMenuSettings.summary(describe: KeyNames.describe) }

    private var clickText: String {
        if openWays == nil {
            return Loc.t("Klick und Taste sind aus. Stell eins davon unter „Tastenkürzel“ ein.", "Click and keys are both off. Set one of them under “Shortcuts”.")
        }
        if model.panelOpened { return Loc.t("Das Panel ist aufgegangen. Alles läuft.", "The panel opened. Everything works.") }
        guard model.config.openMenuSettings.click == .doubleRight else {
            return Loc.t("Einstellen kannst du das unter „Tastenkürzel“.", "You can change this under “Shortcuts”.")
        }
        if model.rightClicks.inLive > 0 {
            return Loc.t("Rechtsklicks kommen an (\(model.rightClicks.inLive)). Klick zweimal schnell hintereinander.",
                         "Right-clicks arrive (\(model.rightClicks.inLive)). Click twice in quick succession.")
        }
        if model.rightClicks.all > 0 { return Loc.t("Rechtsklicks kommen an, aber noch keiner aus Live.", "Right-clicks arrive, but none from Live yet.") }
        return Loc.t("Bis jetzt ist kein Rechtsklick angekommen. Bleibt das so, obwohl du in Live geklickt hast: Entferne HYNE ASM mit − aus der Liste \(Permissions.pane.paneName), füg es wie oben neu hinzu und öffne die App neu.",
                     "No right-click has arrived so far. If that stays so after clicking in Live: remove HYNE ASM with − from the \(Permissions.pane.paneName) list, add it again as above, and reopen the app.")
    }

    /// For bug reports. No names, paths or menu contents.
    private var report: String {
        let v = Permissions.systemVersion
        return """
        HYNE ASM \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")
        macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)
        Live \(model.liveVersion ?? ScriptInstaller.runningLiveVersion ?? "not running")
        Permission (\(Permissions.pane)): \(model.hasPermission ? "yes" : "no"), listening: \(model.isListening ? "yes" : "no")
        Right-clicks: \(model.rightClicks.all), in Live: \(model.rightClicks.inLive), panel opened: \(model.panelOpened ? "yes" : "no")
        Opens with: \(model.config.openMenuSettings.click.rawValue), keys: \(model.config.openMenuSettings.keys.count), double-click speed: \(NSEvent.doubleClickInterval) s, double presses ignored: \(model.duplicateClicks)
        Live script: \(model.scriptState), default User Library: \(model.scriptLibrary == PresetImport.userLibraryURL ? "yes" : "no")
        Connected: \(model.isConnected ? "yes" : "no"), script version: \(model.scriptVersion ?? "-")
        """
    }

    // MARK: Help

    @ViewBuilder private var help: some View {
        problem(Loc.t("ASMbridge fehlt in der Liste", "ASMbridge isn't in the list"),
                Loc.t("Beende Live ganz (⌘Q) und öffne es wieder. Fehlt es weiter, vergleiche den Ordner oben mit Live → Einstellungen → Library → „Ort der User Library“: Er muss darin liegen.",
                      "Quit Live completely (⌘Q) and open it again. Still missing? Compare the folder above with Live → Settings → Library → “Location of User Library”: it has to be inside it."))
        divider
        problem(Loc.t("Ausgewählt, aber nicht verbunden", "Chosen, but not connected"),
                Loc.t("Installiere das Script neu, starte Live neu und wähle ASMbridge nur in einer einzigen Zeile.",
                      "Reinstall the script, restart Live, and choose ASMbridge in one row only."))
        divider
        problem(Loc.t("Verbunden, aber der doppelte Rechtsklick macht nichts", "Connected, but the double right-click does nothing"),
                Loc.t("Sieh oben unter „Menü öffnen“ nach, ob die Klicks ankommen. Am Trackpad kann „Intelligentes Zoomen“ den Doppeltipp abfangen: Schalte es unter Systemeinstellungen → Trackpad → Scrollen & Zoomen aus.",
                      "See above under “Opening the menu” whether the clicks arrive. On a trackpad, “Smart zoom” can take the double tap: switch it off in System Settings → Trackpad → Scroll & Zoom."))
        divider
        HStack(spacing: DS.Space.s) {
            Button(Loc.t("Anleitung öffnen", "Open the guide")) { NSWorkspace.shared.open(Self.helpURL) }
            Button(Loc.t("Problem melden", "Report a problem")) { NSWorkspace.shared.open(Self.feedbackURL) }
            Button(copied ? Loc.t("Kopiert", "Copied") : Loc.t("Infos für Fehlerbericht kopieren", "Copy info for a report")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(report, forType: .string)
                copied = true
            }
        }
    }

    private func problem(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
            Text(text).font(DS.Font.secondary).foregroundColor(DS.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Parts

    private func step(_ n: Int, done: Bool, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            Group {
                if done { Image(systemName: "checkmark.circle.fill").foregroundColor(DS.success) } else {
                    Text("\(n)").font(DS.Font.keycap).foregroundColor(DS.textSecondary)
                        .frame(width: 18, height: 18).background(RoundedRectangle(cornerRadius: 5).fill(DS.raised))
                }
            }
            .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                Text(text).font(DS.Font.secondary).foregroundColor(DS.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func card<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Label { Text(title).font(DS.Font.sectionTitle).foregroundColor(DS.textPrimary) } icon: { Image(systemName: symbol).foregroundColor(.accent) }
            VStack(alignment: .leading, spacing: DS.Space.m) { content() }
                .padding(DS.Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .plate(lit: false, radius: DS.Radius.l, filled: true)
        }
    }

    private var divider: some View { Rectangle().fill(DS.hairline).frame(height: 1) }
}
