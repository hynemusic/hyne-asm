import SwiftUI
import UniformTypeIdentifiers
import HMLauncherCore

/// Drag payload for entries dragged out of the right-hand list (onto a category). Its own type, so rows that
/// accept plugin URIs (text) from the browser don't react while entries are reordered.
let entriesDragType = UTType(exportedAs: "local.hm.launcher.entries")
let categoryDragType = UTType(exportedAs: "local.hm.launcher.category")
/// Several folders/plugins dragged out of the browser at once.
let browserDragType = UTType(exportedAs: "local.hm.launcher.browser")

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var catalog: PluginCatalog
    @State private var search = ""
    @State private var selectedCategory: UUID?
    @State private var expanded: Set<String> = []
    @State private var actionsOpen = Dev.env("HM_BROWSER_SELECT")?.contains("a:") == true // developer aid opens it
    @State private var renamingCategory: UUID?
    /// Grouping ~3,300 items costs ~30 ms; recompute only when items or search change, not on every redraw.
    @State private var groups: [PluginGroup] = []
    /// The list `variants` and `preferred` (one item per plugin, its best format) were made from.
    @State private var grouped: [PluginItem] = []
    @State private var preferred: [PluginItem] = []
    @State private var variants: [String: PluginVariantGroup] = [:]
    /// Groups without the search filter: a selected folder always adds all of its plugins.
    @State private var allGroups: [String: PluginGroup] = [:]
    /// Browser selection: "g:<group title>" for folders, "i:<uri>" for plugins.
    @State private var browserSel: Set<String> = Set((Dev.env("HM_BROWSER_SELECT") ?? "") // developer aid
        .split(separator: ",").map(String.init))
    @State private var browserAnchor: String?
    /// Folders whose contents are also shown as a block below the pads (the chevron). Closed by default: with many
    /// pads that block sits below the visible area; the pop-over (hover or click a folder) is the main way in.
    @State private var openFolders: Set<UUID> = []
    /// The folder whose contents show in a pop-over beside its pad (hover or click, like the panel's side list).
    @State private var folderPopover: UUID?
    @State private var hoveredFolderPad: UUID?
    @State private var overFolderPopover = false
    @State private var folderPopoverTask: Task<Void, Never>?
    /// ⌘C / ⌘X on pads, put back with ⌘V (into the open folder pop-over, a selected folder, after the selected pad).
    @State private var entryClipboard: EntryClipboard?
    @State private var clipboardMonitor: Any?
    @State private var selection: Set<UUID> = []
    @State private var selectionAnchor: UUID?
    @State private var bulkIcons = false
    /// Category whose icon picker is open (context menu → Choose Icon).
    @State private var categoryIconFor: UUID?
    @State private var dropCategory: UUID?
    /// Open chain builder: nil id = new chain in the current category.
    @State private var chainEditor: ChainEditTarget?
    /// Set by "Assign Shortcut …": the Shortcuts page opens with this plugin waiting for its keys.
    @State private var shortcutRequest: PluginItem?
    /// Where a dragged category would land: in front of this category (nil id = end of the list).
    @State private var categoryMarker: CategoryMarker?
    /// Held without observing it: drag updates redraw only the rows (which observe it), not the whole window.
    @State private var dropState = DropState()

    private var categoryID: UUID {
        selectedCategory
            ?? Dev.env("HM_SETTINGS_CATEGORY").flatMap { name in model.config.categories.first { $0.name == name }?.id } // developer aid
            ?? model.config.favoritesID
    }
    private var category: HMLauncherCore.Category? { model.config.categories.first { $0.id == categoryID } }

    @State private var page = SettingsPage(rawValue: Dev.env("HM_SETTINGS_PAGE") ?? "") ?? .library
    /// LES Import opens from Profiles and takes its place.
    @State private var showsLESImport = Dev.env("HM_SETTINGS_PAGE") == "lesImport"
    @State private var deletingCategory: HMLauncherCore.Category?
    @ObservedObject private var focus = SettingsFocus.shared
    /// Lives here so the import preview survives switching pages.
    @StateObject private var importer = LESImportModel()

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(page: page, model: model, pluginCount: catalog.items.count, go: go)
                .frame(width: 232)
                .hairline(.trailing)
                .id(Palette.theme) // a new theme redraws everything (colours are read while drawing)
            Group {
                switch page {
                case .library: pluginsPage
                case .profiles:
                    if showsLESImport {
                        LESImportPage(model: model, catalog: catalog, importer: importer, onDone: { go(.page(.library)) }, onBack: { go(.page(.profiles)) })
                    } else {
                        VersionsPage(model: model, onOpenLESImport: { go(.lesImport) })
                    }
                case .appearance: AppearancePage(model: model)
                case .open: ShortcutsPage(model: model, catalog: catalog, request: $shortcutRequest)
                case .insert: InsertPage(model: model, onEditChain: editChain)
                case .search: SearchPage(model: model, catalog: catalog)
                case .stats: StatsPage(model: model, catalog: catalog)
                case .connection: ConnectionPage(model: model, server: model.streamDeck, itemCount: catalog.items.count)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(DS.canvas)
            .id(Palette.theme)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.canvas)
        .ignoresSafeArea()
        .themedColorScheme()
        .foregroundColor(DS.textPrimary)
        .environment(\.locale, Loc.locale) // "1,455" in English even on a German Mac
        .onReceive(model.$settingsRequest) { request in
            guard let request else { return }
            go(request)
            DispatchQueue.main.async { model.settingsRequest = nil }
        }
        .onReceive(model.$trackReading) { reading in
            guard let reading else { return }
            go(.page(.library))
            DispatchQueue.main.async {
                model.trackReading = nil
                chainEditor = ChainEditTarget(entryID: nil, isTrack: true, reading: reading)
            }
        }
        .sheet(item: $model.sharedMenu) { shared in
            SharedMenuSheet(model: model, catalog: catalog, menu: shared.menu) { model.sharedMenu = nil }
        }
        .onAppear { if let id = Dev.env("HM_SETTINGS_SETTING").flatMap(SettingID.init) { go(.setting(id)) } } // developer aid
    }

    private func go(_ target: SettingsTarget) {
        focus.hint = nil
        switch target {
        case .page(let page): self.page = page; showsLESImport = false
        case .lesImport: page = .profiles; showsLESImport = true
        case .setting(let id):
            let info = SettingsSearch.all.first { $0.id == id }
            if let page = info?.page { self.page = page; showsLESImport = false }
            if info?.rightClickHint != nil { focus.hint = info } else { focus.light(id) }
        }
    }

    private func editChain(_ id: UUID, in category: UUID) {
        selectedCategory = category
        go(.page(.library))
        chainEditor = ChainEditTarget(entryID: id)
    }

    private var pluginsPage: some View {
        VStack(spacing: 0) {
            if let info = focus.hint, let hint = info.rightClickHint {
                HStack(spacing: DS.Space.s) {
                    NoticeBox(title: info.title, text: hint, icon: "cursorarrow.click.2")
                    IconButton(symbol: "xmark", help: Loc.t("Schließen", "Close")) { focus.hint = nil }
                }
                .padding(.horizontal, DS.Space.m).padding(.top, DS.Space.xl).padding(.bottom, DS.Space.s)
                .background(DS.surface)
            }
            libraryColumns
        }
            .confirmationDialog(Loc.t("„\(deletingCategory?.name ?? "")“ löschen?", "Delete “\(deletingCategory?.name ?? "")”?"),
                                isPresented: Binding(get: { deletingCategory != nil }, set: { if !$0 { deletingCategory = nil } })) {
                Button(Loc.t("Löschen", "Delete"), role: .destructive) { if let c = deletingCategory { delete(c) }; deletingCategory = nil }
            } message: {
                let n = deletingCategory.map(entryCount) ?? 0
                Text(n == 1 ? Loc.t("Die Kategorie und ihr Eintrag verschwinden aus deinem Menü. Die Plugins selbst bleiben.", "The category and its entry disappear from your menu. The plugins themselves stay.")
                     : Loc.t("Die Kategorie und ihre \(n) Einträge verschwinden aus deinem Menü. Die Plugins selbst bleiben.", "The category and its \(n) entries disappear from your menu. The plugins themselves stay."))
            }
            .sheet(item: $chainEditor) { target in chainSheet(target) }
            .onAppear {
                guard clipboardMonitor == nil else { return }
                clipboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { handleClipboardKey($0) }
            }
            .onDisappear {
                if let clipboardMonitor { NSEvent.removeMonitor(clipboardMonitor) }
                clipboardMonitor = nil
            }
    }

    // MARK: Copy, cut, paste

    /// Developer aid: a ⌘<key> press posted to the app, as if typed.
    static func postCommandKey(_ key: String) {
        guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: \.isVisible),
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, characters: key,
                                           charactersIgnoringModifiers: key, isARepeat: false, keyCode: key == "x" ? 7 : 9) else { return }
        NSApp.postEvent(event, atStart: false)
    }

    /// ⌘C, ⌘X, ⌘V. The app has no Edit menu, so in a text field (search, renaming) the keys are sent to the text
    /// here; everywhere else they copy, cut and paste the selected pads.
    private func handleClipboardKey(_ event: NSEvent) -> NSEvent? {
        guard page == .library, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let key = event.charactersIgnoringModifiers?.lowercased(), ["c", "x", "v"].contains(key) else { return event }
        if let text = event.window?.firstResponder as? NSTextView {
            let action = key == "c" ? #selector(NSText.copy(_:)) : key == "x" ? #selector(NSText.cut(_:)) : #selector(NSText.paste(_:))
            NSApp.sendAction(action, to: text, from: nil)
            return nil
        }
        // Other windows (the panel, sheets): leave the keys alone.
        guard event.window?.isKind(of: NSPanel.self) != true || folderPopover != nil else { return event }
        switch key {
        case "c": copySelection(cut: false)
        case "x": copySelection(cut: true)
        default: pasteClipboard()
        }
        return nil
    }

    private func copySelection(cut: Bool) {
        guard let clip = model.config.clipboard(selection, in: categoryID, cut: cut) else { return }
        entryClipboard = clip
        let n = clip.entries.count
        model.showMessage(cut ? Loc.t("\(n) ausgeschnitten – mit ⌘V woanders einsetzen", "\(n) cut. Press ⌘V where they should go.")
                              : Loc.t("\(n) kopiert", "\(n) copied"))
    }

    /// Into the open folder pop-over; else into a selected folder; else right after the selected pad (in its folder,
    /// if it sits in one); else at the end of the category.
    private func pasteClipboard() {
        guard let clip = entryClipboard, let category else { return }
        var folder: UUID?
        var anchorID: UUID?
        if let open = folderPopover, category.entries.contains(where: { $0.id == open }) {
            folder = open
        } else if let target = selectionAnchor.flatMap({ id in selection.contains(id) ? id : nil }) ?? (selection.count == 1 ? selection.first : nil),
                  let row = flatRow(target, in: category) {
            if row.entry.isFolder { folder = row.entry.id } else {
                folder = row.folderID
                anchorID = anchor(for: row, .after, excluding: clip.isCut ? Set(clip.entries.map(\.id)) : [], in: category.id)
            }
        }
        let pasted = model.config.paste(clip, into: category.id, folder: folder, before: anchorID)
        if clip.isCut { entryClipboard?.isCut = false } // pasting again makes copies
        if !pasted.isEmpty { selection = Set(pasted); selectionAnchor = pasted.last }
    }

    private func flatRow(_ id: UUID, in category: HMLauncherCore.Category) -> FlatRow? {
        for e in category.entries {
            if e.id == id { return FlatRow(entry: e, folderID: nil) }
            if let child = e.children?.first(where: { $0.id == id }) { return FlatRow(entry: child, folderID: e.id) }
        }
        return nil
    }

    private func chainSheet(_ target: ChainEditTarget) -> some View {
        let existing = target.entryID.flatMap { id in category?.entries.flatMap { [$0] + ($0.children ?? []) }.first { $0.id == id } }
        return ChainBuilderSheet(items: catalog.items, name: existing?.title ?? "", steps: existing?.chain ?? [],
                                 styles: existing?.chainStyles ?? [],
                                 track: existing.map(\.track) ?? (target.isTrack ? TrackTemplate(kind: .midi) : nil), reading: target.reading,
                                 onRead: { await model.readSelectedTrack() },
                                 ownStyle: { model.config.insertStyle(uri: $0.uri, index: model.searchIndex) },
                                 onSave: { name, draft, track in
                                     if let id = target.entryID {
                                         model.config.updateChain(id, in: categoryID, name: name, steps: draft.steps, styles: draft.styles, track: track)
                                     } else {
                                         model.config.addChain(named: name, steps: draft.steps, styles: draft.styles, track: track, to: categoryID)
                                     }
                                     chainEditor = nil
                                 },
                                 onCancel: { chainEditor = nil })
    }

    private var libraryColumns: some View {
        VStack(spacing: 0) {
            // Native split view: drag the dividers to give a column more room.
            HSplitView {
                pluginBrowser.frame(minWidth: 260, idealWidth: 380, maxWidth: .infinity, maxHeight: .infinity).background(DS.surface)
                categoryList.frame(minWidth: 150, idealWidth: 190, maxWidth: 340, maxHeight: .infinity).background(DS.surface)
                // Darkest surface: the panel preview stands out like it does over Live.
                entryList.frame(minWidth: 340, idealWidth: 560, maxWidth: .infinity, maxHeight: .infinity).background(DS.canvas)
            }
        }
    }

    // MARK: Installed plugins

    private var pluginBrowser: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(spacing: DS.Space.s) {
                Text(Loc.t("Plugins & Presets", "Plugins & Presets")).font(DS.Font.columnTitle).foregroundColor(DS.textPrimary).lineLimit(1)
                if !catalog.items.isEmpty { CountChip(count: groups.reduce(0) { $0 + $1.items.count }) }
                LibraryLocationsButton(liveVersion: model.liveVersion) { model.refreshCatalog() }.setting(.libraryLocations)
                Spacer(minLength: DS.Space.s)
                IconButton(symbol: "arrow.clockwise", help: Loc.t("Liste aus Live neu laden", "Reload list from Live")) { model.refreshCatalog() }
            }
            .frame(height: 28)
            SearchField(placeholder: Loc.t("Plugins und Presets suchen", "Search plugins and presets"), text: $search)
            if model.isConnected, let v = model.scriptVersion, (Int(v) ?? 0) < 8 {
                HintText(text: Loc.t("Neues Live-Script verfügbar: listet Lives eigene Presets und meldet die Track-Art, damit das Panel die passende Kategorie öffnet. Aktualisier es unter „\(SettingsPage.connection.title)“ und starte Live neu.",
                                     "A newer Live script is available: it lists Live's own presets and reports the kind of track, so the panel opens the matching category. Update it under “\(SettingsPage.connection.title)”, then restart Live."),
                         icon: "exclamationmark.triangle")
                connectionButton
            }
            if catalog.items.isEmpty {
                Text(model.isConnected ? Loc.t("Lade Plugin-Liste …", "Loading plugin list …") : Loc.t("Nicht mit Live verbunden. Öffne Live und wähl ASMbridge als Control Surface.", "Not connected to Live. Open Live and choose ASMbridge as a control surface."))
                    .font(DS.Font.body).foregroundColor(DS.textTertiary)
                if !model.isConnected { connectionButton }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    let fresh = newItems
                    if !fresh.isEmpty {
                        HStack(spacing: 6) {
                            SectionLabel(text: Loc.t("Neu installiert", "Newly installed"))
                            NewBadge()
                        }
                        .padding(.top, 2).padding(.bottom, DS.Space.xs).padding(.leading, DS.Space.xs)
                        ForEach(fresh, id: \.uri) { item in pluginRow(item) }
                        Spacer().frame(height: DS.Space.m)
                    }
                    SectionLabel(text: Loc.t("Live", "Live"))
                        .padding(.top, 2).padding(.bottom, DS.Space.xs).padding(.leading, DS.Space.xs)
                    LiveActionsGroup(search: search, categoryName: category?.name ?? "", open: $actionsOpen,
                                     selected: browserSel,
                                     onClick: { id in if !browserClick(id) { browserSel = [id] } },
                                     onAdd: { model.config.addAction($0, to: categoryID) },
                                     dragPayload: { browserDragPayload(for: $0) },
                                     dragCount: { dragSelection(for: $0).pluginCount },
                                     onAddSelection: { addSelection(dragSelection(for: $0), to: categoryID) })
                    .padding(.bottom, DS.Space.m)
                    ForEach(Array(groups.enumerated()), id: \.element.id) { i, group in
                        if i == 0 || BrowserSection(group) != BrowserSection(groups[i - 1]) {
                            SectionLabel(text: BrowserSection(group).title)
                                .padding(.top, i == 0 ? 2 : DS.Space.l)
                                .padding(.bottom, DS.Space.xs)
                                .padding(.leading, DS.Space.xs)
                        }
                        folderHeader(group)
                        if !search.isEmpty || expanded.contains(group.title) {
                            ForEach(group.items, id: \.uri) { item in pluginRow(item) }
                        }
                    }
                }
            }
            .onAppear {
                regroup(catalog.items)
                // Developer aid: HM_TEST_CLIPBOARD=1 selects the first two plugins, presses ⌘X, selects the first
                // folder, presses ⌘V (real key events through the key handler), so a snapshot shows the result.
                if Dev.env("HM_TEST_CLIPBOARD") != nil, let category {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        NSApp.activate(ignoringOtherApps: true)
                        selection = Set(category.entries.filter { !$0.isFolder }.prefix(2).map(\.id))
                        Self.postCommandKey("x")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            if let folder = model.config.categories.first(where: { $0.id == category.id })?.entries.first(where: \.isFolder) {
                                selection = [folder.id]; selectionAnchor = folder.id
                                Self.postCommandKey("v")
                            }
                        }
                    }
                }
                // Developer aid: HM_SETTINGS_FOLDER=<name> opens that folder's pop-over (screenshots).
                if let name = Dev.env("HM_SETTINGS_FOLDER"),
                   let id = category?.entries.first(where: { $0.isFolder && $0.title == name })?.id {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.activate(ignoringOtherApps: true); openFolderPopover(id) }
                }
            }
            .onChange(of: search) { _ in regroup(catalog.items) }
            .onReceive(catalog.$items.dropFirst()) { regroup($0) }
            if browserSel.isEmpty {
                HintText(text: Loc.t("Doppelklick oder ziehen zum Hinzufügen. Mit ⇧ oder ⌘ mehrere wählen, Presets gehen auch aus dem Finder.",
                                     "Double-click or drag to add. Hold ⇧ or ⌘ to pick several. Presets also come from Finder."))
            } else {
                browserSelectionBar
            }
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.top, DS.Space.l)
        .padding(.bottom, DS.Space.l)
    }

    /// Newly installed items (best format), newest name first; filtered by the search like the groups.
    private var newItems: [PluginItem] {
        guard !model.newURIs.isEmpty else { return [] }
        return variants.values.map(\.preferred)
            .filter { model.newURIs.contains($0.uri) && (search.isEmpty || SearchMatcher.score($0.name, search) != nil) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// One row per plugin (its best format); the other formats are kept for the badges and "Add as …".
    private func regroup(_ items: [PluginItem]) {
        if preferred.isEmpty || grouped != items {   // while searching only the filter changes
            let collapsed = PluginVariants.collapse(items)
            variants = Dictionary(collapsed.map { ($0.preferred.uri, $0) }, uniquingKeysWith: { a, _ in a })
            preferred = collapsed.map(\.preferred)
            grouped = items
        }
        groups = PluginGrouping.groups(preferred, search: search)
        if search.isEmpty || allGroups.isEmpty {
            let all = search.isEmpty ? groups : PluginGrouping.groups(preferred, search: "")
            allGroups = Dictionary(all.map { ($0.title, $0) }, uniquingKeysWith: { a, _ in a })
        }
    }

    private func folderHeader(_ group: PluginGroup) -> some View {
        let open = !search.isEmpty || expanded.contains(group.title)
        let id = "g:" + group.title
        let selected = browserSel.contains(id)
        return Button {
            if !browserClick(id) {
                if expanded.contains(group.title) { expanded.remove(group.title) } else { expanded.insert(group.title) }
            }
        } label: {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .bold))
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .foregroundColor(DS.textTertiary)
                    .frame(width: 10)
                Image(systemName: BrowserSection(group).symbol)
                    .font(.system(size: 12))
                    .foregroundColor(open ? .accent : DS.textSecondary)
                    .frame(width: 16)
                Text(BrowserSection.displayTitle(group))
                    .font(DS.Font.body)
                    .foregroundColor(DS.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: DS.Space.s)
                Text("\(group.items.count)").font(DS.Font.caption.monospacedDigit()).foregroundColor(DS.textTertiary)
            }
            .padding(.horizontal, DS.Space.s)
            .frame(height: 28)
            .plate(lit: selected, radius: DS.Radius.s)
            .contentShape(Rectangle())
            .modifier(HoverHighlight())
        }
        .buttonStyle(.plain)
        .onDrag { browserDragPayload(for: id) } preview: { DragCountBadge(count: dragSelection(for: id).pluginCount) }
        .rowMenu {
            addLines(for: id) + (folderRule(group).map { rule in
                [.separator, .ruleColor(rule, current: model.config.colorRule(rule)) { model.config.setColorRule($0, for: rule) }]
            } ?? [])
        }
    }

    /// Manufacturer folders and Live's device groups can carry a color rule.
    private func folderRule(_ group: PluginGroup) -> ColorRule? {
        guard let first = group.items.first else { return nil }
        if first.source == .plugins {
            return group.title == PluginGrouping.otherVST2 ? nil : .vendor(group.title)
        }
        return ColorRule.forItem(first).first
    }

    private func pluginRow(_ item: PluginItem) -> some View {
        let id = "i:" + item.uri
        let selected = browserSel.contains(id)
        return HStack(spacing: DS.Space.s) {
            RoundedRectangle(cornerRadius: 1.5).fill(Color(label: model.config.colorID(for: item)) ?? .clear).frame(width: 3, height: 14)
            Text(item.name).font(DS.Font.body).foregroundColor(DS.textSecondary).lineLimit(1)
            if model.newURIs.contains(item.uri) { NewBadge() }
            InsertStyleMark(style: model.config.insertStyle(uri: item.uri, index: model.searchIndex)).foregroundColor(DS.textTertiary)
            Spacer(minLength: DS.Space.s)
            ForEach(variants[item.uri]?.formats ?? [PluginGrouping.formatLabel(item)], id: \.self) { format in
                let preferred = format == PluginGrouping.formatLabel(item)
                Text(format)
                    .font(DS.Font.badge)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(preferred ? DS.hover : .clear))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(DS.hairline))
                    .foregroundColor(preferred ? DS.textPrimary : DS.textTertiary)
            }
        }
        .padding(.leading, 26).padding(.trailing, DS.Space.s)
        .frame(height: 26)
        .plate(lit: selected, radius: DS.Radius.s)
        .contentShape(Rectangle())
        .modifier(HoverHighlight())
        .onTapGesture(count: 2) { add(item, to: categoryID) }
        .simultaneousGesture(TapGesture().onEnded {
            if !browserClick(id) { browserSel = [id] } // plain click selects just this one
        })
        .onDrag {
            browserSel.contains(id) && browserSel.count > 1 ? browserDragPayload(for: id) : NSItemProvider(object: item.uri as NSString)
        } preview: { DragCountBadge(count: browserSel.contains(id) ? dragSelection(for: id).pluginCount : 1) }
        .rowMenu { pluginMenu(item, id: id) }
        .help(item.path.joined(separator: " / "))
    }

    private func pluginMenu(_ item: PluginItem, id: String) -> [MenuLine] {
        var lines: [MenuLine] = []
        if browserSel.contains(id) && browserSel.count > 1 {
            lines = addLines(for: id)
        } else {
            lines = [.action(Loc.t("Zu „\(category?.name ?? "")“ hinzufügen", "Add to “\(category?.name ?? "")”"), "plus") { add(item, to: categoryID) }]
            if categoryID != model.config.favoritesID {
                lines.append(.action(Loc.t("Zu Favoriten hinzufügen", "Add to Favorites"), "star") { add(item, to: model.config.favoritesID) })
            }
            if let others = variants[item.uri]?.variants.dropFirst(), !others.isEmpty {
                lines.append(.submenu(Loc.t("Anderes Format", "Other Format"), "square.on.square", others.map { v in
                    .action(Loc.t("Als \(PluginVariants.label(v)) hinzufügen", "Add as \(PluginVariants.label(v))"), "plus") { add(v, to: categoryID) }
                }))
            }
        }
        lines += MenuLine.insertStyle(model, styleTargets(for: id, item))
        let shortcut = model.config.itemShortcut(for: item).map { KeyNames.describe($0.combo) }
        return lines + [
            .separator,
            .action(shortcut.map { Loc.t("Tastenkürzel ändern (\($0)) …", "Change Shortcut (\($0)) …") } ?? Loc.t("Tastenkürzel zuweisen …", "Assign Shortcut …"), "keyboard") { requestShortcut(item) },
            .action(Loc.t("Stream-Deck-Link kopieren", "Copy Stream Deck Link"), "link") { StreamDeckLink.copy(.insert(name: item.name), token: model.config.streamDeckToken) },
        ]
    }

    /// The clicked plugin, or all selected ones when it is one of them.
    private func styleTargets(for id: String, _ item: PluginItem) -> [StyleTarget] {
        let items = browserSel.contains(id) && browserSel.count > 1 ? selection(of: browserSel).items : [item]
        return items.map { .item($0, index: model.searchIndex) }
    }

    private func add(_ item: PluginItem, to id: UUID) { model.config.addEntry(item, to: id) }

    // MARK: Browser multi-selection (folders and plugins)

    /// Rows in the order they are drawn, for ⇧-click ranges.
    private var browserOrder: [String] {
        LiveActionsGroup.order(search: search, open: actionsOpen) + groups.flatMap { g -> [String] in
            let open = !search.isEmpty || expanded.contains(g.title)
            return ["g:" + g.title] + (open ? g.items.map { "i:" + $0.uri } : [])
        }
    }

    /// ⇧ selects the range from the last clicked row, ⌘ toggles one. Returns false for a plain click
    /// (which only remembers the row as the start of a later range).
    private func browserClick(_ id: String) -> Bool {
        let flags = NSEvent.modifierFlags
        if flags.contains(.shift), let anchor = browserAnchor {
            let order = browserOrder
            if let a = order.firstIndex(of: anchor), let b = order.firstIndex(of: id) {
                browserSel.formUnion(order[min(a, b)...max(a, b)])
                return true
            }
        }
        if flags.contains(.command) || flags.contains(.shift) {
            if browserSel.contains(id) { browserSel.remove(id) } else { browserSel.insert(id) }
            browserAnchor = id
            return true
        }
        browserAnchor = id
        browserSel = []
        return false
    }

    /// The current selection as folders + plugins (a folder always brings all of its plugins).
    private func selection(of ids: Set<String>) -> BrowserSelection {
        var result = BrowserSelection()
        // Every folder row asks for its own (menu, drag badge) on each redraw: only a real selection needs the order.
        var ordered = Array(ids)
        if ids.count > 1 {
            let drawn = browserOrder.filter(ids.contains)
            ordered = drawn + ids.subtracting(drawn).sorted()
        }
        for id in ordered {
            if id.hasPrefix("g:"), let g = allGroups[String(id.dropFirst(2))] {
                result.folders.append(.init(title: BrowserSection.displayTitle(g), items: g.items))
            } else if id.hasPrefix("i:"), let item = variants[String(id.dropFirst(2))]?.preferred {
                result.items.append(item)
            } else if id.hasPrefix("a:"), let kind = LiveActionKind(rawValue: String(id.dropFirst(2))) {
                result.actions.append(LiveAction(kind: kind))
            }
        }
        return result
    }

    /// Dragging a selected row carries the whole selection; an unselected folder carries just itself.
    private func dragSelection(for id: String) -> BrowserSelection {
        selection(of: browserSel.contains(id) ? browserSel : [id])
    }

    private func browserDragPayload(for id: String) -> NSItemProvider {
        BrowserDrag.selection = dragSelection(for: id)
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: browserDragType.identifier, visibility: .ownProcess) { done in
            done(Data("selection".utf8), nil)
            return nil
        }
        return provider
    }

    private func insertSelection(_ sel: BrowserSelection, to target: UUID, folder: UUID?, before anchor: UUID?) {
        model.config.insert(sel, to: target, folder: folder, before: anchor)
        selectedCategory = target
        browserSel = []
    }

    private func addSelection(_ sel: BrowserSelection, to target: UUID, folder: UUID? = nil, asFolders: Bool = true) {
        model.config.add(sel, to: target, folder: folder, asFolders: asFolders)
        selectedCategory = target
        browserSel = []
    }

    /// "Add to …" menu for a row: the selection if the row is part of it, else the row alone.
    private func addLines(for id: String) -> [MenuLine] {
        let sel = dragSelection(for: id)
        let n = sel.folders.count + sel.items.count + sel.actions.count
        let label = n > 1
            ? Loc.t("\(n) ausgewählte", "\(n) selected")
            : (sel.folders.first?.title ?? sel.items.first?.name ?? sel.actions.first?.title ?? "")
        var lines: [MenuLine] = [
            .action(Loc.t("„\(label)“ zu „\(category?.name ?? "")“ hinzufügen", "Add “\(label)” to “\(category?.name ?? "")”"), "plus") { addSelection(sel, to: categoryID) },
            .submenu(Loc.t("Zu Kategorie hinzufügen", "Add to Category"), "square.grid.2x2", model.config.categories.map { c in
                .action(c.name, c.isFavorites ? "star" : "folder") { addSelection(sel, to: c.id) }
            }),
        ]
        if !sel.folders.isEmpty {
            lines.append(.action(Loc.t("Ohne Ordner hinzufügen (einzeln)", "Add Without Folders (loose)"), "list.bullet") { addSelection(sel, to: categoryID, asFolders: false) })
        }
        return lines
    }

    private var browserSelectionBar: some View {
        let sel = selection(of: browserSel)
        let parts = [sel.folders.isEmpty ? nil : Loc.t("\(sel.folders.count) Ordner", "\(sel.folders.count) folder\(sel.folders.count == 1 ? "" : "s")"),
                     sel.items.isEmpty ? nil : Loc.t("\(sel.items.count) Plugins", "\(sel.items.count) plugin\(sel.items.count == 1 ? "" : "s")"),
                     sel.actions.isEmpty ? nil : Loc.t("\(sel.actions.count) Live-Aktion\(sel.actions.count == 1 ? "" : "en")",
                                                      "\(sel.actions.count) Live action\(sel.actions.count == 1 ? "" : "s")")]
        return HStack(spacing: DS.Space.s) {
            VStack(alignment: .leading, spacing: 1) {
                Text(parts.compactMap { $0 }.joined(separator: " · ")).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                Text(Loc.t("\(sel.pluginCount) Einträge insgesamt", "\(sel.pluginCount) entries in total")).font(DS.Font.caption).foregroundColor(DS.textTertiary)
            }
            Spacer(minLength: DS.Space.s)
            Button(Loc.t("Zu „\(category?.name ?? "")“", "Add to “\(category?.name ?? "")”")) { addSelection(sel, to: categoryID) }
                .buttonStyle(.borderedProminent).tint(.brandBlue).controlSize(.small)
            Menu {
                ForEach(model.config.categories.filter { $0.id != categoryID }) { c in
                    Button(Loc.t("Zu „\(c.name)“", "To “\(c.name)”")) { addSelection(sel, to: c.id) }
                }
                if !sel.folders.isEmpty {
                    Divider()
                    Button(Loc.t("Zu „\(category?.name ?? "")“ ohne Ordner", "To “\(category?.name ?? "")” without folders")) { addSelection(sel, to: categoryID, asFolders: false) }
                }
                Divider()
                Button(Loc.t("Auswahl aufheben", "Deselect")) { browserSel = [] }
            } label: { Image(systemName: "ellipsis") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .padding(.horizontal, DS.Space.m)
        .frame(height: 46)
        .plate(lit: true, radius: DS.Radius.m)
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).stroke(Color.brandBlue.opacity(0.5)))
    }

    private var connectionButton: some View {
        Button(Loc.t("Zu „\(SettingsPage.connection.title)“", "Go to “\(SettingsPage.connection.title)”")) { go(.page(.connection)) }.controlSize(.small)
    }

    // MARK: Categories

    private var categoryList: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            ColumnHeader(title: Loc.t("Kategorien", "Categories"), count: model.config.categories.count) {
                IconButton(symbol: "plus", help: Loc.t("Neue Kategorie", "New category")) {
                    let id = model.config.addCategory(named: Loc.t("Neue Kategorie", "New Category"))
                    selectedCategory = id
                    startRenaming(id)
                }
            }
            .help(Loc.t("Ziehen sortiert · Doppelklick benennt um", "Drag to reorder, double-click to rename"))
            .setting(.categories)
            List {
                ForEach(model.config.categories) { c in
                    categoryRow(c)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .padding(.horizontal, DS.Space.m)
        .padding(.top, DS.Space.l)
        .padding(.bottom, DS.Space.l)
    }

    @ViewBuilder
    private func categoryRow(_ c: HMLauncherCore.Category) -> some View {
        let selected = c.id == categoryID
        HStack(spacing: DS.Space.s) {
            Image.icon(c.iconID.map(IconCatalog.symbolName(for:)) ?? (c.isFavorites ? "star.fill" : "folder"), size: 14)
                .font(.system(size: 12))
                .foregroundColor(Color(label: c.colorID) ?? (c.isFavorites || selected ? .accent : DS.textTertiary)).frame(width: 16)
            if renamingCategory == c.id {
                InlineNameField(initial: c.name,
                                onCommit: { model.config.renameCategory(c.id, to: $0); renamingCategory = nil },
                                onCancel: { renamingCategory = nil })
            } else {
                Text(c.name).font(selected ? DS.Font.bodyStrong : DS.Font.body)
                    .foregroundColor(selected ? DS.textPrimary : DS.textSecondary).lineLimit(1)
            }
            Spacer()
            InsertStyleMark(style: c.insertStyle ?? InsertStyle()).foregroundColor(DS.textTertiary)
            let types = model.config.trackTypes(of: c.id)
            if !types.isEmpty {
                Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundColor(DS.textTertiary)
                    .help(Loc.t("Öffnet automatisch bei: ", "Opens automatically for: ") + types.map(\.label).joined(separator: ", "))
            }
            Text("\(c.entries.filter { !$0.isSeparator }.count)").font(DS.Font.caption.monospacedDigit()).foregroundColor(DS.textTertiary)
        }
        .padding(.horizontal, DS.Space.s)
        .frame(height: 30)
        // Categories off ("LES"): only Favorites is in the panel; the others stay editable but look inactive.
        .opacity(model.config.categoryPlacement == .hidden && !c.isFavorites ? 0.42 : 1)
        .help(model.config.categoryPlacement == .hidden && !c.isFavorites
              ? Loc.t("Nicht im Panel: Kategorien sind aus (LES), es zeigt nur Favoriten. Die Suche findet diese Plugins trotzdem.",
                      "Not in the panel: categories are off (LES), it shows Favorites only. The search still finds these plugins.") : "")
        .plate(lit: selected, radius: DS.Radius.s)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.s))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if !c.isFavorites { startRenaming(c.id) } }
        .simultaneousGesture(TapGesture().onEnded { selectedCategory = c.id })
        .overlay { if dropCategory == c.id && c.id != categoryID { RoundedRectangle(cornerRadius: 4).stroke(Color.accent, lineWidth: 2) } }
        .overlay(alignment: categoryMarker?.after == true ? .bottom : .top) {
            if categoryMarker?.id == c.id { Rectangle().fill(Color.accent).frame(height: 3).offset(y: categoryMarker?.after == true ? 3 : -3) }
        }
        .popover(isPresented: Binding(get: { categoryIconFor == c.id }, set: { if !$0 { categoryIconFor = nil } }), arrowEdge: .trailing) {
            IconPicker(selected: c.iconID ?? "") { model.config.setCategoryIcon(c.id, iconID: $0); categoryIconFor = nil }
        }
        .modifier(CategoryDragSource(enabled: !c.isFavorites, id: c.id, name: c.name))
        .onDrop(of: [categoryDragType, browserDragType, entriesDragType, .fileURL, .text], delegate: CategoryDropDelegate(
            category: c.id, isFavorites: c.isFavorites,
            marker: $categoryMarker, entryTarget: $dropCategory,
            moveCategory: { moveDraggedCategory(before: $0) },
            dropEntries: { dropOnCategory($0, c.id) },
            nextCategory: categoryAfter(c.id)))
        .rowMenu { categoryMenu(c) }
    }

    private func categoryMenu(_ c: HMLauncherCore.Category) -> [MenuLine] {
        var lines: [MenuLine] = [
            .colors(Loc.t("Farbe", "Color"), current: c.colorID, allowInherit: false) { model.config.setCategoryColor(c.id, colorID: $0 == ColorPalette.noneID ? nil : $0) },
            .separator,
            .action(Loc.t("Umbenennen", "Rename"), "pencil", enabled: !c.isFavorites) { startRenaming(c.id) },
            .action(Loc.t("Icon wählen …", "Choose Icon …"), "photo") { categoryIconFor = c.id },
        ]
        if c.iconID != nil { lines.append(.action(Loc.t("Icon entfernen", "Remove Icon"), "photo.badge.minus") { model.config.setCategoryIcon(c.id, iconID: nil) }) }
        lines.append(.action(Loc.t("Neuer Ordner", "New Folder"), "folder.badge.plus") { selectedCategory = c.id; newFolder(in: c.id) })
        lines += MenuLine.insertStyle(model, [.place(c.id)])
        var types: [MenuLine] = TrackType.allCases.map { type in
            .tick({ trackTypeLabel(type, for: c) }, nil, isOn: { model.config.category(for: type)?.id == c.id }, set: { model.config.setTrackType(type, category: c.id, on: $0) })
        }
        if model.config.categoryPlacement == .hidden {
            types += [.separator, .header(Loc.t("Wirkt nicht im LES-Modus (Kategorien aus)", "No effect in LES mode (categories off)"))]
        }
        return lines + [
            .separator,
            .submenu(Loc.t("Automatisch öffnen bei", "Open Automatically For"), "bolt", types),
            .action(Loc.t("Link zu dieser Kategorie kopieren", "Copy Link to This Category"), "link", enabled: entryCount(c) > 0) {
                model.showMessage(model.copyMenuLink(name: c.name, categories: [c]).text)
            },
            .separator,
            .action(entryCount(c) > 0 ? Loc.t("Löschen …", "Delete …") : Loc.t("Löschen", "Delete"), "trash", destructive: true, enabled: !c.isFavorites) {
                if entryCount(c) > 0 { deletingCategory = c } else { delete(c) }
            },
        ]
    }

    /// Plugins, chains and actions, the ones in folders included.
    private func entryCount(_ c: HMLauncherCore.Category) -> Int {
        c.entries.flatMap { $0.isFolder ? $0.children ?? [] : [$0] }.filter { !$0.isSeparator }.count
    }

    private func delete(_ c: HMLauncherCore.Category) {
        model.config.deleteCategory(c.id)
        if selectedCategory == c.id { selectedCategory = nil }
    }

    /// The track type, and which other category has it now (choosing it here takes it over).
    private func trackTypeLabel(_ type: TrackType, for c: HMLauncherCore.Category) -> String {
        guard let owner = model.config.category(for: type), owner.id != c.id else { return type.label }
        return Loc.t("\(type.label) (jetzt „\(owner.name)“)", "\(type.label) (now “\(owner.name)”)")
    }

    private func categoryAfter(_ id: UUID) -> UUID? {
        let cats = model.config.categories
        guard let i = cats.firstIndex(where: { $0.id == id }), i + 1 < cats.count else { return nil }
        return cats[i + 1].id
    }

    /// Moves the category being dragged in front of `anchor` (nil = to the end).
    private func moveDraggedCategory(before anchor: UUID?) {
        guard let id = CategoryDrag.id else { return }
        CategoryDrag.id = nil
        model.config.moveCategory(id, before: anchor)
    }

    private func requestShortcut(_ item: PluginItem) {
        shortcutRequest = item
        go(.setting(.pluginShortcuts))
    }

    private func startRenaming(_ id: UUID) {
        renamingCategory = id
    }

    // MARK: Entries (looks like the panel)

    private var entryList: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            ColumnHeader(title: category?.name ?? "", count: category?.entries.filter { !$0.isSeparator }.count) {
                ViewThatFits(in: .horizontal) {
                    Label(Loc.t("Panel-Vorschau", "Panel preview"), systemImage: "eye").fixedSize()
                    Image(systemName: "eye").accessibilityLabel(Loc.t("Panel-Vorschau", "Panel preview"))
                }
                    .font(DS.Font.caption).foregroundColor(DS.textTertiary)
                    .help(Loc.t("So erscheint die Kategorie im Panel in Live", "This is how the category looks in the panel in Live"))
                    .setting(.panelPreview)
                IconButton(symbol: "link.badge.plus", help: Loc.t("Neue Kette", "New chain")) {
                    chainEditor = ChainEditTarget(entryID: nil)
                }
                .setting(.chains)
                IconButton(symbol: "rectangle.stack.badge.plus", help: Loc.t("Neue Spur-Vorlage", "New track template")) {
                    chainEditor = ChainEditTarget(entryID: nil, isTrack: true)
                }
                .setting(.trackTemplates)
                IconButton(symbol: "folder.badge.plus", help: Loc.t("Neuer Ordner", "New folder")) { newFolder() }.setting(.folders)
                IconButton(symbol: "rectangle.split.1x2", help: Loc.t("Neue Trennlinie (unter der Auswahl, sonst am Ende)", "New separator line (below the selection, else at the end)")) { newSeparator() }
            }
            if let category {
                if model.config.categoryPlacement == .hidden && !category.isFavorites {
                    NoticeBox(title: Loc.t("Im LES-Modus deaktiviert", "Disabled in LES mode"),
                              text: Loc.t("Diese Kategorie ist nicht im Panel, es zeigt nur Favoriten. Du kannst sie hier weiter sortieren und Einträge in Favoriten ziehen. Die Suche findet ihre Plugins trotzdem.",
                                          "This category is not in the panel, it shows Favorites only. You can still sort it here and drag entries into Favorites. The search still finds its plugins."),
                              icon: "eye.slash.fill")
                }
                if category.entries.isEmpty {
                    VStack(spacing: DS.Space.s) {
                        Image(systemName: "tray").font(.system(size: 26)).foregroundColor(DS.textTertiary)
                        Text(Loc.t("Noch leer", "Empty")).font(DS.Font.bodyStrong).foregroundColor(DS.textSecondary)
                        Text(Loc.t("Plugins links doppelklicken oder hierher ziehen.", "Double-click plugins on the left or drag them here."))
                            .font(DS.Font.caption).foregroundColor(DS.textTertiary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 140)
                }
                // Always occupies its slot: a bar that appears on the first click would shift the list under
                // the mouse and cancel the drag that click starts.
                selectionBar(category)
                entryGrid(category)
                .onChange(of: categoryID) { _ in selection = []; selectionAnchor = nil }
                HintText(text: Loc.t("Ziehen sortiert · Rechtsklick für Icon, Name, Farbe", "Drag to reorder. Right-click for icon, name and color."))
            }
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.top, DS.Space.l)
        .padding(.bottom, DS.Space.l)
    }

    // MARK: Pads (like the panel)

    @FocusState private var entriesFocused: Bool

    /// The category as the panel shows it: its pages of 3×3 pads at the panel's pad size, side by side as far as
    /// this column allows, then the contents of every open folder as its own pads below.
    private func entryGrid(_ category: HMLauncherCore.Category) -> some View {
        GeometryReader { geo in
            // The panel's own page and entry size, narrower only when a page would not fit this column.
            let full = PageMetrics(style: model.config.panelStyle, page: model.config.panelPage, size: model.config.panelSize)
            let fit = (geo.size.width - CGFloat(full.page.columns - 1) * full.hSpacing) / CGFloat(full.page.columns)
            let itemWidth = max(min(full.itemWidth, fit), 40)
            let pageWidth = CGFloat(full.page.columns) * itemWidth + CGFloat(full.page.columns - 1) * full.hSpacing
            let layout = PadLayout(metrics: full, itemWidth: itemWidth,
                                   pagesPerRow: max(1, Int((geo.size.width + PanelView.blockSpacing * 2 + 1) / (pageWidth + PanelView.blockSpacing * 2 + 1))))
            let rows = flatRows(category)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: DS.Space.l) {
                    padBlocks(rows.filter { $0.folderID == nil }, layout, in: category)
                    ForEach(category.entries.filter { $0.isFolder && openFolders.contains($0.id) }) { folder in
                        openFolder(folder, rows: rows.filter { $0.folderID == folder.id }, layout, in: category)
                    }
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            .onDrop(of: [browserDragType, entriesDragType, .fileURL, .text], isTargeted: nil) { providers in
                // Empty area around the pads: entries move to the end, browser plugins land there too.
                if let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(entriesDragType.identifier) }) {
                    loadEntryIDs(p) { model.config.moveEntries($0, toFolder: nil, before: nil, in: category.id) }
                    return true
                }
                return dropNew(providers, into: category.id, folder: nil, before: nil)
            }
        }
        .focusable()
        .focused($entriesFocused)
        .modifier(NoFocusRing())
        .onDeleteCommand { removeSelection() }
        .onMoveCommand { direction in moveSelectionCursor(direction, rows: flatRows(category), columns: model.config.panelStyle == .grid ? model.config.panelGrid.columns : 1) }
    }

    private struct PadLayout {
        let metrics: PageMetrics
        let itemWidth: CGFloat
        /// Pages side by side as far as the column allows.
        let pagesPerRow: Int
        var isList: Bool { metrics.style == .list }
    }

    /// The entries in pages of the panel's size and style (pads row by row, or list columns top to bottom, broken up
    /// by separator lines), pages side by side as far as they fit, a thin line between pages.
    private func padBlocks(_ rows: [FlatRow], _ layout: PadLayout, in category: HMLauncherCore.Category) -> some View {
        let placed = PanelLayout(separators: rows.map(\.entry.isSeparator), page: layout.metrics.page)
        let pageRows = stride(from: 0, to: placed.pageCount, by: layout.pagesPerRow).map { Array($0..<min($0 + layout.pagesPerRow, placed.pageCount)) }
        return VStack(alignment: .leading, spacing: PanelView.blockSpacing) {
            ForEach(Array(pageRows.enumerated()), id: \.offset) { r, pageRow in
                if r > 0 { pageLine.frame(height: 1) }
                HStack(alignment: .top, spacing: PanelView.blockSpacing) {
                    ForEach(Array(pageRow.enumerated()), id: \.offset) { c, page in
                        if c > 0 { pageLine.frame(width: 1) }
                        pageView(page, placed, rows: rows, layout, in: category)
                    }
                }
            }
        }
    }

    /// One page: only the rows and columns it fills.
    private func pageView(_ number: Int, _ placed: PanelLayout, rows: [FlatRow], _ layout: PadLayout, in category: HMLauncherCore.Category) -> some View {
        let page = placed.page, m = layout.metrics
        let own = placed.cells.indices.filter { placed.cells[$0].page == number }
        let columns = page.columnMajor ? 1 : min(page.columns, own.contains { placed.cells[$0].isSeparator } ? page.columns : own.count)
        let lineWidth = CGFloat(columns) * layout.itemWidth + CGFloat(max(columns - 1, 0)) * m.hSpacing
        func cell(_ i: Int) -> some View {
            // Left half of the page: a folder's pop-over opens to the left, so it never covers
            // the pads (often other folders) to its right.
            padCell(rows[i], number: placed.cells[i].slot ?? 0, layout, width: placed.cells[i].isSeparator ? lineWidth : layout.itemWidth, in: category,
                    popoverEdge: page.columns > 1 && placed.cells[i].column < page.columns / 2 ? .leading : .trailing)
        }
        return Group {
            if page.columnMajor {
                HStack(alignment: .top, spacing: m.hSpacing) {
                    ForEach(0..<((own.last.map { placed.cells[$0].column } ?? -1) + 1), id: \.self) { c in
                        VStack(spacing: m.vSpacing) {
                            ForEach(own.filter { placed.cells[$0].column == c }, id: \.self) { cell($0) }
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: m.vSpacing) {
                    ForEach(Array(PanelView.bands(own, placed).enumerated()), id: \.offset) { _, band in
                        if !band.isEmpty { HStack(spacing: m.hSpacing) { ForEach(band, id: \.self) { cell($0) } } }
                    }
                }
            }
        }
    }

    private var pageLine: some View { Rectangle().fill(Palette.current.padStripe) }

    private func padCell(_ row: FlatRow, number: Int, _ layout: PadLayout, width: CGFloat, in category: HMLauncherCore.Category,
                         popoverEdge: Edge = .trailing) -> some View {
        let m = layout.metrics
        let height = row.entry.isSeparator ? PageMetrics.lineHeight : m.itemHeight
        return Group {
            if row.entry.isSeparator { separatorRow(row, in: category).frame(width: width) }
            else { entryRow(row, number: number, in: category, padWidth: width, padHeight: height, listStyle: layout.isList) }
        }
            // Own drag & drop: the payload works for pads and for categories alike.
            .onDrag { dragPayload(for: row.id) } preview: {
                // Just a count next to the cursor instead of a shrunken copy of the pad.
                DragCountBadge(count: selection.contains(row.id) ? selection.count : 1)
            }
            // The gaps between the pads belong to the pads: a drop on the marker lands there, not at the end.
            .padding(.horizontal, m.hSpacing / 2).padding(.vertical, m.vSpacing / 2)
            .contentShape(Rectangle())
            .onDrop(of: [browserDragType, entriesDragType, .fileURL, .text], delegate: RowDropDelegate(
                row: SettingsViewRow(id: row.id, isFolder: row.entry.isFolder), drop: dropState,
                perform: { spot, providers in dropOnRow(row, spot, providers, in: category) },
                size: CGSize(width: width + m.hSpacing, height: height + m.vSpacing),
                sideways: !layout.isList && !row.entry.isSeparator))
            .padding(.horizontal, -m.hSpacing / 2).padding(.vertical, -m.vSpacing / 2)
            .modifier(FolderPopoverHost(isFolder: row.entry.isFolder && row.folderID == nil,
                                        isPresented: Binding(get: { folderPopover == row.id },
                                                             set: { if !$0, folderPopover == row.id { folderPopover = nil } }),
                                        edge: popoverEdge,
                                        onHover: { folderPadHover(row.id, $0) }) {
                // AnyView: the pop-over draws pads itself, which would make this view's type recursive.
                AnyView(folderPopoverContent(row.entry, layout, in: category))
            })
    }

    // MARK: Folder pop-over

    private func openFolderPopover(_ id: UUID) {
        folderPopoverTask?.cancel()
        overFolderPopover = false
        folderPopover = id
    }

    /// Hovering a folder pad opens its pop-over after a moment (not while a mouse button is held, e.g. dragging);
    /// leaving both the pad and the pop-over closes it after a short grace period, so the pointer can cross over.
    private func folderPadHover(_ id: UUID, _ inside: Bool) {
        folderPopoverTask?.cancel()
        if inside {
            hoveredFolderPad = id
            guard folderPopover != id else { return }
            folderPopoverTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled, hoveredFolderPad == id, NSEvent.pressedMouseButtons == 0 else { return }
                openFolderPopover(id)
            }
        } else {
            if hoveredFolderPad == id { hoveredFolderPad = nil }
            scheduleFolderPopoverClose()
        }
    }

    private func scheduleFolderPopoverClose() {
        folderPopoverTask?.cancel()
        guard folderPopover != nil else { return }
        folderPopoverTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, !overFolderPopover, hoveredFolderPad != folderPopover,
                  NSEvent.pressedMouseButtons == 0 else { return }
            folderPopover = nil
        }
    }

    /// A folder's contents as pads, like the panel's side list: drag them out to take them out, drop plugins in,
    /// right-click for icon, name and color.
    private func folderPopoverContent(_ folder: Entry, _ layout: PadLayout, in category: HMLauncherCore.Category) -> AnyView {
        let current = category.entries.first { $0.id == folder.id } ?? folder
        let rows = (current.children ?? []).map { FlatRow(entry: $0, folderID: current.id) }
        let popLayout = PadLayout(metrics: layout.metrics, itemWidth: layout.itemWidth, pagesPerRow: 1)
        return AnyView(VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(spacing: 6) {
                Image(systemName: "folder.fill").foregroundColor(.accent)
                Text(current.title).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary).lineLimit(1)
                Text("\(rows.filter { !$0.entry.isSeparator }.count)").font(DS.Font.caption.monospacedDigit()).foregroundColor(DS.textTertiary)
                Spacer(minLength: DS.Space.s)
            }
            if rows.isEmpty {
                Text(Loc.t("Leer – Plugins hierher ziehen", "Empty. Drag plugins here."))
                    .font(DS.Font.caption).foregroundColor(DS.textTertiary)
                    .frame(width: max(layout.itemWidth * 1.5, 220), height: 60)
                    .background(RoundedRectangle(cornerRadius: DS.Radius.m).strokeBorder(DS.hairline, style: StrokeStyle(lineWidth: 1, dash: [4])))
                    .onDrop(of: [browserDragType, entriesDragType, .fileURL, .text], isTargeted: nil) { providers in
                        dropIntoFolder(current, providers, in: category)
                    }
            } else {
                ScrollView(.vertical) { padBlocks(rows, popLayout, in: category).padding(4) }
                    .frame(maxHeight: 520)
                    .fixedSize(horizontal: true, vertical: rows.count <= 9)
            }
            HintText(text: Loc.t("Zum Herausnehmen auf die Pads ziehen.", "Drag onto the pads to take entries out."))
        }
        .padding(DS.Space.l)
        .background(DS.surface)
        .themedColorScheme()
        .foregroundColor(DS.textPrimary)
        .environment(\.locale, Loc.locale)
        .onHover { inside in
            overFolderPopover = inside
            if !inside { scheduleFolderPopoverClose() } else { folderPopoverTask?.cancel() }
        })
    }

    /// An open folder below the category's pads: its name, then its contents as pads (keys 1–9 as in the panel).
    private func openFolder(_ folder: Entry, rows: [FlatRow], _ layout: PadLayout, in category: HMLauncherCore.Category) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: 6) {
                Image(systemName: "folder.fill").foregroundColor(.accent)
                Text(folder.title).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                Text("\(rows.filter { !$0.entry.isSeparator }.count)").font(DS.Font.caption.monospacedDigit()).foregroundColor(DS.textTertiary)
                Rectangle().fill(DS.hairline).frame(height: 1)
                Button { openFolders.remove(folder.id) } label: {
                    Image(systemName: "chevron.up").font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderless).foregroundColor(.dimText)
                .help(Loc.t("Inhalt ausblenden", "Hide contents"))
            }
            if rows.isEmpty {
                Text(Loc.t("Leer – Einträge hierher ziehen", "Empty. Drag entries here."))
                    .font(DS.Font.caption).foregroundColor(DS.textTertiary)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(RoundedRectangle(cornerRadius: DS.Radius.m).strokeBorder(DS.hairline, style: StrokeStyle(lineWidth: 1, dash: [4])))
                    .onDrop(of: [browserDragType, entriesDragType, .fileURL, .text], isTargeted: nil) { providers in
                        dropIntoFolder(folder, providers, in: category)
                    }
            } else {
                padBlocks(rows, layout, in: category)
            }
        }
    }

    private func dropIntoFolder(_ folder: Entry, _ providers: [NSItemProvider], in category: HMLauncherCore.Category) -> Bool {
        dropOnRow(FlatRow(entry: folder, folderID: nil), .into, providers, in: category)
    }

    /// Arrow keys move the selection: ← → by one entry, ↑ ↓ to the row above or below (a separator line is one too).
    private func moveSelectionCursor(_ direction: MoveCommandDirection, rows: [FlatRow], columns: Int) {
        guard !rows.isEmpty else { return }
        let current = selectionAnchor.flatMap { id in rows.firstIndex { $0.id == id } }
        let next: Int
        if let current {
            let step = direction == .left || direction == .up ? -1 : 1
            let vertical = direction == .up || direction == .down
            next = vertical && columns > 1 ? neighbour(of: current, step, rows: rows, columns: columns) : min(max(current + step, 0), rows.count - 1)
        } else {
            next = 0
        }
        selection = [rows[next].id]
        selectionAnchor = rows[next].id
    }

    /// The entry above or below, across the category's pads and the open folders below them.
    private func neighbour(of current: Int, _ step: Int, rows: [FlatRow], columns: Int) -> Int {
        var bands: [[Int]] = []
        for i in rows.indices {
            let line = rows[i].entry.isSeparator
            if let last = bands.last, let previous = last.last, !line, !rows[previous].entry.isSeparator,
               rows[previous].folderID == rows[i].folderID, last.count < columns {
                bands[bands.count - 1].append(i)
            } else {
                bands.append([i])
            }
        }
        guard let b = bands.firstIndex(where: { $0.contains(current) }), bands.indices.contains(b + step) else { return current }
        let column = bands[b].firstIndex(of: current) ?? 0
        return bands[b + step][min(column, bands[b + step].count - 1)]
    }

    // MARK: Folders

    private struct FlatRow: Identifiable {
        let entry: Entry
        let folderID: UUID?     // set for plugins shown inside an expanded folder
        var id: UUID { entry.id }
    }

    /// Top-level entries first, then the contents of each open folder — the order the pads are drawn in.
    private func flatRows(_ category: HMLauncherCore.Category) -> [FlatRow] {
        let top = category.entries.map { FlatRow(entry: $0, folderID: nil) }
        let inside = category.entries.filter { $0.isFolder && openFolders.contains($0.id) }.flatMap { folder in
            (folder.children ?? []).map { FlatRow(entry: $0, folderID: folder.id) }
        }
        return top + inside
    }

    // MARK: Selection (⇧ range, ⌘ toggle)

    /// Rows carry their own drag (`onDrag`), which keeps clicks from reaching the List's native selection,
    /// so clicks on a row select here. The List binding still handles clicks on the row margins and ⌫.
    private func select(_ id: UUID, rows: [FlatRow]) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.shift), let anchor = selectionAnchor,
           let a = rows.firstIndex(where: { $0.id == anchor }), let b = rows.firstIndex(where: { $0.id == id }) {
            selection = Set(rows[min(a, b)...max(a, b)].map(\.id))
        } else if flags.contains(.command) {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
            selectionAnchor = id
        } else {
            selection = [id]
            selectionAnchor = id
        }
    }

    /// Dragging a selected row carries the whole selection.
    private func dragPayload(for id: UUID) -> NSItemProvider {
        let ids = selection.contains(id) ? model.config.orderedEntryIDs(in: categoryID).filter(selection.contains) : [id]
        EntryDrag.ids = ids
        let provider = NSItemProvider()
        let data = Data(ids.map(\.uuidString).joined(separator: ",").utf8)
        provider.registerDataRepresentation(forTypeIdentifier: entriesDragType.identifier, visibility: .ownProcess) { done in
            done(data, nil)
            return nil
        }
        return provider
    }

    /// Uses the ids remembered at drag start right away. Loading them from the item provider is asynchronous
    /// and AppKit only delivers after its drop animation, which made every drop visibly wait.
    private func loadEntryIDs(_ provider: NSItemProvider, _ then: @escaping ([UUID]) -> Void) {
        if let ids = EntryDrag.ids {
            EntryDrag.ids = nil
            then(ids)
            return
        }
        provider.loadDataRepresentation(forTypeIdentifier: entriesDragType.identifier) { data, _ in
            guard let data, let text = String(data: data, encoding: .utf8) else { return }
            let ids = text.split(separator: ",").compactMap { UUID(uuidString: String($0)) }
            DispatchQueue.main.async { then(ids) }
        }
    }

    /// Drop on a row: before/after it in its container, or into a folder. Entries move, browser plugins are added.
    private func dropOnRow(_ row: FlatRow, _ spot: DropSpot, _ providers: [NSItemProvider], in category: HMLauncherCore.Category) -> Bool {
        let folder: UUID? = spot == .into ? row.entry.id : row.folderID
        if let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(entriesDragType.identifier) }) {
            loadEntryIDs(p) { ids in
                guard !ids.contains(row.id) else { return } // dropped onto itself
                model.config.moveEntries(ids, toFolder: folder, before: anchor(for: row, spot, excluding: Set(ids), in: category.id), in: category.id)
            }
            return true
        }
        return dropNew(providers, into: category.id, folder: folder, before: anchor(for: row, spot, excluding: [], in: category.id))
    }

    /// Drops from the browser or Finder land in front of `anchor` (nil = at the end), also plugins already there.
    private func dropNew(_ providers: [NSItemProvider], into categoryID: UUID, folder: UUID?, before anchor: UUID?) -> Bool {
        if takeBrowserDrop(providers, into: categoryID, folder: folder, before: anchor) { return true }
        if importFiles(providers, into: categoryID, folder: folder, before: anchor) { return true }
        for p in providers {
            _ = p.loadObject(ofClass: NSString.self) { obj, _ in
                guard let uri = obj as? String else { return }
                DispatchQueue.main.async {
                    if let item = catalog.items.first(where: { $0.uri == uri }) {
                        model.config.insertEntries([item], to: categoryID, folder: folder, before: anchor)
                    }
                }
            }
        }
        return true
    }

    /// The entry the dropped ones go in front of (nil = end of the container).
    private func anchor(for row: FlatRow, _ spot: DropSpot, excluding moving: Set<UUID>, in categoryID: UUID) -> UUID? {
        switch spot {
        case .into: return nil
        case .before: return row.id
        case .after:
            let container = row.folderID.flatMap { model.config.findEntry($0, in: categoryID)?.children }
                ?? model.config.categories.first { $0.id == categoryID }?.entries ?? []
            guard let i = container.firstIndex(where: { $0.id == row.id }) else { return nil }
            return container[(i + 1)...].first { !moving.contains($0.id) }?.id
        }
    }

    /// Entries from the right-hand list move into the category; plugin URIs from the browser are added.
    private func dropOnCategory(_ providers: [NSItemProvider], _ target: UUID) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(entriesDragType.identifier) }) else {
            return dropNew(providers, into: target, folder: nil, before: nil)
        }
        let source = categoryID
        loadEntryIDs(provider) { ids in
            model.config.moveEntries(ids, toCategory: target, from: source)
            selection = []
        }
        return true
    }

    private func moveSelection(toCategory target: UUID) {
        model.config.moveEntries(model.config.orderedEntryIDs(in: categoryID).filter(selection.contains), toCategory: target, from: categoryID)
        selection = []
    }

    private func groupSelection() {
        guard let folder = model.config.groupEntries(Array(selection), in: categoryID, named: Loc.t("Neue Gruppe", "New Group")) else { return }
        selection = [folder]
        renamingEntry = folder
    }

    private func removeSelection() {
        for id in selection { model.config.removeEntry(id, from: categoryID) }
        selection = []
    }

    private func setColorForSelection(_ color: String?) {
        for id in selection { model.config.setColor(color, entry: id, in: categoryID) }
    }

    private func setIconForSelection(_ icon: String) {
        for id in selection { model.config.setIcon(icon, entry: id, in: categoryID) }
    }

    private func moveSelection(toFolder folder: UUID?) {
        model.config.moveEntries(model.config.orderedEntryIDs(in: categoryID).filter(selection.contains),
                                 toFolder: folder, before: nil, in: categoryID)
    }

    @ViewBuilder
    private func selectionBar(_ category: HMLauncherCore.Category) -> some View {
        if selection.isEmpty {
            // Two lines in a narrow column.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DS.Space.l) { pickHints; editHints }
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    HStack(spacing: DS.Space.l) { pickHints }
                    HStack(spacing: DS.Space.l) { editHints }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            .padding(.horizontal, DS.Space.s)
        } else {
            activeSelectionBar(category)
        }
    }

    @ViewBuilder private var pickHints: some View {
        keyHint("⇧", Loc.t("Bereich", "range"))
        keyHint("⌘", Loc.t("einzeln", "single"))
        keyHint("⌘G", Loc.t("gruppieren", "group"))
    }

    @ViewBuilder private var editHints: some View {
        keyHint("⌘X ⌘V", Loc.t("verschieben", "move"))
        keyHint("⌫", Loc.t("entfernen", "remove"))
    }

    /// "⌘G group" — a key cap and what it does.
    private func keyHint(_ key: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Text(key)
                .font(DS.Font.keycap)
                .foregroundColor(DS.textSecondary)
                .fixedSize()
                .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 17)
                .background(RoundedRectangle(cornerRadius: 4).fill(DS.raised))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(DS.hairline))
            Text(text).font(DS.Font.caption).foregroundColor(DS.textTertiary).fixedSize()
        }
    }

    private func activeSelectionBar(_ category: HMLauncherCore.Category) -> some View {
        let folders = category.entries.filter { $0.isFolder && !selection.contains($0.id) }
        // Scrolls sideways when the column is narrow: wider than the column, the bar pushed the whole column
        // (pads and heading) out of the window.
        return ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 10) {
            Text(Loc.t("\(selection.count) ausgewählt", "\(selection.count) selected")).font(DS.Font.secondaryStrong)
            Button { groupSelection() } label: { Label(Loc.t("Gruppieren", "Group"), systemImage: "folder.badge.plus") }
                .keyboardShortcut("g", modifiers: .command)
                .help(Loc.t("Ausgewählte Plugins in einen neuen Ordner (⌘G)", "Put the selected plugins into a new folder (⌘G)"))
            Button { bulkIcons = true } label: { Label("Icon", systemImage: "paintpalette") }
                .popover(isPresented: $bulkIcons) { IconPicker(selected: "") { setIconForSelection($0); bulkIcons = false } }
            ColorMenu(title: Loc.t("Farbe", "Color"), onPick: setColorForSelection)
                .fixedSize()
            Menu(Loc.t("In Ordner", "To Folder")) {
                ForEach(folders) { f in Button(f.title) { moveSelection(toFolder: f.id) } }
                Divider()
                Button(Loc.t("Aus Ordnern nehmen", "Take Out of Folders")) { moveSelection(toFolder: nil) }
            }
            .fixedSize()
            Menu(Loc.t("In Kategorie", "To Category")) {
                ForEach(model.config.categories.filter { $0.id != category.id }) { c in
                    Button(c.name) { moveSelection(toCategory: c.id) }
                }
            }
            .fixedSize()
            Button(role: .destructive) { removeSelection() } label: { Label(Loc.t("Entfernen", "Remove"), systemImage: "trash") }
            Spacer()
            Button(Loc.t("Auswahl aufheben", "Deselect")) { selection = [] }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, DS.Space.m)
        .frame(height: 34) }
        .buttonStyle(.borderless)
        .foregroundColor(DS.textPrimary)
        .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34)
        .plate(lit: true, radius: DS.Radius.m)
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).stroke(Color.brandBlue.opacity(0.5)))
    }

    private func newFolder(in categoryID: UUID? = nil) {
        let id = categoryID ?? self.categoryID
        let folder = model.config.addFolder(named: Loc.t("Neuer Ordner", "New Folder"), to: id)
        renamingEntry = folder
    }

    /// Below the selected entry (in its folder), without a selection at the end.
    private func newSeparator() {
        let rows = category.map(flatRows) ?? []
        let below = rows.last { selection.contains($0.id) }
        let id = model.config.addSeparator(to: categoryID, folder: below?.folderID,
                                           before: below.flatMap { anchor(for: $0, .after, excluding: [], in: categoryID) })
        selection = [id]
        selectionAnchor = id
    }

    @State private var renamingEntry: UUID?

    private func entryRow(_ row: FlatRow, number: Int, in category: HMLauncherCore.Category, padWidth: CGFloat? = nil, padHeight: CGFloat = 66,
                          listStyle: Bool = false) -> some View {
        let entry = row.entry
        let folders = category.entries.filter(\.isFolder)
        let multi = selection.contains(entry.id) && selection.count > 1
        return EntryRow(
            index: number, entry: entry,
            isSelected: selection.contains(entry.id),
            selectionCount: multi ? selection.count : 1,
            onSelect: {
                select(entry.id, rows: flatRows(category)); entriesFocused = true
                // A plain click on a folder opens its contents beside it.
                if entry.isFolder, row.folderID == nil, NSEvent.modifierFlags.intersection([.shift, .command]).isEmpty { openFolderPopover(entry.id) }
            },
            onGroup: groupSelection,
            available: entry.isFolder || entry.action != nil || catalog.items.isEmpty
                || (entry.chain.map { $0.allSatisfy { catalog.index.resolve(Entry(item: $0)) != nil } } ?? (catalog.index.resolve(entry) != nil)),
            isExpanded: openFolders.contains(entry.id),
            folders: folders.map { ($0.id, $0.title) },
            inFolder: row.folderID != nil,
            startRenaming: Binding(get: { renamingEntry == entry.id }, set: { if !$0 { renamingEntry = nil } }),
            onToggle: { if openFolders.contains(entry.id) { openFolders.remove(entry.id) } else { openFolders.insert(entry.id) } },
            onIcon: { icon in multi ? setIconForSelection(icon) : model.config.setIcon(icon, entry: entry.id, in: category.id) },
            onName: { name in
                if entry.isFolder { if let name { model.config.renameFolder(entry.id, in: category.id, to: name) } }
                else { model.config.setDisplayName(name, entry: entry.id, in: category.id) }
            },
            onRemove: { multi ? removeSelection() : model.config.removeEntry(entry.id, from: category.id) },
            onMoveTo: { folder in multi ? moveSelection(toFolder: folder) : model.config.moveEntry(entry.id, toFolder: folder, in: category.id) },
            categories: model.config.categories.filter { $0.id != category.id }.map { ($0.id, $0.name) },
            onMoveToCategory: { target in
                if multi { moveSelection(toCategory: target) } else { model.config.moveEntries([entry.id], toCategory: target, from: category.id) }
            },
            color: Color(label: model.config.colorID(for: entry)) ?? (entry.isFolder ? Color.accent : nil),   // folders: accent unless labeled
            ownColor: entry.colorID,
            rules: entry.isFolder ? [] : ColorRule.forItem(catalog.index.resolve(entry)
                ?? PluginItem(uri: entry.uri, name: entry.name, source: entry.source, path: entry.path)),
            ruleColor: { model.config.colorRule($0) },
            onColor: { color in multi ? setColorForSelection(color) : model.config.setColor(color, entry: entry.id, in: category.id) },
            onRuleColor: { model.config.setColorRule($1, for: $0) },
            onDissolve: { model.config.dissolveFolder(entry.id, in: category.id) },
            drop: dropState,
            onEditChain: entry.chain == nil ? nil : { chainEditor = ChainEditTarget(entryID: entry.id) },
            onUpdateAction: entry.action?.kind.takesValue == true ? { model.config.updateAction(entry.id, in: category.id, to: $0) } : nil,
            streamDeckToken: model.config.streamDeckToken,
            insertStyle: insertStyle(of: entry),
            styleLines: { MenuLine.insertStyle(model, StyleTarget.of(multi ? selectedEntries(category) : [entry], index: model.searchIndex)) },
            onShortcut: entry.isFolder || entry.chain != nil || entry.action != nil ? nil : { requestShortcut(catalog.index.resolve(entry) ?? PluginItem(uri: entry.uri, name: entry.name, source: entry.source, path: entry.path)) },
            shortcutLabel: entry.isFolder ? nil : model.config.itemShortcut(for: catalog.index.resolve(entry)
                ?? PluginItem(uri: entry.uri, name: entry.name, source: entry.source, path: entry.path)).map { KeyNames.describe($0.combo) },
            padWidth: padWidth, padHeight: padHeight, listStyle: listStyle)
    }

    private func insertStyle(of entry: Entry) -> InsertStyle {
        if entry.isFolder { return entry.insertStyle ?? InsertStyle() }
        if entry.chain != nil { return (entry.chainStyles ?? []).reduce(InsertStyle()) { $0.union($1) } }
        return entry.uri.isEmpty ? InsertStyle() : model.config.insertStyle(uri: catalog.index.resolve(entry)?.uri ?? entry.uri, index: model.searchIndex)
    }

    private func selectedEntries(_ category: HMLauncherCore.Category) -> [Entry] {
        category.entries.flatMap { [$0] + ($0.children ?? []) }.filter { selection.contains($0.id) }
    }

    private func separatorRow(_ row: FlatRow, in category: HMLauncherCore.Category) -> some View {
        let id = row.id
        let multi = selection.contains(id) && selection.count > 1
        return SeparatorRow(
            title: row.entry.title, isSelected: selection.contains(id), selectionCount: multi ? selection.count : 1,
            onSelect: { select(id, rows: flatRows(category)); entriesFocused = true },
            onName: { model.config.renameSeparator(id, in: category.id, to: $0) },
            onRemove: { multi ? removeSelection() : model.config.removeEntry(id, from: category.id) },
            categories: model.config.categories.filter { $0.id != category.id }.map { ($0.id, $0.name) },
            onMoveToCategory: { target in
                if multi { moveSelection(toCategory: target) } else { model.config.moveEntries([id], toCategory: target, from: category.id) }
            },
            spot: { dropState.marker?.id == id ? dropState.marker?.spot : nil }, drop: dropState)
    }

    // MARK: Presets from Finder

    /// Handles a drop of files from Finder. Returns false when the drop holds no files (then it's a plugin URI).
    private func importFiles(_ providers: [NSItemProvider], into categoryID: UUID, folder: UUID?, before anchor: UUID?) -> Bool {
        let files = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !files.isEmpty else { return false }
        let group = DispatchGroup()
        var urls: [Int: URL] = [:]   // they load in any order, but land in the order dragged
        let lock = NSLock()
        for (i, p) in files.enumerated() {
            group.enter()
            _ = p.loadObject(ofClass: NSURL.self) { obj, _ in
                if let url = obj as? URL { lock.lock(); urls[i] = url; lock.unlock() }
                group.leave()
            }
        }
        group.notify(queue: .main) { importPresets(files.indices.compactMap { urls[$0] }, into: categoryID, folder: folder, before: anchor) }
        return true
    }

    /// Presets Live already lists are added right away. Others are copied into the User Library (after asking),
    /// then added as soon as Live has picked them up.
    private func importPresets(_ urls: [URL], into categoryID: UUID, folder: UUID?, before anchor: UUID?) {
        let presets = urls.filter(PresetFormat.isPresetFile)
        if presets.isEmpty {
            alert(Loc.t("Keine Presets", "No presets"),
                  Loc.t("Ziehen kannst du .adg, .adv, .vstpreset, .aupreset, .fxp, .fxb und .amxd.",
                        "You can drag in .adg, .adv, .vstpreset, .aupreset, .fxp, .fxb and .amxd files."))
            return
        }
        Task { @MainActor in
            var missing = addMatches(presets, into: categoryID, folder: folder, before: anchor)
            if missing.isEmpty { return }
            try? await catalog.refresh(rescan: true) // the list may just be older than the file
            missing = addMatches(missing, into: categoryID, folder: folder, before: anchor)
            if missing.isEmpty { return }

            let library = ScriptInstaller.userLibrary
            let names = missing.map(\.lastPathComponent).joined(separator: "\n")
            guard confirm(Loc.t("In die User Library kopieren?", "Copy into the User Library?"),
                          Loc.t("Live kennt diese Presets noch nicht:\n\(names)\n\nHYNE ASM kopiert sie nach „User Library/Presets/HYNE ASM“, damit Live sie laden kann. Die Originale bleiben, wo sie sind.",
                                "Live doesn't know these presets yet:\n\(names)\n\nHYNE ASM copies them to “User Library/Presets/HYNE ASM” so Live can load them. The originals stay where they are."),
                          ok: Loc.t("Kopieren", "Copy")) else { return }
            var copies: [URL] = []
            for file in missing {
                let target = PresetImport.isInside(file, library) ? file : PresetImport.copyDestination(for: file, library: library)
                if target != file {
                    do {
                        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try FileManager.default.copyItem(at: file, to: target)
                    } catch {
                        alert(Loc.t("Kopieren fehlgeschlagen", "Copy failed"), "\(file.lastPathComponent): \(error.localizedDescription)")
                        continue
                    }
                }
                copies.append(target)
            }
            // Live scans the User Library on its own (~6 s). Each check makes Live walk its browser, so check sparingly.
            for _ in 0..<6 where !copies.isEmpty {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                try? await catalog.refresh(rescan: true)
                copies = addMatches(copies, into: categoryID, folder: folder, before: anchor)
            }
            if !copies.isEmpty {
                alert(Loc.t("Noch nicht in Live", "Not in Live yet"),
                      Loc.t("Live hat \(copies.map(\.lastPathComponent).joined(separator: ", ")) noch nicht eingelesen. Die Datei liegt in „User Library/Presets/HYNE ASM“. Lade die Liste gleich mit ↻ neu und füg sie dann hinzu.",
                            "Live hasn't picked up \(copies.map(\.lastPathComponent).joined(separator: ", ")) yet. The file is in “User Library/Presets/HYNE ASM”. Reload the list with ↻ in a moment, then add it."))
            }
        }
    }

    /// Adds every file Live lists and returns the ones it doesn't (yet).
    private func addMatches(_ files: [URL], into categoryID: UUID, folder: UUID?, before anchor: UUID?) -> [URL] {
        let library = ScriptInstaller.userLibrary
        let matches = files.map { ($0, PresetImport.match($0, in: catalog.items, library: library)) }
        let items = matches.compactMap(\.1)
        if !items.isEmpty { model.config.insertEntries(items, to: categoryID, folder: folder, before: anchor) }
        return matches.filter { $0.1 == nil }.map(\.0)
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    private func confirm(_ title: String, _ text: String, ok: String) -> Bool {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.addButton(withTitle: ok)
        a.addButton(withTitle: Loc.t("Abbrechen", "Cancel"))
        return a.runModal() == .alertFirstButtonReturn
    }

    /// A browser selection (several folders/plugins) dropped onto the list, a row or a category.
    private func takeBrowserDrop(_ providers: [NSItemProvider], into categoryID: UUID, folder: UUID?, before anchor: UUID?) -> Bool {
        guard providers.contains(where: { $0.hasItemConformingToTypeIdentifier(browserDragType.identifier) }),
              let sel = BrowserDrag.selection else { return false }
        BrowserDrag.selection = nil
        insertSelection(sel, to: categoryID, folder: folder, before: anchor)
        return true
    }
}

private enum BrowserSection: Equatable {
    case presets, live, vendors, livePresets

    init(_ group: PluginGroup) {
        if group.title.hasPrefix(PresetFormat.groupPrefix) { self = .presets }
        else if group.title.hasPrefix(PresetFormat.livePrefix) { self = .livePresets }
        else if group.title.hasPrefix("Live · ") { self = .live }
        else { self = .vendors }
    }

    var title: String {
        switch self {
        case .presets: return Loc.t("Eigene Presets", "Your Presets")
        case .live: return Loc.t("Live-Devices", "Live Devices")
        case .vendors: return Loc.t("Plugins nach Hersteller", "Plugins by Manufacturer")
        case .livePresets: return Loc.t("Live-Presets nach Device", "Live Presets by Device")
        }
    }

    var symbol: String {
        switch self {
        case .presets: return "doc.on.doc"
        case .live: return "square.stack.3d.up"
        case .vendors: return "folder"
        case .livePresets: return "slider.horizontal.3"
        }
    }

    /// The group title without the section prefix the label already says.
    static func displayTitle(_ group: PluginGroup) -> String {
        for prefix in [PresetFormat.groupPrefix, PresetFormat.livePrefix, "Live · "] where group.title.hasPrefix(prefix) {
            return String(group.title.dropFirst(prefix.count))
        }
        return group.title
    }
}

struct ChainEditTarget: Identifiable {
    let id = UUID()
    let entryID: UUID?
    /// A new entry: a track template instead of a chain, filled from the track selected in Live.
    var isTrack = false
    var reading: TrackReading?
}

/// Keyboard focus on the pad area (for ⌫ and the arrow keys) without the blue ring around the whole column.
private struct NoFocusRing: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) { content.focusEffectDisabled() } else { content }
    }
}
