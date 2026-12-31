import AppKit
import SwiftUI
import UniformTypeIdentifiers
import HMLauncherCore

// Rows of the entry list on the Library page ("looks like the panel") and the icon picker.

struct EntryRow: View {
    /// Place on its panel page (keys 1–9).
    let index: Int
    let entry: Entry
    let isSelected: Bool
    let selectionCount: Int
    let onSelect: () -> Void
    let onGroup: () -> Void
    let available: Bool
    let isExpanded: Bool
    let folders: [(UUID, String)]
    let inFolder: Bool
    @Binding var startRenaming: Bool
    let onToggle: () -> Void
    let onIcon: (String) -> Void
    let onName: (String?) -> Void
    let onRemove: () -> Void
    let onMoveTo: (UUID?) -> Void
    let categories: [(UUID, String)]
    let onMoveToCategory: (UUID) -> Void
    let color: Color?
    let ownColor: String?
    let rules: [ColorRule]
    let ruleColor: (ColorRule) -> String?
    let onColor: (String?) -> Void
    let onRuleColor: (ColorRule, String?) -> Void
    let onDissolve: () -> Void
    @ObservedObject var drop: DropState
    /// "Shortcut …": opens the Shortcuts page with this plugin ready to record.
    var onEditChain: (() -> Void)? = nil
    /// Tempo / time signature entries: new values from the right-click menu.
    var onUpdateAction: ((LiveAction) -> Void)? = nil
    var streamDeckToken = ""
    /// The ticks of this entry (a chain: of its steps), and the lines for its menu.
    var insertStyle = InsertStyle()
    var styleLines: () -> [MenuLine] = { [] }
    var onShortcut: (() -> Void)? = nil
    var shortcutLabel: String? = nil
    /// Set: drawn as a pad of the panel's 3×3 blocks (this width) instead of a row.
    var padWidth: CGFloat? = nil
    var padHeight: CGFloat = 66
    /// With `padWidth` set: a row of the panel's list style (that wide) instead of a pad.
    var listStyle = false
    private var isPad: Bool { padWidth != nil && !listStyle }
    private var dropSpot: DropSpot? { drop.marker?.id == entry.id ? drop.marker?.spot : nil }
    @State private var showIcons = false
    @State private var editingValue = false
    @State private var renaming = false
    @State private var name = ""
    @State private var hovered = false

    var body: some View {
        base
        .overlay(alignment: isPad ? .top : .leading) {
            // Click target over the icon opens the icon list.
            Color.clear.frame(width: listStyle ? 26 : 34, height: isPad ? 26 : (listStyle ? padHeight : 42))
                .padding(.leading, isPad ? 0 : (listStyle ? 28 : 30)).padding(.top, isPad ? 9 : 0)
                .contentShape(Rectangle())
                .onTapGesture { showIcons = true }
                .popover(isPresented: $showIcons, arrowEdge: .leading) { IconPicker(selected: entry.iconID) { onIcon($0); showIcons = false } }
        }
        .overlay {
            if renaming {
                // Focuses itself, so typing (and ⌫) goes into the name, not to the list's delete command.
                InlineNameField(initial: name,
                                onCommit: { new in renaming = false; onName(!entry.isFolder && new == entry.name ? nil : new) },
                                onCancel: { renaming = false })
                    .padding(.leading, isPad ? 4 : (listStyle ? 58 : 76)).padding(.trailing, isPad ? 4 : 40)
                    .frame(maxHeight: .infinity, alignment: isPad ? .bottom : .center)
                    .padding(.bottom, isPad ? 6 : 0)
            }
        }
        .onHover { hovered = $0 }
        .simultaneousGesture(TapGesture().onEnded { onSelect() })
        .overlay(alignment: dropMarkerAlignment) {
            if dropSpot == .before || dropSpot == .after {
                if !isPad {
                    Rectangle().fill(Color.accent).frame(height: 3).offset(y: dropSpot == .before ? -3 : 3)
                } else {
                    // Pads sit side by side: the marker is a bar in the gap left or right of the pad.
                    Rectangle().fill(Color.accent).frame(width: 3).offset(x: dropSpot == .before ? -4.5 : 4.5)
                }
            }
        }
        .overlay { if dropSpot == .into { RoundedRectangle(cornerRadius: 5).stroke(Color.accent, lineWidth: 2) } }
        .onChange(of: startRenaming) { start in
            if start { name = entry.title; renaming = true; startRenaming = false }
        }
        .onAppear { if startRenaming { name = entry.title; renaming = true; startRenaming = false } }
        .rowMenu { menu }
        .popover(isPresented: $editingValue, arrowEdge: .leading) {
            if let action = entry.action {
                LiveActionValueEditor(kind: action.kind, initial: action) { updated in
                    onUpdateAction?(updated)
                    editingValue = false
                }
            }
        }
    }

    private var dropMarkerAlignment: Alignment {
        if !isPad { return dropSpot == .after ? .bottom : .top }
        return dropSpot == .after ? .trailing : .leading
    }

    @ViewBuilder private var base: some View {
        let active = isSelected || hovered || dropSpot == .into
        if let padWidth, listStyle {
            LauncherListRow(number: index, symbol: IconCatalog.symbolName(for: entry.iconID), title: entry.title,
                            height: padHeight, active: active, available: available, color: color) { badges }
                .frame(width: padWidth)
                .help(subtitle ?? "")
        } else if let padWidth {
            LauncherPad(number: index, symbol: IconCatalog.symbolName(for: entry.iconID), title: entry.title,
                        height: padHeight, active: active, available: available, color: color) { badges }
                .frame(width: padWidth)
                .help(subtitle ?? "")
        } else {
            LauncherListRow(number: index, symbol: IconCatalog.symbolName(for: entry.iconID), title: entry.title,
                            height: padHeight, active: active, available: available, color: color, subtitle: subtitle) { badges }
        }
    }

    @ViewBuilder private var badges: some View {
        InsertStyleMark(style: insertStyle).foregroundColor(.dimText)
        if entry.isFolder {
            Text("\(entry.children?.filter { !$0.isSeparator }.count ?? 0)").font(DS.Font.caption).foregroundColor(.dimText)
            Button(action: onToggle) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right").font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.borderless).foregroundColor(.dimText)
            .help(isExpanded ? Loc.t("Inhalt ausblenden", "Hide contents") : Loc.t("Inhalt zeigen", "Show contents"))
        }
        if hovered {
            Button(action: onRemove) { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless).foregroundColor(.dimText).help(Loc.t("Entfernen", "Remove"))
        }
    }

    private var menu: [MenuLine] {
        let inheritsColor = !entry.isFolder
        guard selectionCount == 1 else {
            var lines: [MenuLine] = [
                .header(Loc.t("\(selectionCount) ausgewählt", "\(selectionCount) selected")),
                .colors(Loc.t("Farbe für alle", "Color for All"), current: nil, allowInherit: true, pick: onColor),
                .separator,
                .action(Loc.t("Gruppieren (⌘G)", "Group (⌘G)"), "folder.badge.plus", onGroup),
                .action(Loc.t("Icon für alle wählen …", "Choose Icon for All …"), "photo") { showIcons = true },
            ]
            lines += styleLines() + [.separator] + folderLines
            lines.append(.action(Loc.t("Aus Ordnern nehmen", "Take Out of Folders"), "arrow.up.right.square") { onMoveTo(nil) })
            return lines + categoryLines + [.separator, .action(Loc.t("Alle entfernen", "Remove All"), "trash", destructive: true, onRemove)]
        }
        var lines: [MenuLine] = [.colors(Loc.t("Farbe", "Color"), current: ownColor, allowInherit: inheritsColor) { id in
            onColor(!inheritsColor && id == ColorPalette.noneID ? nil : id)
        }, .separator]
        if entry.isFolder {
            lines += [
                .action(isExpanded ? Loc.t("Zuklappen", "Collapse") : Loc.t("Aufklappen", "Expand"), isExpanded ? "chevron.up" : "chevron.down", onToggle),
                .action(Loc.t("Umbenennen …", "Rename …"), "pencil") { name = entry.title; renaming = true },
                .action(Loc.t("Icon wählen …", "Choose Icon …"), "photo") { showIcons = true },
            ]
            lines += styleLines() + [.separator] + categoryLines
            return lines + [
                .action(Loc.t("Ordner auflösen", "Dissolve Folder"), "rectangle.3.group", onDissolve),
                .separator,
                .action(Loc.t("Ordner löschen", "Delete Folder"), "trash", destructive: true, onRemove),
            ]
        }
        if let onEditChain { lines.append(.action(entry.track != nil ? Loc.t("Spur-Vorlage bearbeiten …", "Edit Track Template …") : Loc.t("Kette bearbeiten …", "Edit Chain …"), entry.track != nil ? "slider.horizontal.3" : "link", onEditChain)) }
        if onUpdateAction != nil, let kind = entry.action?.kind, kind.takesValue {
            lines.append(.action(kind == .setTempo ? Loc.t("Tempo ändern …", "Change Tempo …") : Loc.t("Taktart ändern …", "Change Time Signature …"), "metronome") { editingValue = true })
        }
        lines += [
            .action(Loc.t("Umbenennen …", "Rename …"), "pencil") { name = entry.displayName ?? entry.name; renaming = true },
            .action(Loc.t("Icon wählen …", "Choose Icon …"), "photo") { showIcons = true },
        ]
        if let onShortcut {
            lines.append(.action(shortcutLabel.map { Loc.t("Tastenkürzel ändern (\($0)) …", "Change Shortcut (\($0)) …") } ?? Loc.t("Tastenkürzel zuweisen …", "Assign Shortcut …"), "keyboard", onShortcut))
        }
        lines += styleLines() + [.separator] + folderLines
        if inFolder { lines.append(.action(Loc.t("Aus Ordner nehmen", "Take Out of Folder"), "arrow.up.right.square") { onMoveTo(nil) }) }
        return lines + categoryLines + [
            .submenu(Loc.t("Mehr", "More"), "ellipsis.circle", moreLines),
            .separator,
            .action(Loc.t("Entfernen", "Remove"), "trash", destructive: true, onRemove),
        ]
    }

    /// Rarely needed: what applies to more than this entry, and going back to the original.
    private var moreLines: [MenuLine] {
        var lines = rules.map { rule in MenuLine.ruleColor(rule, current: ruleColor(rule)) { onRuleColor(rule, $0) } } + [.separator]
        if entry.displayName != nil { lines.append(.action(Loc.t("Originalnamen verwenden", "Use Original Name"), "arrow.uturn.backward") { onName(nil) }) }
        if ownColor != nil { lines.append(.action(Loc.t("Farbe zurücksetzen (Regel)", "Reset Color (use rule)"), "paintbrush") { onColor(nil) }) }
        lines.append(.action(Loc.t("Stream-Deck-Link kopieren", "Copy Stream Deck Link"), "link") { StreamDeckLink.copy(.insert(name: entry.title), token: streamDeckToken) })
        return lines
    }

    private var folderLines: [MenuLine] {
        folders.isEmpty ? [] : [.submenu(Loc.t("In Ordner verschieben", "Move to Folder"), "folder", folders.map { id, title in .action(title, "folder") { onMoveTo(id) } })]
    }

    private var categoryLines: [MenuLine] { MenuLine.moveToCategory(categories, onMoveToCategory) }

    private var subtitle: String? {
        if entry.isFolder { return Loc.t("Ordner", "Folder") }
        if entry.action != nil { return Loc.t("Live-Aktion", "Live action") }
        if let track = entry.track {
            guard available else { return Loc.t("Ein Plugin fehlt in Live", "A plugin is missing in Live") }
            return ([track.kind.label] + (entry.chain ?? []).map(\.name)).joined(separator: " → ")
        }
        if let steps = entry.chain {
            guard available else { return Loc.t("Ein Schritt fehlt in Live", "A step is missing in Live") }
            return Loc.t("Kette", "Chain") + " · " + steps.map(\.name).joined(separator: " → ")
        }
        guard available else { return Loc.t("Nicht mehr in Live gefunden", "No longer found in Live") }
        let path = entry.path.joined(separator: " / ")
        return entry.displayName == nil ? path : "\(entry.name) · \(path)"
    }

}

/// A separator line in the settings: click to select, drag to move, double-click or right-click to name it.
struct SeparatorRow: View {
    let title: String
    let isSelected: Bool
    let selectionCount: Int
    let onSelect: () -> Void
    let onName: (String) -> Void
    let onRemove: () -> Void
    let categories: [(UUID, String)]
    let onMoveToCategory: (UUID) -> Void
    let spot: () -> DropSpot?
    @ObservedObject var drop: DropState
    @State private var renaming = false
    @State private var hovered = false

    var body: some View {
        SeparatorLine(title: title)
            .opacity(renaming ? 0 : 1)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.accent.opacity(isSelected ? 0.28 : (hovered ? 0.1 : 0))))
            .contentShape(Rectangle())
            .overlay {
                if renaming {
                    InlineNameField(initial: title, allowsEmpty: true, onCommit: { renaming = false; onName($0) }, onCancel: { renaming = false })
                }
            }
            .overlay(alignment: spot() == .after ? .bottom : .top) {
                if let s = spot() { Rectangle().fill(Color.accent).frame(height: 3).offset(y: s == .after ? 4 : -4) }
            }
            .onHover { hovered = $0 }
            .onTapGesture(count: 2) { renaming = true }
            .simultaneousGesture(TapGesture().onEnded { onSelect() })
            .help(Loc.t("Trennlinie: ziehen verschiebt, Doppelklick gibt ihr einen Namen", "Separator line: drag to move, double-click to name it"))
            .rowMenu {
                var lines: [MenuLine] = []
                if selectionCount == 1 {
                    lines.append(.action(title.isEmpty ? Loc.t("Name geben …", "Name …") : Loc.t("Umbenennen …", "Rename …"), "pencil") { renaming = true })
                    if !title.isEmpty { lines.append(.action(Loc.t("Name entfernen", "Remove Name"), "arrow.uturn.backward") { onName("") }) }
                }
                return lines + MenuLine.moveToCategory(categories, onMoveToCategory)
                    + [.separator, .action(selectionCount > 1 ? Loc.t("Alle entfernen", "Remove All") : Loc.t("Entfernen", "Remove"), "trash", destructive: true, onRemove)]
            }
    }
}

/// Built-in icons and the user's own (Settings → icon picker): search, import files / a folder / a .zip icon pack
/// with the buttons on top, or drop them onto the picker. Right-click an own icon to remove it.
struct IconPicker: View {
    let selected: String
    let onPick: (String) -> Void
    @ObservedObject private var userIcons = UserIcons.shared
    @State private var query = ""
    @State private var dropping = false

    private var builtIn: [IconDef] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return IconCatalog.all }
        return IconCatalog.all.filter { $0.label.localizedCaseInsensitiveContains(q) || $0.id.localizedCaseInsensitiveContains(q) }
    }

    private var own: [String] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? userIcons.ids : userIcons.ids.filter { UserIcons.label($0).localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundColor(DS.textTertiary)
                    TextField(Loc.t("Icon suchen", "Search icons"), text: $query).textFieldStyle(.plain)
                }
                .padding(.horizontal, 8).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.rowBackground))
                Button { importIcons() } label: { Label(Loc.t("Icons hinzufügen …", "Add icons …"), systemImage: "plus") }
                    .help(Loc.t("PNG- oder SVG-Dateien, einen Ordner oder ein Icon-Pack (.zip) importieren. Du kannst sie auch hierher ziehen.",
                                "Import PNG or SVG files, a folder or an icon pack (.zip). You can also drop them here."))
                Button { NSWorkspace.shared.open(UserIcons.folder) } label: { Image(systemName: "folder") }
                    .help(Loc.t("Ordner mit deinen Icons öffnen", "Open the folder with your icons"))
                    .disabled(userIcons.ids.isEmpty)
            }
            .controlSize(.small)
            .padding(10)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !own.isEmpty {
                        SectionLabel(text: Loc.t("Eigene Icons", "Your icons"))
                        grid(own.map { ($0, UserIcons.label($0)) }, removable: true)
                    }
                    if !userIcons.ids.isEmpty || !query.isEmpty { SectionLabel(text: Loc.t("Mitgeliefert", "Built in")) }
                    grid(builtIn.map { ($0.id, $0.label) }, removable: false)
                    if own.isEmpty && builtIn.isEmpty {
                        Text(Loc.t("Kein Icon gefunden", "No icon found")).font(DS.Font.caption).foregroundColor(DS.textTertiary)
                    }
                }
                .padding([.horizontal, .bottom], 10)
            }
        }
        .frame(width: 520, height: 440)
        .background(Color.panelBackground)
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accent, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .background(Color.accent.opacity(0.06)).padding(4)
                    .overlay(Text(Loc.t("Loslassen zum Importieren", "Drop to import")).font(DS.Font.bodyStrong).foregroundColor(.accent))
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            Task { @MainActor in
                var urls: [URL] = []
                for p in providers {
                    if let data = try? await p.loadItem(forTypeIdentifier: "public.file-url") as? Data,
                       let url = URL(dataRepresentation: data, relativeTo: nil) { urls.append(url) }
                }
                let added = userIcons.importItems(urls)
                if added.count == 1 { onPick(added[0]) }
            }
            return true
        }
        .themedColorScheme()
    }

    private func grid(_ icons: [(id: String, label: String)], removable: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(74), spacing: 6), count: 6), spacing: 6) {
            ForEach(icons, id: \.id) { icon in
                Button { onPick(icon.id) } label: {
                    VStack(spacing: 5) {
                        Image.icon(IconCatalog.symbolName(for: icon.id), size: 20).font(.system(size: 18))
                        Text(icon.label).font(DS.Font.caption).lineLimit(1)
                    }
                    .frame(width: 74, height: 54)
                    .background(icon.id == selected ? Color.rowHighlight : Color.rowBackground)
                    .overlay(alignment: .bottom) {
                        if icon.id == selected { Rectangle().fill(Color.accent).frame(height: 2) }
                    }
                    .cornerRadius(5)
                    .foregroundColor(DS.textPrimary)
                }
                .buttonStyle(.plain)
                .help(icon.label)
                .contextMenu {
                    if removable {
                        Button(Loc.t("Icon entfernen", "Remove icon"), role: .destructive) { userIcons.remove(icon.id) }
                    }
                }
            }
        }
    }

    private func importIcons() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = (UserIcons.fileTypes + ["zip"]).compactMap { UTType(filenameExtension: $0) }
        panel.message = Loc.t("PNG- oder SVG-Icons, einen Ordner oder ein Icon-Pack (.zip) wählen",
                              "Choose PNG or SVG icons, a folder or an icon pack (.zip)")
        guard panel.runModal() == .OK else { return }
        let added = userIcons.importItems(panel.urls)
        if added.count == 1 { onPick(added[0]) }
    }
}
