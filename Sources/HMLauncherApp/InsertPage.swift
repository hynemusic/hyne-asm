import SwiftUI
import HMLauncherCore

/// Settings page "Insert & Windows": where inserted items land, on which tracks, what opens and closes plugin windows,
/// and the list of everything that is inserted folded or with its window closed.
struct InsertPage: View {
    @ObservedObject var model: AppModel
    /// Opens the chain in the Library's chain editor (entry, category).
    let onEditChain: (UUID, UUID) -> Void

    var body: some View {
        PageContainer(title: SettingsPage.insert.title,
                      subtitle: Loc.t("Wo Plugins in Live landen und was mit ihren Fenstern passiert.",
                                      "Where plugins land in Live and what happens to their windows."),
                      maxWidth: 780) { EmptyView() } content: {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                insertCard
                styledCard
                windowKeys
                xyCard
            }
            .padding(.bottom, DS.Space.l)
        }
    }

    // MARK: Inserting

    private var insertCard: some View {
        SettingsCard(Loc.t("Einfügen", "Inserting"), symbol: "plus.square.on.square") {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                SettingsRow(Loc.t("Wo landen Plugins, Racks und Ketten?", "Where do plugins, racks and chains land?"), nil) {
                    Picker("", selection: $model.config.insert.position) {
                        Text(Loc.t("Am Ende der Kette", "End of the chain")).tag(InsertPosition.end)
                        Text(Loc.t("Hinter dem ausgewählten Device", "After the selected device")).tag(InsertPosition.afterSelected)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                if scriptOutdated {
                    SettingsWarning(Loc.t("Dein Live-Script ist veraltet. Aktualisier es unter „\(SettingsPage.connection.title)“. Bis dahin landet alles am Ende und nur auf der ausgewählten Spur.",
                                          "Your Live script is out of date. Update it under “\(SettingsPage.connection.title)”. Until then everything goes to the end, on the selected track only."))
                } else if model.config.insert.position == .afterSelected, model.capabilities?.moveDevice == false {
                    SettingsWarning(Loc.t("Diese Live-Version kann Devices nicht verschieben, also landet alles am Ende.",
                                          "This Live version can't move devices, so everything goes to the end."))
                } else {
                    SettingsCaption(Loc.t("Ohne ausgewähltes Device landet es am Ende.", "With no device selected it goes to the end."))
                }
            }
            .setting(.insertPosition)
            SettingsDivider()
            SettingsSwitch(Loc.t("Auf alle ausgewählten Spuren einfügen", "Insert on all selected tracks"),
                           Loc.t("Sind in Live mehrere Spuren markiert, bekommt jede eine eigene Instanz.",
                                 "With several tracks selected in Live, each one gets its own instance."),
                           isOn: $model.config.insert.allSelectedTracks, setting: .allSelectedTracks)
            if !scriptOutdated, model.config.insert.allSelectedTracks, model.capabilities?.multiSelect == false {
                SettingsWarning(Loc.t("Diese Live-Version meldet keine Mehrfachauswahl, also nur die ausgewählte Spur.",
                                      "This Live version doesn't report multi-selection, so only the selected track is used."))
            }
        }
    }

    /// Connected to a Live script older than version 4 (no chains, positions or multi-track inserts).
    private var scriptOutdated: Bool {
        guard model.isConnected, let v = model.scriptVersion else { return false }
        return (Int(v) ?? 0) < 4
    }

    // MARK: Folded & Closed

    private var styledCard: some View {
        let index = model.searchIndex
        let items = model.config.styledItems(index: index)
        return SettingsCard(Loc.t("Eingeklappt & Geschlossen", "Folded & Closed"), symbol: InsertStyle.foldSymbol, setting: .foldedClosed) {
            SettingsCaption(Loc.t("Alles mit einem Häkchen bei „Eingeklappt einfügen“ oder „Plugin-Fenster geschlossen halten“. Die Häkchen setzt du per Rechtsklick in der Bibliothek oder in einer Kette.",
                                  "Everything with a tick at “Insert Folded” or “Keep Plugin Window Closed”. You set the ticks with a right-click in the Library, or in a chain."))
            if items.isEmpty {
                Text(Loc.t("Noch nichts. Ohne Häkchen fügt HYNE ASM alles ganz normal ein.", "Nothing yet. Without a tick, HYNE ASM inserts everything as usual."))
                    .font(DS.Font.secondary).foregroundColor(DS.textSecondary)
            }
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    SettingsDivider()
                    styledRow(item, index: index)
                }
            }
        }
    }

    private func styledRow(_ item: StyledItem, index: SearchIndex) -> some View {
        HStack(spacing: DS.Space.s) {
            Image(systemName: symbol(item.kind)).font(.system(size: 12)).foregroundColor(DS.textSecondary)
                .frame(width: 26, height: 26).background(RoundedRectangle(cornerRadius: 6).fill(DS.raised))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(DS.Font.body).foregroundColor(DS.textPrimary).lineLimit(1)
                Text(kindName(item.kind)).font(DS.Font.caption).foregroundColor(DS.textTertiary)
            }
            Spacer(minLength: DS.Space.m)
            if case .chain(let id, let category) = item.kind {
                InsertStyleMark(style: item.style).foregroundColor(.accent)
                Button(Loc.t("Bearbeiten …", "Edit …")) { onEditChain(id, category) }.controlSize(.small)
            } else {
                ChainStepTicks(style: Binding(get: { item.style }, set: { set($0, item.kind) }), own: InsertStyle(),
                               hasWindow: item.style.keepClosed || hasWindow(item.kind, index: index))
                IconButton(symbol: "xmark", help: Loc.t("Häkchen entfernen", "Remove the ticks")) { set(InsertStyle(), item.kind) }
            }
        }
        .frame(height: 44)
    }

    private func set(_ style: InsertStyle, _ kind: StyledItem.Kind) {
        switch kind {
        case .plugin(let key): model.config.setInsertStyle(style, usageKeys: [key])
        case .category(let id), .folder(let id): model.config.setInsertStyle(style, folderOrCategory: id)
        case .chain: break
        }
    }

    private func hasWindow(_ kind: StyledItem.Kind, index: SearchIndex) -> Bool {
        guard case .plugin(let key) = kind else { return true }
        return index.globalRow(forKey: key)?.source == .plugins
    }

    private func symbol(_ kind: StyledItem.Kind) -> String {
        switch kind {
        case .plugin: return "puzzlepiece.extension"
        case .category: return "square.grid.2x2"
        case .folder: return "folder"
        case .chain: return "link"
        }
    }

    private func kindName(_ kind: StyledItem.Kind) -> String {
        switch kind {
        case .plugin: return Loc.t("Überall, wo es eingefügt wird", "Wherever it is inserted")
        case .category: return Loc.t("Kategorie", "Category")
        case .folder: return Loc.t("Ordner", "Folder")
        case .chain: return Loc.t("Kette", "Chain")
        }
    }

    // MARK: Plugin windows

    private var windowKeys: some View {
        ShortcutSection(title: Loc.t("Plugin-Fenster", "Plugin Windows"), symbol: "macwindow.on.rectangle",
                        note: Loc.t("Kürzel brauchen ⌘, ⌃ oder ⌥.", "Shortcuts need ⌘, ⌃ or ⌥."),
                        reset: { model.config.resetPluginWindowKeys() }) {
            KeysRow(label: Loc.t("Alle Plugin-Fenster der Spur öffnen", "Open all plugin windows of the track"), config: model.config,
                        combos: $model.config.pluginWindowSettings.openAll, setting: .openWindowsKey,
                        note: Loc.t("Öffnet alle Plugins der ausgewählten Spur, auch die in Racks. Sind schon alle offen, schließt dasselbe Kürzel sie wieder.",
                                    "Opens every plugin on the selected track, racks included. If they're all open already, the same shortcut closes them."))
            ShortcutDivider()
            KeysRow(label: Loc.t("Fokussiertes Plugin-Fenster schließen", "Close focused plugin window"), config: model.config,
                        combos: Binding(get: { model.config.shortcuts.closeFocused.map { [$0] } ?? [] },
                                        set: { model.config.shortcuts.closeFocused = $0.last }),
                        maxCount: 1, setting: .closeFocusedKey)
            ShortcutDivider()
            KeysRow(label: Loc.t("Alle Plugin-Fenster schließen", "Close all plugin windows"), config: model.config,
                        combos: $model.config.shortcuts.closeAll, maxCount: 4, setting: .closeAllKey)
        }
    }

    private var xyCard: some View {
        SettingsCard(Loc.t("X-Y-Feld", "X-Y Field"), symbol: "dot.squareshape.split.2x2") {
            SettingsSwitch(Loc.t("Klick ins X-Y-Feld öffnet das Plugin", "Click the X-Y field to open the plugin"),
                           Loc.t("Ein Klick ins große Feld rechts in einem Plugin öffnet oder schließt sein Fenster, der X-Y-Punkt bleibt stehen. Sind mehrere Plugins ausgewählt, öffnen sich alle. Mit gedrückter ⌥-Taste bedienst du das Feld wie gewohnt.",
                                 "A click in the big field on the right of a plugin opens or closes its window, and the X-Y dot stays put. With several plugins selected, all of them open. Hold ⌥ to use the field as usual."),
                           isOn: $model.config.pluginWindowSettings.xyClick, setting: .xyClick)
        }
    }
}
