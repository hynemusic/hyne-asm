import AppKit
import SwiftUI
import HMLauncherCore

/// Settings page "Connection": is Live connected, the steps to get there (folded away while everything works), help, and Stream Deck.
struct ConnectionPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var server: StreamDeckServer
    let itemCount: Int
    @ObservedObject private var focus = SettingsFocus.shared
    @State private var showSteps = false
    @State private var copiedLink: String?
    @State private var error: String?
    @State private var justInstalled = false
    @State private var copied = false
    private let poll = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    static let helpURL = URL(string: "https://github.com/hynemusic/hyne-asm#connect-live")!
    static let feedbackURL = URL(string: "https://www.reddit.com/r/ableton/comments/1y0o0ar/i_built_an_opensource_ableton_shortcut_manager/")!

    var body: some View {
        PageContainer(title: SettingsPage.connection.title,
                      subtitle: Loc.t("HYNE ASM spricht mit Live über das kleine Live-Script ASMbridge.",
                                      "HYNE ASM talks to Live through the small Live script ASMbridge."),
                      maxWidth: 780) { EmptyView() } content: {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                statusCard
                if showSteps {
                    SettingsCard(Loc.t("Live verbinden", "Connect Live"), symbol: "link", setting: .liveScript) { steps }
                    SettingsCard(Loc.t("Klicks in Live", "Clicks in Live"), symbol: "cursorarrow.click.2", setting: .clickPermission) { clicks }
                }
                UpdatesCard(model: model, updater: model.updater)
                SettingsCard(Loc.t("Klappt es nicht?", "Not working?"), symbol: "questionmark.circle", setting: .help) { help }
                streamDeckCard
            }
            .padding(.bottom, DS.Space.l)
        }
        .onAppear {
            model.refreshScript()
            if !works { showSteps = true }
        }
        .onChange(of: works) { if !$0 { showSteps = true } }
        .onChange(of: focus.id) { if $0 == .liveScript || $0 == .clickPermission { showSteps = true } }
        .onChange(of: model.isConnected) { connected in if !connected { justInstalled = false } }   // Live was closed
        .onReceive(poll) { _ in if NSApp.isActive { model.refreshScript() } }
    }

    // MARK: Status

    private var works: Bool { model.isConnected && model.hasPermission && !model.runsOldScript && (model.scriptState == .installed || runsFromElsewhere) }

    private var statusCard: some View {
        HStack(spacing: DS.Space.m) {
            Image(systemName: works ? "checkmark.circle.fill" : model.connectionNeedsYou ? "exclamationmark.triangle.fill" : "moon.zzz.fill")
                .font(.system(size: 20)).foregroundColor(works ? DS.success : model.connectionNeedsYou ? DS.warning : DS.textTertiary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(statusTitle).font(DS.Font.sectionTitle).foregroundColor(DS.textPrimary)
                SettingsCaption(statusDetail)
            }
            Spacer(minLength: DS.Space.m)
            if works {
                Button(showSteps ? Loc.t("Schritte ausblenden", "Hide the steps") : Loc.t("Schritte zeigen", "Show the steps")) { showSteps.toggle() }
            }
        }
        .dsCard()
    }

    private var statusTitle: String {
        if works { return Loc.t("Alles läuft", "Everything works") }
        if !model.hasPermission { return Loc.t("Klicks in Live sind noch nicht erlaubt", "Clicks in Live aren't allowed yet") }
        if model.scriptState == .outdated { return Loc.t("Das Live-Script ist veraltet", "The Live script is out of date") }
        if model.runsOldScript, model.scriptState == .installed { return Loc.t("Starte Live neu, dann ist das Update fertig", "Restart Live to finish the update") }
        if model.runsOldScript { return Loc.t("Das Live-Script ist veraltet", "The Live script is out of date") }
        if model.scriptState == .missing { return Loc.t("Das Live-Script fehlt noch", "The Live script isn't installed yet") }
        return model.liveRunning ? Loc.t("Nicht mit Live verbunden", "Not connected to Live") : Loc.t("Live ist nicht offen", "Live isn't open")
    }

    private var statusDetail: String {
        if works { return "Live \(model.liveVersion ?? "") · \(Loc.number(itemCount)) " + Loc.t("Einträge", "items") }
        if !model.hasPermission { return Loc.t("Erlaub sie unten unter „Klicks in Live“.", "Allow them below under “Clicks in Live”.") }
        if model.scriptState != .installed { return Loc.t("Folge den Schritten unten.", "Follow the steps below.") }
        if model.runsOldScript { return Loc.t("Live arbeitet noch mit dem alten Script.", "Live is still using the old script.") }
        return model.liveRunning ? Loc.t("Starte Live neu und wähl ASMbridge, siehe Schritte 2 und 3.", "Restart Live and choose ASMbridge, see steps 2 and 3.")
            : Loc.t("Sobald du Live öffnest, verbindet sich HYNE ASM von selbst.", "As soon as you open Live, HYNE ASM connects by itself.")
    }

    // MARK: Steps

    @ViewBuilder private var steps: some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            step(1, done: model.scriptState == .installed || (runsFromElsewhere && !model.runsOldScript), Loc.t("ASMbridge installieren", "Install ASMbridge"), scriptText)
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
        SettingsDivider()
        step(2, done: model.isConnected && !justInstalled && !model.runsOldScript, Loc.t("Live neu starten", "Restart Live"),
             Loc.t("Live liest neue Scripts nur beim Start ein.", "Live only picks up new scripts when it starts."))
        SettingsDivider()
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
        SettingsDivider()
        step(2, done: model.panelOpened, Loc.t("Ausprobieren in Live: ", "Try it in Live: ") + (openWays ?? Loc.t("nichts eingestellt", "nothing set")), clickText)
    }

    private var openWays: String? { model.config.openMenuSettings.summary(describe: KeyNames.describe) }

    private var clickText: String {
        if openWays == nil {
            return Loc.t("Klick und Taste sind aus. Stell eins davon unter „\(SettingsPage.open.title)“ ein.", "Click and keys are both off. Set one of them under “\(SettingsPage.open.title)”.")
        }
        if model.panelOpened { return Loc.t("Das Panel ist aufgegangen. Alles läuft.", "The panel opened. Everything works.") }
        guard model.config.openMenuSettings.click == .doubleRight else {
            return Loc.t("Einstellen kannst du das unter „\(SettingsPage.open.title)“.", "You can change this under “\(SettingsPage.open.title)”.")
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
        SettingsDivider()
        problem(Loc.t("Ausgewählt, aber nicht verbunden", "Chosen, but not connected"),
                Loc.t("Installiere das Script neu, starte Live neu und wähle ASMbridge nur in einer einzigen Zeile.",
                      "Reinstall the script, restart Live, and choose ASMbridge in one row only."))
        SettingsDivider()
        problem(Loc.t("Verbunden, aber der doppelte Rechtsklick macht nichts", "Connected, but the double right-click does nothing"),
                Loc.t("Sieh oben unter „Klicks in Live“ nach, ob die Klicks ankommen. Am Trackpad kann „Intelligentes Zoomen“ den Doppeltipp abfangen: Schalte es unter Systemeinstellungen → Trackpad → Scrollen & Zoomen aus.",
                      "See above under “Clicks in Live” whether the clicks arrive. On a trackpad, “Smart zoom” can take the double tap: switch it off in System Settings → Trackpad → Scroll & Zoom."))
        SettingsDivider()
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

    private func numbered(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
            Text("\(n)").font(DS.Font.keycap).foregroundColor(DS.textSecondary)
                .frame(width: 18, height: 18).background(RoundedRectangle(cornerRadius: 5).fill(DS.raised))
            Text(text).font(DS.Font.secondary).foregroundColor(DS.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Stream Deck

    private var streamDeckCard: some View {
        SettingsCard("Stream Deck", symbol: "square.grid.3x2") {
            VStack(alignment: .leading, spacing: 2) {
                SettingsSwitch(Loc.t("Stream-Deck-Verbindung", "Stream Deck connection"),
                               Loc.t("Jeder Link enthält einen geheimen Schlüssel, damit Webseiten im Browser die Verbindung nicht nutzen können.",
                                     "Every link carries a secret key, so web pages in your browser can't use the connection."),
                               isOn: $model.config.streamDeckEnabled)
                Text(serverText).font(DS.Font.caption).foregroundColor(serverColor)
            }
            .setting(.streamDeck)
            SettingsDivider()
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Text(Loc.t("So richtest du eine Taste ein", "Set up a key")).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                numbered(1, Loc.t("Zieh in der Stream-Deck-App die Aktion „Website“ (System) auf eine Taste.",
                              "In the Stream Deck app, drag the “Website” action (System) onto a key."))
                numbered(2, Loc.t("Füg einen Link ein: Rechtsklick auf einen Eintrag in der Bibliothek, dann „Stream-Deck-Link kopieren“. Oder nimm einen von unten.",
                              "Paste a link. Right-click an entry in the Library and choose “Copy Stream Deck Link”, or use one from below."))
                numbered(3, Loc.t("Häkchen bei „Im Hintergrund aufrufen“ setzen, damit sich kein Browser öffnet.",
                              "Tick “Access in background” so no browser opens."))
            }
            SettingsDivider()
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                SectionLabel(text: Loc.t("Fertige Links", "Ready-made links"))
                linkRow(Loc.t("Schnellsuche öffnen", "Open quick search"), .quickSearch)
                linkRow(Loc.t("Panel an der Maus öffnen", "Open the panel at the mouse"), .panel)
                linkRow(Loc.t("Nächstes Profil", "Next profile"), .nextProfile)
                linkRow(Loc.t("Alle Plugin-Fenster schließen", "Close all plugin windows"), .closePluginWindows)
                linkRow(Loc.t("Tempo 128", "Tempo 128"), .action(LiveAction(kind: .setTempo, value: 128)))
                SettingsCaption(Loc.t("Ohne Stream Deck gehen dieselben Befehle als hyneasm://-Link (z. B. aus Apple Kurzbefehle).",
                              "Without a Stream Deck the same commands work as hyneasm:// links (e.g. from Apple Shortcuts)."))
            }
            .setting(.streamDeckLinks)
        }
    }

    private var serverText: String {
        switch server.state {
        case .off: return Loc.t("Aus. Eingeschaltet erreicht sie nur dieser Mac (127.0.0.1).", "Off. When on, only this Mac can reach it (127.0.0.1).")
        case .listening: return Loc.t("Läuft auf 127.0.0.1:\(RemoteCommand.httpPort). Nur dieser Mac erreicht sie.", "Running on 127.0.0.1:\(RemoteCommand.httpPort). Only this Mac can reach it.")
        case .failed(let message): return Loc.t("Konnte nicht starten: ", "Couldn't start: ") + message
        }
    }

    private var serverColor: Color {
        switch server.state {
        case .listening: return DS.success
        case .failed: return DS.warning
        case .off: return DS.textTertiary
        }
    }

    private func linkRow(_ title: String, _ command: RemoteCommand) -> some View {
        let link = command.link(http: true, token: model.config.streamDeckToken).absoluteString
        return HStack(spacing: DS.Space.s) {
            Text(title).font(DS.Font.body).foregroundColor(DS.textPrimary).frame(width: 220, alignment: .leading)
            Text(link).font(DS.Font.code).foregroundColor(DS.textTertiary).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button(copiedLink == link ? Loc.t("Kopiert", "Copied") : Loc.t("Kopieren", "Copy")) {
                StreamDeckLink.copy(command, token: model.config.streamDeckToken)
                copiedLink = link
            }
            .controlSize(.small)
        }
        .frame(height: 30)
    }
}

/// Copies a command's Stream Deck link (HTTP form) to the clipboard.
enum StreamDeckLink {
    static func copy(_ command: RemoteCommand, token: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command.link(http: true, token: token).absoluteString, forType: .string)
    }
}
