import AppKit
import Combine
import SwiftUI
import HMLauncherCore

/// The ⌃Space search window: a rounded field in the middle of the screen, results below.
/// Like the panel it never takes focus from Live — keys arrive through the event tap.
@MainActor
final class QuickSearchWindowController {
    static let width: CGFloat = 620
    static let fieldHeight: CGFloat = 58
    static let visibleResults = 8

    private let model: AppModel
    private let panel: NSPanel
    private let viewModel = QuickSearchViewModel()
    private var outsideClickMonitor: Any?
    private var projectsWatch: AnyCancellable?
    /// No project folder yet: leads to the settings.
    var onChooseProjectFolder: (() -> Void)?

    init(model: AppModel) {
        self.model = model
        panel = QuickSearchPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: Self.fieldHeight),
                                 styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = QuickSearchHostingView(rootView: QuickSearchView(
            viewModel: viewModel, projects: model.projects,
            onInsert: { [weak self] in self?.insert($0) },
            onOpenSet: { [weak self] in self?.open($0) },
            onChooseFolder: { [weak self] in self?.chooseFolder() },
            onHover: { [weak self] in self?.viewModel.state?.highlight($0) },
            onPlaceCursor: { [weak self] in self?.viewModel.state?.placeCursor(at: $0) }))
        projectsWatch = model.projects.$index.dropFirst().sink { [weak self] index in
            guard let self, self.isVisible else { return }   // also before switching to the projects
            self.viewModel.state?.update(projects: index)
            self.layout()
        }
    }

    /// Developer aid: saves what the window shows as a PNG.
    func snapshot(to url: URL) {
        guard let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    var isVisible: Bool { panel.isVisible }

    func contains(_ point: CGPoint) -> Bool { panel.isVisible && panel.frame.contains(point) }

    /// Pressed again, a shortcut closes the window; the one for the other mode switches over.
    func toggle(_ mode: QuickSearchMode = .plugins) {
        if isVisible, mode == .plugins || viewModel.state?.mode == mode { hide() } else { show(mode) }
    }

    func show(_ mode: QuickSearchMode = .plugins) {
        hide()
        viewModel.state = QuickSearchState(search: QuickSearch(config: model.config, index: model.searchIndex,
                                                               usage: model.usage.counts),
                                           projects: model.projects.index, settings: model.config.projectSettings, mode: mode)
        if mode == .projects { model.projects.refresh() }
        layout()
        panel.orderFrontRegardless()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    func hide() {
        panel.orderOut(nil)
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m); outsideClickMonitor = nil }
    }

    /// Every key belongs to the window while it is open.
    func handle(_ key: PanelKey) -> Bool {
        guard var state = viewModel.state else { return false }
        let mode = state.mode
        let action = state.handle(key)
        viewModel.state = state
        if mode == .plugins, state.mode == .projects { model.projects.refresh() }
        switch action {
        case .none: layout()
        case .close: hide()
        case .insert(let row): insert(row)
        case .openSet(let set): open(set)
        case .chooseProjectFolder: chooseFolder()
        }
        return true
    }

    private func open(_ set: LiveSet) {
        hide()
        model.open(set)
    }

    private func chooseFolder() {
        hide()
        onChooseProjectFolder?()
    }

    private func insert(_ row: PanelRow) {
        guard row.isAvailable else { return }
        hide()
        model.insert(row)
    }

    /// Centered horizontally on the screen with the mouse, a quarter from the top; grows downwards with results.
    private func layout() {
        let count = viewModel.state.map { $0.mode == .plugins ? $0.results.count : max($0.setResults.count, 1) } ?? 0
        let list = count == 0 ? 0 : CGFloat(min(count, Self.visibleResults)) * PanelView.rowHeight + PanelView.padding * 2 + 1
        let height = Self.fieldHeight + list
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let top = visible.maxY - visible.height * 0.22
        panel.setFrame(NSRect(x: visible.midX - Self.width / 2, y: top - height, width: Self.width, height: height), display: true)
    }
}

private final class QuickSearchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class QuickSearchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class QuickSearchViewModel: ObservableObject {
    @Published var state: QuickSearchState?
}

private struct QuickSearchView: View {
    @ObservedObject var viewModel: QuickSearchViewModel
    @ObservedObject var projects: ProjectStore
    let onInsert: (PanelRow) -> Void
    let onOpenSet: (LiveSet) -> Void
    let onChooseFolder: () -> Void
    let onHover: (Int) -> Void
    let onPlaceCursor: (Int) -> Void

    var body: some View {
        let state = viewModel.state
        let typing = !(state?.query ?? "").isEmpty
        let inProjects = state?.mode == .projects
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.themed(18, .semibold))
                    .foregroundColor(typing ? .accent : DS.textTertiary)
                if inProjects {
                    Text(Loc.t("Projekte", "Projects"))
                        .font(DS.Font.caption.weight(.semibold)).foregroundColor(.accent)
                        .padding(.horizontal, 9).frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: CGFloat(6).themedRadius).fill(Color.accent.opacity(0.16)))
                }
                if let state, typing {
                    QueryText(text: state.query, cursor: state.cursor, isSelected: state.isQuerySelected, onPlaceCursor: onPlaceCursor)
                } else {
                    // Caret before the placeholder, like a real empty field.
                    HStack(spacing: 1) {
                        TextCaret(height: 26)
                        Text(inProjects ? Loc.t("Live-Sets suchen …", "Search Live sets …")
                                        : Loc.t("Plugins & Presets suchen …", "Search plugins and presets …"))
                            .font(DS.Font.field).foregroundColor(DS.textTertiary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 0)
                }
                if let hint = state?.hint { keyHint(hint, Loc.t("Projekte", "Projects")) }
                keyHint("↩", inProjects ? Loc.t("öffnen", "open") : Loc.t("einfügen", "insert"))
                keyHint("esc", Loc.t("schließen", "close"))
            }
            .padding(.horizontal, 18)
            .frame(height: QuickSearchWindowController.fieldHeight)
            if let state, inProjects {
                Rectangle().fill(Color.panelStroke).frame(height: 1)
                sets(state)
            } else if let results = state?.results, !results.isEmpty {
                Rectangle().fill(Color.panelStroke).frame(height: 1)
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: results.count > QuickSearchWindowController.visibleResults) {
                        VStack(spacing: 4) {
                            ForEach(Array(results.enumerated()), id: \.offset) { index, result in
                                row(result, index: index, highlighted: index == state?.highlighted).id(index)
                            }
                        }
                        .padding(PanelView.padding)
                    }
                    .onChange(of: state?.highlighted) { h in if let h { proxy.scrollTo(h) } }
                }
            }
        }
        .modifier(PanelChrome(radius: 16 * Palette.current.radiusScale))
        .id(Palette.theme)
    }

    @ViewBuilder private func sets(_ state: QuickSearchState) -> some View {
        if state.needsProjectFolder {
            Button(action: onChooseFolder) {
                listRow("folder.badge.plus", Loc.t("Projektordner wählen …", "Choose a project folder …"),
                        Loc.t("Einmal festlegen, dann findest du hier deine Sets.", "Set it once and your sets show up here."), highlighted: true)
            }
            .buttonStyle(.plain).padding(PanelView.padding)
        } else if state.setResults.isEmpty {
            Text(projects.isReading ? Loc.t("Ordner werden gelesen …", "Reading the folders …")
                 : state.query.isEmpty ? Loc.t("Keine Sets in deinen Projektordnern.", "No sets in your project folders.")
                 : Loc.t("Kein Set gefunden.", "No set found."))
                .font(DS.Font.body).foregroundColor(DS.textTertiary)
                .frame(maxWidth: .infinity, minHeight: PanelView.rowHeight).padding(PanelView.padding)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: state.setResults.count > QuickSearchWindowController.visibleResults) {
                    VStack(spacing: 4) {
                        ForEach(Array(state.setResults.enumerated()), id: \.offset) { index, set in
                            Button { onOpenSet(set) } label: {
                                listRow("music.note", set.name, place(set, withPath: state.needsPath(set)), highlighted: index == state.highlighted)
                            }
                            .buttonStyle(.plain)
                            .onHover { if $0 { onHover(index) } }
                            .id(index)
                        }
                    }
                    .padding(PanelView.padding)
                }
                .onChange(of: state.highlighted) { proxy.scrollTo($0) }
            }
        }
    }

    private func listRow(_ symbol: String, _ title: String, _ subtitle: String, highlighted: Bool) -> some View {
        LauncherListRow(number: nil, symbol: symbol, title: title, height: PanelView.rowHeight - 4, active: highlighted,
                        subtitle: subtitle, showsNumber: false) {
            if highlighted { enterKey }
        }
    }

    /// "Summer Project · Yesterday"; sets with the same name show their folder instead.
    private func place(_ set: LiveSet, withPath: Bool) -> String {
        let dates = DateFormatter()
        dates.locale = Locale(identifier: Loc.language == .de ? "de" : "en")
        dates.dateStyle = .medium
        dates.doesRelativeDateFormatting = true
        let folder = withPath ? ((set.path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath : set.project
        return dates.string(from: set.changed) + " · " + folder
    }

    private var enterKey: some View {
        Text("↩")
            .font(DS.Font.keycap).foregroundColor(Palette.current.onLitPad)
            .frame(width: 22, height: 20)
            .background(RoundedRectangle(cornerRadius: CGFloat(5).themedRadius).fill(Palette.current.onLitPad.opacity(0.15)))
    }

    private func keyHint(_ key: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Text(key)
                .font(DS.Font.keycap).kerning(key.contains("␣") ? 2 : 0)
                .foregroundColor(DS.textSecondary)
                .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 18)
                .background(RoundedRectangle(cornerRadius: CGFloat(5).themedRadius).fill(Color.ink.opacity(0.07)))
            Text(text).font(DS.Font.caption).foregroundColor(DS.textTertiary)
        }
        .fixedSize()
    }

    private func row(_ result: QuickResult, index: Int, highlighted: Bool) -> some View {
        let r = result.row
        return Button { onInsert(r) } label: {
            // Same rows as the panel's list: dark plate, icon in the label color, short glowing stripe, lit when chosen.
            LauncherListRow(number: nil, symbol: IconCatalog.symbolName(for: r.iconID), title: r.title,
                            height: PanelView.rowHeight - 4,
                            active: highlighted, available: r.isAvailable, color: Color(label: r.colorID),
                            subtitle: result.place ?? PluginGrouping.placeLabel(
                                PluginItem(uri: r.uri, name: r.name, source: r.source, path: r.path)),
                            showsNumber: false) {
                if r.isNew { NewBadge() }
                if highlighted { enterKey }
            }
        }
        .buttonStyle(.plain)
        .onHover { if $0 { onHover(index) } }
    }
}

/// The typed query with the text cursor in it; a click places the cursor. Text wider than the field slides so the
/// cursor stays in view.
private struct QueryText: View {
    let text: String
    let cursor: Int
    let isSelected: Bool
    let onPlaceCursor: (Int) -> Void

    private static func width(_ s: some StringProtocol) -> CGFloat {
        NSAttributedString(string: String(s), attributes: [.font: DS.Font.fieldNS]).size().width
    }

    /// The gap between two characters closest to `x`.
    private func position(at x: CGFloat) -> Int {
        (0...text.count).min { abs(Self.width(text.prefix($0)) - x) < abs(Self.width(text.prefix($1)) - x) } ?? 0
    }

    var body: some View {
        GeometryReader { g in
            let caret = Self.width(text.prefix(cursor))
            let shift = max(0, caret + 4 - g.size.width)
            ZStack(alignment: .leading) {
                Text(text).font(DS.Font.field).foregroundColor(DS.textPrimary).lineLimit(1).fixedSize()
                    .modifier(SelectedText(isSelected: isSelected))
                if !isSelected {
                    TextCaret(height: 26).id("\(cursor)|\(text)")   // starts lit after every key
                        .offset(x: caret - 1)
                }
            }
            .offset(x: -shift)
            .frame(width: g.size.width, height: g.size.height, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { onPlaceCursor(position(at: $0.location.x + shift)) })
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}
