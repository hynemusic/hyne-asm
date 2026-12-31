import SwiftUI
import HMLauncherCore

/// Sheet to build or edit a chain: a name and an ordered list of plugins, devices, racks or own presets that are
/// inserted one after the other.
struct ChainBuilderSheet: View {
    let items: [PluginItem]
    let initialName: String
    let initialSteps: [PluginItem]
    /// The plugin's own ticks: they apply in every chain.
    let ownStyle: (PluginItem) -> InsertStyle
    /// Reads the track selected in Live into a template; nil when it couldn't (the user has been told why).
    var onRead: (() async -> TrackReading?)?
    let onSave: (String, ChainDraft, TrackTemplate?) -> Void
    let onCancel: () -> Void
    /// Nil: a plain chain.
    @State private var track: TrackTemplate?
    /// Devices on the track that aren't in the plugin list.
    @State private var missing: [String] = []
    @State private var reading = false
    @State private var name: String
    @State private var draft: ChainDraft
    @State private var picking = false

    init(items: [PluginItem], name: String = "", steps: [PluginItem] = [], styles: [InsertStyle] = [],
         track: TrackTemplate? = nil, reading: TrackReading? = nil, onRead: (() async -> TrackReading?)? = nil,
         ownStyle: @escaping (PluginItem) -> InsertStyle, onSave: @escaping (String, ChainDraft, TrackTemplate?) -> Void, onCancel: @escaping () -> Void) {
        self.items = items
        initialName = name
        initialSteps = steps
        self.ownStyle = ownStyle
        self.onSave = onSave
        self.onCancel = onCancel
        self.onRead = onRead
        let found = reading?.steps(in: items)
        _name = State(initialValue: reading?.name ?? name)
        _track = State(initialValue: reading?.template ?? track)
        _missing = State(initialValue: found?.missing ?? [])
        _draft = State(initialValue: ChainDraft(steps: found?.steps ?? steps, styles: styles))
    }

    private var steps: [PluginItem] { draft.steps }

    private var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && (track != nil || !steps.isEmpty) }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(heading)
                    .font(DS.Font.title).foregroundColor(DS.textPrimary)
                Text(track == nil ? Loc.t("Eine Taste fügt diese Einträge der Reihe nach ein.", "One key inserts these items in order.")
                     : Loc.t("Ein Klick legt eine Spur mit diesem Namen, dieser Farbe und diesen Plugins an.", "One click creates a track with this name, color and these plugins."))
                    .font(DS.Font.secondary).foregroundColor(DS.textTertiary)
            }
            HStack {
                TextField(track == nil ? Loc.t("Name, z. B. „Vocal Basic“", "Name, e.g. “Vocal Basic”") : Loc.t("Name der Spur, z. B. „Vocal“", "Name of the track, e.g. “Vocal”"), text: $name)
                    .textFieldStyle(.roundedBorder)
                if track != nil, let onRead {
                    Button(Loc.t("Ausgewählte Spur lesen", "Read Selected Track")) {
                        reading = true
                        Task { if let r = await onRead() { take(r) }; reading = false }
                    }
                    .disabled(reading)
                    .help(Loc.t("Übernimmt Name, Farbe, Sends und Plugins der Spur, die in Live ausgewählt ist.", "Takes name, color, sends and plugins of the track selected in Live."))
                }
            }
            if let track { TrackTemplateFields(track: Binding(get: { self.track ?? track }, set: { self.track = $0 })) }
            if !missing.isEmpty {
                SettingsWarning(Loc.t("Nicht in deiner Plugin-Liste gefunden: ", "Not found in your plugin list: ") + missing.joined(separator: ", "))
            }
            VStack(spacing: 0) {
                if steps.isEmpty {
                    Text(track == nil ? Loc.t("Noch keine Schritte", "No steps yet") : Loc.t("Keine Plugins: nur eine leere Spur", "No plugins: just an empty track"))
                        .font(DS.Font.body).foregroundColor(DS.textTertiary)
                        .frame(maxWidth: .infinity, minHeight: 90)
                }
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    if i > 0 { Rectangle().fill(DS.hairline).frame(height: 1).padding(.leading, 44) }
                    stepRow(i, step)
                }
            }
            .plate(lit: false, radius: DS.Radius.l, filled: true)
            Button { picking = true } label: { Label(track == nil ? Loc.t("Schritt hinzufügen …", "Add Step …") : Loc.t("Plugin hinzufügen …", "Add Plugin …"), systemImage: "plus") }
                .popover(isPresented: $picking, arrowEdge: .bottom) {
                    ItemPicker(items: items, title: Loc.t("Schritt hinzufügen", "Add step")) { item in
                        draft.append(item)
                        picking = false
                    }
                }
            if track != nil {
                SettingsCaption(Loc.t("Live verrät nur die Namen der Geräte, nicht ihre Einstellungen. Für einen fertigen Sound sicher das Rack in Live und nimm es hier als Plugin.",
                                      "Live only tells the names of the devices, not their settings. For a finished sound, save the rack in Live and add it here as a plugin."))
            }
            HStack {
                Spacer()
                Button(Loc.t("Abbrechen", "Cancel"), action: onCancel).keyboardShortcut(.cancelAction)
                Button(Loc.t("Sichern", "Save")) { onSave(name.trimmingCharacters(in: .whitespaces), draft, cleanTrack) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent).tint(.brandBlue)
                    .disabled(!canSave)
            }
        }
        .padding(DS.Space.xl)
        .frame(width: 500)
        .background(DS.canvas)
        .themedColorScheme()
    }

    private var heading: String {
        let isNew = initialName.isEmpty
        if track != nil { return isNew ? Loc.t("Neue Spur-Vorlage", "New Track Template") : Loc.t("Spur-Vorlage bearbeiten", "Edit Track Template") }
        return isNew ? Loc.t("Neue Kette", "New Chain") : Loc.t("Kette bearbeiten", "Edit Chain")
    }

    /// Without sends that have no name.
    private var cleanTrack: TrackTemplate? {
        guard var t = track else { return nil }
        t.sends = t.kind == .return ? [] : t.sends.map { TrackSend(name: $0.name.trimmingCharacters(in: .whitespaces), level: $0.level) }.filter { !$0.name.isEmpty }
        return t
    }

    private func take(_ r: TrackReading) {
        let found = r.steps(in: items)
        name = r.name
        track = r.template
        draft = ChainDraft(steps: found.steps)
        missing = found.missing
    }

    private func stepRow(_ i: Int, _ step: PluginItem) -> some View {
        HStack(spacing: DS.Space.m) {
            Text("\(i + 1)").font(DS.Font.keycap).foregroundColor(DS.textSecondary)
                .frame(width: 20, height: 20)
                .background(RoundedRectangle(cornerRadius: 5).fill(DS.raised))
            Image(systemName: IconCatalog.symbolName(for: IconGuesser.guess(step)))
                .font(.system(size: 12)).foregroundColor(DS.textSecondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(step.name).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary).lineLimit(1)
                Text(PluginGrouping.formatLabel(step)).font(DS.Font.caption).foregroundColor(DS.textTertiary)
            }
            Spacer()
            ChainStepTicks(style: $draft.styles[safe: i], own: ownStyle(step), hasWindow: step.source == .plugins)
            IconButton(symbol: "chevron.up", help: Loc.t("Nach oben", "Move up")) { draft.move(i, by: -1) }.disabled(i == 0)
            IconButton(symbol: "chevron.down", help: Loc.t("Nach unten", "Move down")) { draft.move(i, by: 1) }.disabled(i == steps.count - 1)
            IconButton(symbol: "xmark", help: Loc.t("Entfernen", "Remove")) { draft.remove(i) }
        }
        .padding(.horizontal, DS.Space.m)
        .frame(height: 46)
    }
}

private extension Array where Element == InsertStyle {
    /// SwiftUI still asks for a removed row's tick once.
    subscript(safe i: Int) -> InsertStyle {
        get { indices.contains(i) ? self[i] : InsertStyle() }
        set { if indices.contains(i) { self[i] = newValue } }
    }
}

/// Value editor for actions that need one (tempo, time signature) before they become an entry.
struct LiveActionValueEditor: View {
    let kind: LiveActionKind
    /// Editing an existing entry: starts from its values and the button says "Save".
    var initial: LiveAction? = nil
    let onAdd: (LiveAction) -> Void
    @State private var bpm: Double = 120
    @State private var numerator = 4
    @State private var denominator = 4
    @FocusState private var bpmFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text(kind.title).font(DS.Font.columnTitle).foregroundColor(DS.textPrimary)
            if kind == .setTempo {
                HStack {
                    TextField("BPM", value: $bpm, format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.roundedBorder).frame(width: 80)
                        .focused($bpmFocused)
                    Stepper("", value: $bpm, in: 20...999, step: 1).labelsHidden()
                    Text("BPM").font(DS.Font.secondary).foregroundColor(DS.textTertiary)
                }
            } else {
                HStack {
                    Picker("", selection: $numerator) { ForEach(1...16, id: \.self) { Text("\($0)").tag($0) } }
                        .labelsHidden().frame(width: 64)
                    Text("/").foregroundColor(DS.textTertiary)
                    Picker("", selection: $denominator) { ForEach([1, 2, 4, 8, 16], id: \.self) { Text("\($0)").tag($0) } }
                        .labelsHidden().frame(width: 64)
                }
            }
            Button(initial == nil ? Loc.t("Hinzufügen", "Add") : Loc.t("Sichern", "Save")) {
                onAdd(kind == .setTempo ? LiveAction(kind: kind, value: min(max(bpm, 20), 999))
                                        : LiveAction(kind: kind, value: Double(numerator), value2: denominator))
            }
            .buttonStyle(.borderedProminent).tint(.brandBlue).keyboardShortcut(.defaultAction)
        }
        .padding(DS.Space.l)
        .frame(width: 240)
        .onAppear {
            if let initial {
                bpm = initial.value ?? bpm
                numerator = Int(initial.value ?? 4)
                denominator = initial.value2 ?? 4
            }
            bpmFocused = kind == .setTempo
        }
    }
}

/// "Live Actions" folder in the settings browser: Live commands that can go into the panel like plugins.
struct LiveActionsGroup: View {
    let search: String
    let categoryName: String
    @Binding var open: Bool
    /// Browser selection ids ("a:<kind>" for actions), shared with plugins and folders.
    let selected: Set<String>
    /// A click on a row: ⇧/⌘ extend the selection, a plain click selects just it.
    let onClick: (String) -> Void
    let onAdd: (LiveAction) -> Void
    /// Dragging carries the whole selection when the row is part of it.
    let dragPayload: (String) -> NSItemProvider
    let dragCount: (String) -> Int
    /// "Add N selected to …" when the row belongs to a larger selection.
    let onAddSelection: (String) -> Void
    @State private var editing: LiveActionKind?

    static func kinds(matching search: String) -> [LiveActionKind] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? LiveActionKind.allCases : LiveActionKind.allCases.filter { SearchMatcher.score($0.title, q) != nil }
    }

    static func id(_ kind: LiveActionKind) -> String { "a:" + kind.rawValue }

    /// Row ids in drawing order, for ⇧-click ranges.
    static func order(search: String, open: Bool) -> [String] {
        let isOpen = open || !search.trimmingCharacters(in: .whitespaces).isEmpty
        return isOpen ? kinds(matching: search).map(id) : []
    }

    private var kinds: [LiveActionKind] { Self.kinds(matching: search) }

    var body: some View {
        if !kinds.isEmpty {
            VStack(alignment: .leading, spacing: 1) {
                Button { open.toggle() } label: {
                    HStack(spacing: DS.Space.s) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .bold))
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                            .foregroundColor(DS.textTertiary).frame(width: 10)
                        Image(systemName: "bolt.horizontal").font(.system(size: 12))
                            .foregroundColor(isOpen ? .accent : DS.textSecondary).frame(width: 16)
                        Text(Loc.t("Live-Aktionen", "Live Actions")).font(DS.Font.body).foregroundColor(DS.textPrimary)
                        Spacer(minLength: DS.Space.s)
                        Text("\(kinds.count)").font(DS.Font.caption.monospacedDigit()).foregroundColor(DS.textTertiary)
                    }
                    .padding(.horizontal, DS.Space.s)
                    .frame(height: 28)
                    .contentShape(Rectangle())
                    .modifier(HoverHighlight())
                }
                .buttonStyle(.plain)
                if isOpen {
                    ForEach(kinds, id: \.self) { kind in row(kind) }
                }
            }
        }
    }

    private var isOpen: Bool { open || !search.trimmingCharacters(in: .whitespaces).isEmpty }

    private func row(_ kind: LiveActionKind) -> some View {
        let id = Self.id(kind)
        let isSelected = selected.contains(id)
        return HStack(spacing: DS.Space.s) {
            Image(systemName: IconCatalog.symbolName(for: kind.iconID)).font(.system(size: 11)).foregroundColor(DS.textTertiary).frame(width: 14)
            Text(kind.title).font(DS.Font.body).foregroundColor(DS.textSecondary).lineLimit(1)
            if kind.takesValue {
                Text(kind == .setTempo ? "BPM" : "4/4").font(DS.Font.badge).foregroundColor(DS.textTertiary)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(DS.hairline))
            }
            Spacer()
        }
        .padding(.leading, 26).padding(.trailing, DS.Space.s)
        .frame(height: 26)
        .plate(lit: isSelected, radius: DS.Radius.s)
        .contentShape(Rectangle())
        .modifier(HoverHighlight())
        .onTapGesture(count: 2) { add(kind) }
        .simultaneousGesture(TapGesture().onEnded { onClick(id) })
        .onDrag { dragPayload(id) } preview: { DragCountBadge(count: dragCount(id)) }
        .rowMenu {
            (isSelected && selected.count > 1
                ? [.action(Loc.t("\(selected.count) ausgewählte zu „\(categoryName)“ hinzufügen", "Add \(selected.count) Selected to “\(categoryName)”"), "plus") { onAddSelection(id) }, .separator] : [])
                + [.action(Loc.t("Zu „\(categoryName)“ hinzufügen …", "Add to “\(categoryName)” …"), "plus") { add(kind) }]
        }
        .popover(isPresented: Binding(get: { editing == kind }, set: { if !$0 { editing = nil } }), arrowEdge: .trailing) {
            LiveActionValueEditor(kind: kind) { action in
                onAdd(action)
                editing = nil
            }
        }
        .help(kind.takesValue ? Loc.t("Doppelklick wählt einen Wert und fügt hinzu, z. B. Tempo 120 oder 4/4. Mit ⇧ oder ⌘ mehrere wählen.",
                                      "Double-click to pick a value and add it, like Tempo 120 or 4/4. Hold ⇧ or ⌘ to pick several.")
                              : Loc.t("Doppelklick fügt hinzu · ⇧/⌘ wählt mehrere", "Double-click to add. Hold ⇧ or ⌘ to pick several."))
    }

    private func add(_ kind: LiveActionKind) {
        if kind.takesValue { editing = kind } else { onAdd(LiveAction(kind: kind)) }
    }
}

