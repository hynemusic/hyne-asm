import AppKit
import SwiftUI
import UniformTypeIdentifiers
import HMLauncherCore

/// Settings page "Open & Shortcuts": what opens the menu, the search and the projects, keys for plugins and in the panel.
struct ShortcutsPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var catalog: PluginCatalog
    @Binding var request: PluginItem?
    @State private var picking = false
    @State private var showKnown = false

    var body: some View {
        PageContainer(title: SettingsPage.open.title,
                      subtitle: Loc.t("Womit Menü und Suche in Live aufgehen. Klick auf ein Kürzel und drück die neue Kombination. Alles wirkt nur, wenn Live vorne ist.",
                                      "What opens the menu and the search in Live. Click a shortcut and press the new combination. Everything only works while Live is in front."),
                      maxWidth: 780) {
            Button { showKnown = true } label: { Label(Loc.t("Ableton- & macOS-Kürzel", "Ableton & macOS Shortcuts"), systemImage: "keyboard") }
                .help(Loc.t("Standardkürzel von Live und macOS anzeigen", "Show Live's and macOS's default shortcuts"))
                .setting(.knownShortcuts)
        } content: {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                openMenuSection
                ShortcutSection(title: Loc.t("Suche", "Search"), symbol: "magnifyingglass",
                                note: Loc.t("Öffnet das Suchfenster in der Bildschirmmitte. macOS nutzt ⌃Leertaste evtl. für den Sprachwechsel.",
                                            "Opens the search window in the middle of the screen. macOS may use ⌃Space for switching input languages."),
                                reset: {
                                    model.config.shortcuts.quickSearch = ShortcutSettings.default.quickSearch
                                    model.config.projectSettings.keys = []
                                }) {
                    KeysRow(label: Loc.t("Schnellsuche öffnen", "Open quick search"), config: model.config,
                                combos: $model.config.shortcuts.quickSearch, setting: .quickSearchKey)
                    ShortcutDivider()
                    KeysRow(label: Loc.t("Projekte durchsuchen", "Search projects"), config: model.config,
                                combos: $model.config.projectSettings.keys, setting: .projectsKey,
                                note: Loc.t("Öffnet die Schnellsuche direkt bei deinen Live-Sets. Die Ordner stellst du unter „\(SettingsPage.search.title)“ ein.",
                                            "Opens the quick search right in your Live sets. You choose the folders under “\(SettingsPage.search.title)”."))
                }
                ShortcutSection(title: Loc.t("Profile", "Profiles"), symbol: "person.2.crop.square.stack",
                                note: Loc.t("Wechselt zum nächsten Profil (eigenes Menü). Standardmäßig aus.", "Switches to the next profile (its own menu). Off by default."),
                                reset: { model.config.shortcuts.nextProfile = [] }) {
                    KeysRow(label: Loc.t("Nächstes Profil", "Next profile"), config: model.config,
                                combos: $model.config.shortcuts.nextProfile, setting: .nextProfileKey)
                }
                pluginShortcutsSection
                ShortcutSection(title: Loc.t("Im Panel", "In the Panel"), symbol: "rectangle.grid.1x2",
                                note: Loc.t("Immer aktiv: 1–9 fügen das Pad ein, Tippen sucht, ⌫ löscht in der Suche.", "Always on: 1–9 insert that pad, typing searches, ⌫ deletes in the search."),
                                setting: .panelKeys, reset: { model.config.panelKeys = .default }) {
                    ForEach(Array(PanelKeyAction.allCases.enumerated()), id: \.element) { i, action in
                        if i > 0 { ShortcutDivider() }
                        KeysRow(label: action.label, config: model.config,
                                    combos: Binding(get: { model.config.panelKeys[action] }, set: { model.config.panelKeys[action] = $0 }),
                                    maxCount: 4, requireModifier: false)
                    }
                }
            }
            .padding(.bottom, DS.Space.l)
        }
    }

    // MARK: Opening the menu

    private var openMenuSection: some View {
        ShortcutSection(title: Loc.t("Menü öffnen", "Open the Menu"), symbol: "cursorarrow.click.2",
                note: Loc.t("Womit dein Menü in Live aufgeht. Klick und Taste gehen auch zusammen.",
                            "What opens your menu in Live. You can use a click and a key together."),
                reset: { model.config.openMenu = nil }) {
            HStack(spacing: DS.Space.s) {
                Text(Loc.t("Mausklick", "Mouse click")).font(DS.Font.body).foregroundColor(DS.textPrimary)
                Spacer(minLength: DS.Space.l)
                Picker("", selection: $model.config.openMenuSettings.click) {
                    ForEach(MenuClick.allCases.filter { $0 != .off }, id: \.self) { Text($0.label).tag($0) }
                    Divider()
                    Text(MenuClick.off.label).tag(MenuClick.off)
                }
                .labelsHidden().fixedSize()
            }
            .padding(.horizontal, DS.Space.l)
            .frame(height: 48)
            .setting(.openClick)
            ShortcutDivider()
            KeysRow(label: Loc.t("Taste (öffnet an der Maus)", "Key (opens at the pointer)"), config: model.config,
                        combos: $model.config.openMenuSettings.keys, allowFunctionKeys: true, setting: .openKey, note: openMenuHint,
                        noteIsWarning: model.config.openMenuSettings.summary(describe: KeyNames.describe) == nil)
        }
    }

    private var openMenuHint: String? {
        let s = model.config.openMenuSettings
        switch s.click {
        case .off where s.keys.isEmpty:
            return Loc.t("Beides ist aus: Dein Menü geht so nicht auf. Die Schnellsuche läuft weiter.", "Both are off, so your menu can't open. The quick search keeps working.")
        case .altRight, .middle, .button4, .button5:
            return Loc.t("Live bekommt diesen Klick dann nicht mehr. Rechtsklicks öffnen ganz normal Lives eigenes Menü.",
                         "Live no longer gets this click. Plain right-clicks open Live's own menu as usual.")
        default: return nil
        }
    }

    // MARK: Plugin shortcuts

    private var pluginShortcutsSection: some View {
        ShortcutSection(title: Loc.t("Plugin-Kürzel", "Plugin Shortcuts"), symbol: "bolt",
                note: Loc.t("Fügt ein Plugin, Rack oder Preset sofort in die ausgewählte Spur ein, ganz ohne Panel. Kürzel brauchen ⌘, ⌃ oder ⌥.",
                            "Inserts a plugin, rack or preset straight into the selected track, no panel needed. Shortcuts need ⌘, ⌃ or ⌥."),
                resetTitle: Loc.t("Kürzel hinzufügen …", "Add Shortcut …"), setting: .pluginShortcuts, reset: { picking = true }) {
            if let pending = request {
                itemRow(pending, combo: nil, id: nil, pending: true)
                if !model.config.itemShortcuts.isEmpty { ShortcutDivider() }
            }
            ForEach(Array(model.config.itemShortcuts.enumerated()), id: \.element.id) { i, shortcut in
                if i > 0 { ShortcutDivider() }
                itemRow(shortcut.item, combo: shortcut.combo, id: shortcut.id, pending: false)
            }
            if request == nil && model.config.itemShortcuts.isEmpty {
                Text(Loc.t("Noch keine. Klick oben auf „Kürzel hinzufügen …“ oder in der Bibliothek per Rechtsklick „Tastenkürzel zuweisen …“.",
                           "None yet. Click “Add Shortcut …” above, or right-click a plugin in the Library and choose “Assign Shortcut …”."))
                    .font(DS.Font.caption).foregroundColor(DS.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(DS.Space.l)
            }
        }
        .sheet(isPresented: $showKnown) { knownSheet }
        .popover(isPresented: $picking, arrowEdge: .top) {
            ItemPicker(items: catalog.items, title: Loc.t("Kürzel für …", "Shortcut for …")) { item in
                request = item
                picking = false
            }
        }
    }

    private func itemRow(_ item: PluginItem, combo: KeyCombo?, id: UUID?, pending: Bool) -> some View {
        let owner = combo.map { KeyboardLayout.conflicts($0, config: model.config, ignoring: id) }.flatMap { $0.isEmpty ? nil : $0.joined(separator: " · ") }
        let resolved = catalog.items.first { $0.uri == item.uri } ?? catalog.items.first { $0.name == item.name && $0.source == item.source }
            ?? catalog.index.resolve(Entry(item: PluginItem(uri: item.uri, name: item.name, source: item.source, path: [])))
        return HStack(spacing: DS.Space.s) {
            Image(systemName: IconCatalog.symbolName(for: IconGuesser.guess(resolved ?? item)))
                .font(.system(size: 12)).foregroundColor(DS.textSecondary)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(DS.raised))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).font(DS.Font.body).foregroundColor(DS.textPrimary).lineLimit(1)
                if let owner {
                    HStack(spacing: 2) {
                        Text(Loc.t("Auch belegt", "Also used")).font(DS.Font.caption).foregroundColor(DS.warning)
                        ConflictBadge(title: Loc.t("\(combo.map(KeyNames.describe) ?? "") ist auch belegt", "\(combo.map(KeyNames.describe) ?? "") is also used"),
                                      lines: owner.components(separatedBy: " · "))
                    }
                } else if pending {
                    Text(Loc.t("Klick auf + und drück die Tasten", "Click + and press the keys")).font(DS.Font.caption).foregroundColor(.accent)
                } else if resolved == nil, !catalog.items.isEmpty {
                    Text(Loc.t("Nicht mehr in Live gefunden", "No longer found in Live")).font(DS.Font.caption).foregroundColor(DS.warning)
                } else {
                    Text(UsageKind(item.source).title).font(DS.Font.caption).foregroundColor(DS.textTertiary)
                }
            }
            Spacer(minLength: DS.Space.l)
            KeyRecorder(combo: combo, requireModifier: true,
                        onChange: { newCombo in
                            guard KeyboardLayout.confirm(newCombo, config: model.config, ignoring: id) else { return }
                            model.config.setItemShortcut(newCombo, for: item)
                            if pending { request = nil }
                        },
                        onRemove: combo == nil ? nil : { model.config.setItemShortcut(nil, for: item) })
            if pending {
                IconButton(symbol: "xmark", help: Loc.t("Abbrechen", "Cancel")) { request = nil }
            }
        }
        .padding(.horizontal, DS.Space.l)
        .frame(height: 48)
        .background(pending ? Color.accent.opacity(0.07) : .clear)
    }

    private var knownSheet: some View {
        KnownShortcutsSheet(config: model.config) { showKnown = false }
    }
}

/// Click, then press the new combo. Clicking again cancels. `combo == nil` shows a "+" to add one.
struct KeyRecorder: View {
    let combo: KeyCombo?
    let requireModifier: Bool
    /// F1–F19 also without a modifier.
    var allowFunctionKeys = false
    let onChange: (KeyCombo) -> Void
    let onRemove: (() -> Void)?
    @State private var recording = false
    @State private var hint: String?
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 2) {
            Button { recording ? stop() : start() } label: {
                Text(recording ? (hint ?? Loc.t("Taste drücken …", "Press keys …")) : combo.map(KeyNames.describe) ?? "+")
                    .font(DS.Font.keyCombo)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .frame(minWidth: combo == nil && !recording ? 26 : 64)
                    .background(recording ? Color.rowHighlight : Color.panelSidebar)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(recording ? Color.accent : Color.clear))
                    .cornerRadius(4)
            }
            .buttonStyle(.plain)
            .help(combo == nil ? Loc.t("Kürzel hinzufügen", "Add shortcut") : Loc.t("Klicken und neue Taste drücken", "Click, then press the new keys"))
            if let onRemove, combo != nil, !recording {
                Button(action: onRemove) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                    .buttonStyle(.borderless).foregroundColor(.dimText).help(Loc.t("Entfernen", "Remove"))
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        hint = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = EventTapController.modifiers(event.cgEvent?.flags ?? [])
            if requireModifier, mods.isDisjoint(with: [.cmd, .ctrl, .alt]), !(allowFunctionKeys && KeyNames.functionKeys.contains(event.keyCode)) {
                hint = Loc.t("⌘, ⌃ oder ⌥ dazu", "add ⌘, ⌃ or ⌥")
                return nil
            }
            onChange(KeyCombo(keyCode: event.keyCode, modifiers: mods))
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

enum KeyNames {
    private static let names: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q", 13: "W",
        14: "E", 15: "R", 16: "Y", 17: "T", 31: "O", 32: "U", 34: "I", 35: "P", 37: "L", 38: "J", 40: "K", 45: "N",
        46: "M", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0",
        27: "ß", 24: "´", 33: "Ü", 30: "+", 39: "Ä", 41: "Ö", 42: "#", 43: ",", 47: ".", 44: "-", 50: "<",
        53: "Esc", 36: "↩", 76: "⌅", 48: "⇥", 49: "Space", 51: "⌫", 117: "⌦",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19",
    ]
    static let functionKeys: Set<UInt16> = Set(names.filter { $0.value.first == "F" && $0.value.count > 1 }.keys)

    static func describe(_ combo: KeyCombo) -> String {
        var s = ""
        if combo.modifiers.contains(.ctrl) { s += "⌃" }
        if combo.modifiers.contains(.alt) { s += "⌥" }
        if combo.modifiers.contains(.shift) { s += "⇧" }
        if combo.modifiers.contains(.cmd) { s += "⌘" }
        return s + (names[combo.keyCode] ?? Loc.t("Taste \(combo.keyCode)", "Key \(combo.keyCode)"))
    }
}
