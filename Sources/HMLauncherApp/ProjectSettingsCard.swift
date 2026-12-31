import AppKit
import SwiftUI
import HMLauncherCore

/// "Search & Projects": the folders with Live sets, what to type to search them, and whether backups show.
struct ProjectSettingsCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: ProjectStore
    @State private var message: String?

    private var folders: [String] { model.config.projectSettings.folders }

    var body: some View {
        SettingsCard(Loc.t("Projekte", "Projects"), symbol: "music.note.list") {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                SettingsRow(Loc.t("Projektordner", "Project Folders"),
                            Loc.t("Die Schnellsuche findet alle Live-Sets in diesen Ordnern und ihren Unterordnern.",
                                  "The quick search finds every Live set in these folders and their subfolders.")) {
                    Button { addFolders() } label: { Label(Loc.t("Ordner hinzufügen …", "Add Folder …"), systemImage: "plus") }
                }
                ForEach(folders, id: \.self) { folder in
                    SettingsDivider()
                    row(folder)
                }
                if let message { SettingsWarning(message) }
                if !folders.isEmpty { SettingsCaption(status) }
            }
            .setting(.projectFolders)
            SettingsDivider()
            VStack(alignment: .leading, spacing: DS.Space.s) {
                SettingsRow(Loc.t("Eingabe für die Projektsuche", "Type to search projects"),
                            Loc.t("Tipp das in die leere Schnellsuche, um zu deinen Projekten zu wechseln. ␣ steht für die Leertaste. Leer heißt aus.",
                                  "Type this in the empty quick search to switch to your projects. ␣ stands for a space. Empty means off.")) {
                    HStack(spacing: DS.Space.s) {
                        if model.config.projectSettings.trigger != ProjectSettings().trigger {
                            Button(Loc.t("Standard", "Default")) { model.config.projectSettings.trigger = ProjectSettings().trigger }.controlSize(.small)
                        }
                        TextField(Loc.t("aus", "off"), text: trigger)
                            .textFieldStyle(.roundedBorder).font(DS.Font.code).multilineTextAlignment(.center).frame(width: 90)
                    }
                }
                if model.config.projectSettings.triggerHidesPlugins {
                    SettingsWarning(Loc.t("Plugins, die mit „\(model.config.projectSettings.trigger)“ anfangen, findest du so nicht mehr. Nimm ein Zeichen wie „/“ oder ein Leerzeichen dazu.",
                                          "You can't find plugins that start with “\(model.config.projectSettings.trigger)” this way. Add a character such as “/” or a space."))
                }
            }
            .setting(.projectTrigger)
            SettingsDivider()
            SettingsSwitch(Loc.t("Backup-Sets zeigen", "Show backup sets"),
                           Loc.t("Auch die Sicherungen aus Lives „Backup“-Ordnern.", "Also the copies in Live's “Backup” folders."),
                           isOn: $model.config.projectSettings.showBackups, setting: .projectBackups)
        }
        .onAppear { store.refresh() }
    }

    private func row(_ folder: String) -> some View {
        let missing = store.unreachable.contains(folder)
        return HStack(spacing: DS.Space.s) {
            Image(systemName: missing ? "externaldrive.badge.xmark" : "folder").font(.system(size: 12))
                .foregroundColor(missing ? DS.warning : DS.textSecondary)
                .frame(width: 26, height: 26).background(RoundedRectangle(cornerRadius: 6).fill(DS.raised))
            VStack(alignment: .leading, spacing: 1) {
                Text((folder as NSString).lastPathComponent).font(DS.Font.body).foregroundColor(DS.textPrimary).lineLimit(1)
                Text(missing ? Loc.t("Nicht erreichbar: ", "Not reachable: ") + shown(folder) : shown(folder))
                    .font(DS.Font.caption).foregroundColor(missing ? DS.warning : DS.textTertiary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: DS.Space.m)
            IconButton(symbol: "magnifyingglass", help: Loc.t("Im Finder zeigen", "Show in Finder")) {
                NSWorkspace.shared.open(URL(fileURLWithPath: folder))
            }
            .disabled(missing)
            IconButton(symbol: "xmark", help: Loc.t("Aus der Liste nehmen (der Ordner bleibt)", "Take off the list (the folder stays)")) {
                model.config.projectSettings.folders.removeAll { $0 == folder }
                message = nil
            }
        }
        .frame(height: 38)
    }

    private var status: String {
        if store.isReading, store.index.sets.isEmpty { return Loc.t("Ordner werden gelesen …", "Reading the folders …") }
        let shown = store.index.sets.filter { model.config.projectSettings.showBackups || !$0.isBackup }.count
        return Loc.t("\(Loc.number(shown)) Live-Sets gefunden", "\(Loc.number(shown)) Live sets found")
    }

    /// Spaces are shown, and typed, as ␣.
    private var trigger: Binding<String> {
        Binding(get: { model.config.projectSettings.triggerLabel },
                set: { model.config.projectSettings.trigger = String($0.replacingOccurrences(of: "␣", with: " ").prefix(12)) })
    }

    private func shown(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }

    private func addFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = Loc.t("Hinzufügen", "Add")
        guard panel.runModal() == .OK else { return }
        message = nil
        for url in panel.urls { add(url.path) }
    }

    private func add(_ folder: String) {
        switch Projects.check(folder, in: folders) {
        case .new:
            model.config.projectSettings.folders.append(folder)
        case .alreadyIn(let entry):
            message = Loc.t("„\(shown(folder))“ ist schon dabei, durch „\(shown(entry))“.", "“\(shown(folder))” is already included, through “\(shown(entry))”.")
        case .contains(let entries):
            let alert = NSAlert()
            alert.messageText = Loc.t("Durch „\((folder as NSString).lastPathComponent)“ ersetzen?", "Replace with “\((folder as NSString).lastPathComponent)”?")
            alert.informativeText = Loc.t("Dieser Ordner enthält schon:", "This folder already contains:") + "\n" + entries.map(shown).joined(separator: "\n")
            alert.addButton(withTitle: Loc.t("Ersetzen", "Replace"))
            alert.addButton(withTitle: Loc.t("Abbrechen", "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            model.config.projectSettings.folders = folders.filter { !entries.contains($0) } + [folder]
        }
    }
}
