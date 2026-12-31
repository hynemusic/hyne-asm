import AppKit
import SwiftUI
import HMLauncherCore

@MainActor
final class PanelViewModel: ObservableObject {
    @Published var state: PanelState
    @Published var hovered: Int?
    /// Grid or list, its page size and where the categories sit (Settings → Appearance).
    @Published var style = PanelStyle.grid
    @Published var pageLayout = PanelPage(columns: 3, rows: 3, columnMajor: false)
    @Published var placement = CategoryPlacement.top
    /// A list is only as tall as its entries need ("per column" is the most it shows), see `PanelPage.shown(for:)`.
    /// Entries of the largest category the panel can show, set when it opens. The list keeps that height while it is
    /// open, so switching to a shorter category doesn't resize (and near the screen edge move) the panel under the
    /// mouse; only search hits beyond it make it grow.
    var stableCount = 0
    /// The categories with separator lines, as they are when the panel opens: the lines' height is kept the same way.
    var stableShapes: [[Bool]] = []
    private var shownPage: PanelPage { pageLayout.shown(for: max(state.entryCount, stableCount)) }
    /// Where the rows sit; separator lines break up the pages.
    var layout: PanelLayout { PanelLayout(separators: state.rows.map(\.isSeparator), page: shownPage) }
    var metrics: PageMetrics {
        var m = PageMetrics(style: style, page: shownPage, size: size)
        let shapes = stableShapes + (state.rows.contains(where: \.isSeparator) ? [state.rows.map(\.isSeparator)] : [])
        m.minHeight = shapes.map { m.height(of: PanelLayout(separators: $0, page: m.page)) }.max() ?? 0
        return m
    }
    /// The frame around the entries: tighter for a scrolling list and for compact rows.
    var chrome: PanelFrame { PanelFrame.make(scrolls: scrolls, compact: style == .list && size.isCompact) }
    /// The page of 9 on show, and which way the last turn went (for the slide).
    @Published var page = 0
    var forward = true
    /// Column width and entry height (resize grip).
    @Published var size = PanelSize.default
    /// ⇧ held: inserting keeps the panel open (pinned mode).
    @Published var pinned = false
    /// An entry being dragged to a new place: its index and the slot it would land in.
    @Published var drag: (from: Int, to: Int)?
    /// Favorites gets a star in the tab bar.
    var favoritesID: UUID?
    /// Each category's own icon and colour label (Settings → right-click a category).
    var categoryStyles: [UUID: (icon: String?, color: String?)] = [:]
    /// More entries than a page: pages stacked in one list that scrolls (Settings → Appearance).
    @Published var scrolls = false
    /// How far the stacked pages are scrolled (for the folder side list's position).
    var scrollOffset: CGFloat = 0
    init(state: PanelState) { self.state = state }
    func isFavorites(_ id: UUID) -> Bool { id == favoritesID }

    var pageCount: Int { layout.pageCount }

    /// Slides to `page` (in from the right when moving forward); no slide with Reduce Motion.
    func turn(to page: Int) {
        let target = min(max(page, 0), pageCount - 1)
        guard target != self.page else { return }
        forward = target > self.page
        hovered = nil
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeOut(duration: 0.14)) {
            self.page = target
        }
    }

    // Scroll wheel and two-finger trackpad swipes over the panel turn pages: one page per gesture (trackpad)
    // or per few wheel notches, whichever axis moves more.
    private var scrollSum: CGFloat = 0
    private var scrollTurned = false
    private var lastWheelTurn = Date.distantPast

    func scroll(_ event: ScrollSample) {
        let trackpad = event.precise
        if trackpad && event.began { scrollSum = 0; scrollTurned = false }
        if trackpad && event.ended { scrollSum = 0; scrollTurned = false; return }
        if event.momentum { return }   // the coast after a swipe is not a second swipe
        let dx = -event.dx, dy = -event.dy
        scrollSum += abs(dx) > abs(dy) ? dx : dy
        let threshold: CGFloat = trackpad ? 40 : 3
        guard abs(scrollSum) >= threshold else { return }
        if trackpad {
            guard !scrollTurned else { return }
            scrollTurned = true
        } else {
            guard Date().timeIntervalSince(lastWheelTurn) > 0.12 else { return }
            lastWheelTurn = Date()
        }
        turn(to: page + (scrollSum > 0 ? 1 : -1))
        scrollSum = 0
    }
}

/// What the page turning needs from a scroll event (plain values, safe to hand across isolation).
struct ScrollSample: Sendable {
    let dx: CGFloat, dy: CGFloat
    let precise: Bool
    let began: Bool, ended: Bool, momentum: Bool

    init(_ e: NSEvent) {
        dx = e.scrollingDeltaX; dy = e.scrollingDeltaY
        precise = e.hasPreciseScrollingDeltas
        began = e.phase == .began || e.phase == .mayBegin
        ended = e.phase == .ended || e.phase == .cancelled
        momentum = !e.momentumPhase.isEmpty
    }
}

private final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Floating, non-activating panel: Live stays the active app; keys arrive via the event tap.
@MainActor
final class PanelWindowController {
    static var width: CGFloat { PanelView.width }
    private let model: AppModel
    private let panel: LauncherPanel
    private let viewModel: PanelViewModel
    private var outsideClickMonitor: Any?
    private var lastTab = 0
    private var topLeft = CGPoint.zero
    private let flyout = FolderFlyout()
    private var flyoutFolder: UUID?

    init(model: AppModel) {
        self.model = model
        viewModel = PanelViewModel(state: PanelState(config: model.config, index: SearchIndex(items: [], config: model.config)))
        panel = LauncherPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 200),
                              styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = PanelView(viewModel: viewModel,
                             onInsert: { [weak self] in self?.insert($0) },
                             onCloseFolder: { [weak self] in self?.closeFolder() },
                             onHoverRow: { [weak self] in self?.hovered($0) },
                             onSelectTab: { [weak self] in self?.selectTab($0) },
                             isFavorite: { [weak self] in self?.isFavorite($0) ?? false },
                             onToggleFavorite: { [weak self] in self?.toggleFavorite($0) },
                             alternatives: { [weak self] row in self?.model.searchIndex.alternatives(forKey: row.usageKey) ?? [] },
                             onInsertVersion: { [weak self] row, version in
                                 if !NSEvent.modifierFlags.contains(.shift) { self?.hide() }
                                 self?.model.insert(uri: version.uri, usageKey: row.usageKey, place: row.placeStyle)
                             },
                             onReorder: { [weak self] in self?.reorder(from: $0, to: $1) },
                             onResize: { [weak self] in self?.resize(active: $0) },
                             onOpenSettings: { [weak self] in self?.hide(); self?.onOpenSettings?() })
        panel.contentView = FirstMouseHostingView(rootView: view)
    }

    /// Developer aid: saves what the window shows as a PNG.
    func snapshot(to url: URL) {
        guard let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    var isVisible: Bool { panel.isVisible }

    func contains(_ point: CGPoint) -> Bool {
        (panel.isVisible && panel.frame.contains(point)) || flyout.contains(point)
    }

    func show(at point: CGPoint) {
        viewModel.state = PanelState(config: model.config, index: model.searchIndex,
                                     selectedTab: model.config.categoryIndex(for: model.trackType) ?? lastTab, usage: model.usage.counts)
        viewModel.favoritesID = model.config.favoritesID
        viewModel.categoryStyles = Dictionary(uniqueKeysWithValues: model.config.categories.map { ($0.id, (icon: $0.iconID, color: $0.colorID)) })
        viewModel.scrolls = model.config.panelOverflow == .scroll
        viewModel.scrollOffset = 0
        let shownCategories = model.config.categoryPlacement == .hidden ? model.config.categories.filter(\.isFavorites) : model.config.categories
        viewModel.stableCount = shownCategories.map { $0.entries.filter { !$0.isSeparator }.count }.max() ?? 0
        viewModel.stableShapes = shownCategories.map { $0.entries.map(\.isSeparator) }.filter { $0.contains(true) }
        viewModel.hovered = nil
        viewModel.drag = nil
        viewModel.page = 0
        viewModel.style = model.config.panelStyle
        viewModel.pageLayout = model.config.panelPage
        viewModel.placement = model.config.categoryPlacement
        // Developer aids: HM_PANEL_STYLE=list, HM_PANEL_GRID=4x2, HM_PANEL_PLACEMENT=left preview without
        // changing the config.
        if let style = Dev.env("HM_PANEL_STYLE").flatMap(PanelStyle.init(rawValue:)) {
            viewModel.style = style
            viewModel.pageLayout = PanelPage(style: style, grid: model.config.panelGrid, list: model.config.panelList)
        }
        if let g = Dev.env("HM_PANEL_GRID")?.split(separator: "x").compactMap({ Int($0) }), g.count == 2 {
            viewModel.pageLayout = PanelPage(columns: g[0], rows: g[1], columnMajor: viewModel.style == .list)
        }
        if let p = Dev.env("HM_PANEL_PLACEMENT").flatMap(CategoryPlacement.init(rawValue:)) { viewModel.placement = p }
        if !model.panelOpened { model.panelOpened = true }
        viewModel.size = model.config.panelSize
        if let dev = Dev.env("HM_PANEL_SIZE")?.split(separator: ",").compactMap({ Double($0) }), dev.count == 2 {
            viewModel.size = PanelSize(columnWidth: dev[0], itemHeight: dev[1]) // developer aid
        }
        topLeft = point
        fitRowsToScreen()
        layout()
        panel.orderFrontRegardless()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                // Pinned: clicks in Live (another track, a device) keep the panel open.
                guard let self, !NSEvent.modifierFlags.contains(.shift) else { return }
                self.hide()
            }
        }
        viewModel.pinned = NSEvent.modifierFlags.contains(.shift)
        let flags: (NSEvent) -> Void = { [weak self] event in
            MainActor.assumeIsolated { self?.viewModel.pinned = event.modifierFlags.contains(.shift) }
        }
        flagsMonitors = [NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: flags),
                         NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { flags($0); return $0 },
                         NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                             let sample = ScrollSample(event)
                             let windowNumber = event.windowNumber
                             let handled = MainActor.assumeIsolated { () -> Bool in
                                 // The scrolling list scrolls itself; pages turn here.
                                 guard let self, windowNumber == self.panel.windowNumber, !self.viewModel.scrolls else { return false }
                                 self.viewModel.scroll(sample)
                                 return true
                             }
                             return handled ? nil : event
                         }].compactMap { $0 }
    }

    /// The gear in the panel's top-right corner.
    var onOpenSettings: (() -> Void)?

    // MARK: Resize grip

    private var resizeStart: (mouse: CGPoint, size: PanelSize, columns: Int, rows: Int)?

    /// Width per column follows the horizontal move, entry height the vertical one; saved when let go.
    private func resize(active: Bool) {
        guard active else {
            if resizeStart != nil { model.config.panelSize = viewModel.size }
            resizeStart = nil
            return
        }
        let mouse = NSEvent.mouseLocation
        if resizeStart == nil {
            resizeStart = (mouse, viewModel.size, viewModel.pageLayout.columns, viewModel.pageLayout.rows)
        }
        guard let start = resizeStart else { return }
        let dx = mouse.x - start.mouse.x
        let dy = start.mouse.y - mouse.y   // dragging down makes entries taller
        // Grid: `columnWidth` is three pads wide, so a pad grows by dx / columns. List: it is one row wide.
        let widthFactor = viewModel.style == .grid ? 3.0 : 1.0
        viewModel.size = PanelSize(columnWidth: start.size.columnWidth + widthFactor * Double(dx) / Double(start.columns),
                                   itemHeight: start.size.itemHeight + Double(dy) / Double(start.rows))
        layout(animated: false)
    }

    // MARK: Reordering

    /// An entry dragged to a new slot: saved to the category (or the open folder) right away.
    private func reorder(from: Int, to: Int) {
        let state = viewModel.state
        guard state.filter.isEmpty, state.tabs.indices.contains(state.selectedTab),
              case .category(let id, _) = state.tabs[state.selectedTab] else { return }
        let folder = state.openFolderID
        model.config.moveEntry(in: id, folder: folder, from: from, to: to)
        var fresh = PanelState(config: model.config, index: model.searchIndex, selectedTab: state.selectedTab, usage: model.usage.counts)
        if let folder { fresh.openFolder(folder) }
        viewModel.state = fresh
        layout()
    }

    private var flagsMonitors: [Any] = []

    func hide() {
        TooltipWindow.shared.cancel()
        flagsMonitors.forEach(NSEvent.removeMonitor)
        flagsMonitors = []
        viewModel.pinned = false
        hideFlyout()
        panel.orderOut(nil)
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m); outsideClickMonitor = nil }
    }

    /// Returns true: while the panel is open every key belongs to it.
    func handle(_ key: PanelKey) -> Bool {
        var state = viewModel.state
        state.page = viewModel.page
        state.pageSize = viewModel.pageLayout.size
        state.pageShape = viewModel.layout.page
        let action = state.handle(key)
        viewModel.state = state
        lastTab = state.selectedTab
        perform(action)
        if panel.isVisible { layout() }
        return true
    }

    private func perform(_ action: PanelAction) {
        switch action {
        case .none: break
        case .close: hide()
        case .insert(let row): insert(row)
        case .openSet, .chooseProjectFolder: break // quick search only
        }
    }

    private func closeFolder() {
        viewModel.state.closeFolder()
        layout()
    }

    // MARK: Folder side list

    private var pendingHide: Task<Void, Never>?

    /// Another row closes the side list after a short grace period, so a diagonal move from the folder into
    /// the list (brushing the row below) doesn't close it.
    private func hovered(_ row: PanelRow) {
        pendingHide?.cancel()
        if let folder = row.folderID { showFlyout(folder); return }
        guard flyout.isVisible else { return }
        pendingHide = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard let self, !Task.isCancelled, !self.flyout.contains(NSEvent.mouseLocation) else { return }
            self.hideFlyout()
        }
    }

    /// Opens the folder's plugins right beside the folder pad, its first row level with the pad: to the left for a
    /// folder in the left column, to the right otherwise (`FlyoutPlacement`), so neighbouring folders stay free.
    private func showFlyout(_ folder: UUID) {
        guard flyoutFolder != folder || !flyout.isVisible else { return }
        flyoutFolder = folder
        guard let index = viewModel.state.rows.firstIndex(where: { $0.folderID == folder }) else { return }
        let m = viewModel.metrics, placed = viewModel.layout
        var item = m.frame(of: index, in: placed)
        if viewModel.scrolls {
            // Pages are stacked: move down to the folder's page, then up by what is scrolled away.
            item.origin.y += (0..<placed.cells[index].page).reduce(0) { $0 + m.height(ofPage: $1, in: placed) + m.vSpacing } - viewModel.scrollOffset
        }
        let padX = panel.frame.minX + PanelView.gridMinX(viewModel.placement, viewModel.chrome) + item.minX
        let padTop = panel.frame.maxY - PanelView.gridTopInset(viewModel.placement, viewModel.chrome) - item.minY
        let padFrame = NSRect(x: padX, y: padTop - item.height, width: item.width, height: item.height)
        flyout.show(rows: viewModel.state.folderRows(folder),
                    besides: padFrame, in: panel.frame, top: padTop + PanelView.padding,
                    onInsert: { [weak self] in self?.insert($0) })
    }

    private func hideFlyout() {
        flyoutFolder = nil
        flyout.hide()
    }

    private func insert(_ row: PanelRow) {
        guard row.isAvailable else { return }
        if let folder = row.folderID {
            showFlyout(folder) // clicking a folder opens its side list
            return
        }
        // Pinned mode: with ⇧ held the panel stays for the next insert; after letting go, the next one closes it.
        if !NSEvent.modifierFlags.contains(.shift) { hide() }
        model.insert(row)
    }

    private func selectTab(_ index: Int) {
        hideFlyout()
        viewModel.state.selectTab(index)
        lastTab = viewModel.state.selectedTab
        layout()
    }

    private func isFavorite(_ row: PanelRow) -> Bool {
        model.config.favoriteEntry(for: row, index: model.catalog.index) != nil
    }

    private func toggleFavorite(_ row: PanelRow) {
        let favID = model.config.favoritesID
        if let entry = model.config.favoriteEntry(for: row, index: model.catalog.index) {
            model.config.removeEntry(entry.id, from: favID)
        } else {
            model.config.addEntry(PluginItem(uri: row.uri, name: row.name, source: row.source, path: row.path), to: favID)
        }
        var state = PanelState(config: model.config, index: model.searchIndex, selectedTab: viewModel.state.selectedTab, usage: model.usage.counts)
        for ch in viewModel.state.filter { _ = state.handle(.character(ch)) }
        viewModel.state = state
        layout()
    }

    /// Long columns (up to 40 rows) are cut to what fits on the screen under the mouse; the rest goes on further
    /// pages or further down the scrolling list.
    private func fitRowsToScreen() {
        let screen = NSScreen.screens.first { $0.frame.contains(topLeft) } ?? NSScreen.main
        guard let available = screen?.visibleFrame.height else { return }
        let m = viewModel.metrics
        let chrome = PanelView.size(m, placement: viewModel.placement, chrome: viewModel.chrome).height - m.height
        let lines = m.height - m.plainHeight
        let fit = Int((available - chrome - 8 - lines + m.vSpacing) / (m.itemHeight + m.vSpacing))
        let page = viewModel.pageLayout
        guard fit >= 1, page.rows > fit else { return }
        viewModel.pageLayout = PanelPage(columns: page.columns, rows: fit, columnMajor: page.columnMajor)
    }

    /// Always one page of 3×3 pads; the top-left corner stays at the click, clamped to the screen.
    private func layout(animated: Bool = true) {
        let size = PanelView.size(viewModel.metrics, placement: viewModel.placement, chrome: viewModel.chrome)
        let height = size.height
        let screen = NSScreen.screens.first { $0.frame.contains(topLeft) } ?? NSScreen.main
        var frame = NSRect(x: topLeft.x, y: topLeft.y - height, width: size.width, height: height)
        if let visible = screen?.visibleFrame {
            frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        }
        guard animated, panel.isVisible, frame != panel.frame else { panel.setFrame(frame, display: true); return }
        // Grows with a short ease-out instead of snapping, so the eye can follow where the new rows appear.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = true
            panel.animator().setFrame(frame, display: true)
        }
    }
}

/// Short non-activating message near the mouse.
@MainActor
final class HUD {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(_ text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = NSColor(Palette.current.textPrimary)
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 28, height: 34)
        let p = panel ?? NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: true)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        let box = NSView(frame: NSRect(origin: .zero, size: size))
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor(Palette.current.panelSurface).withAlphaComponent(0.97).cgColor
        box.layer?.cornerRadius = 10
        box.layer?.borderWidth = 1
        box.layer?.borderColor = NSColor(Palette.current.panelStroke).cgColor
        label.frame.origin = NSPoint(x: 14, y: (size.height - label.frame.height) / 2)
        box.addSubview(label)
        p.contentView = box
        let mouse = NSEvent.mouseLocation
        p.setFrame(NSRect(x: mouse.x + 12, y: mouse.y - size.height - 12, width: size.width, height: size.height), display: true)
        p.orderFrontRegardless()
        panel = p
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak p] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled { p?.orderOut(nil) }
        }
    }
}

/// The folder's plugins in a small list beside the folder pad (side chosen by `FlyoutPlacement`).
@MainActor
final class FolderFlyout {
    private let panel: NSPanel
    private let model = FlyoutModel()

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 100),
                        styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = FlyoutHostingView(rootView: FlyoutView(model: model))
    }

    var isVisible: Bool { panel.isVisible }

    func contains(_ point: CGPoint) -> Bool { panel.isVisible && panel.frame.contains(point) }

    func show(rows: [PanelRow], besides main: NSRect, in panelFrame: NSRect, top: CGFloat, onInsert: @escaping (PanelRow) -> Void) {
        model.rows = rows
        model.hovered = nil
        model.onInsert = onInsert
        let entries = CGFloat(rows.filter { !$0.isSeparator }.count), lines = CGFloat(rows.filter(\.isSeparator).count)
        let content = max(entries * PanelView.rowHeight + lines * (PageMetrics.lineHeight + 4), PanelView.rowHeight)
        let size = NSSize(width: 280, height: min(content, CGFloat(PanelView.maxVisibleRows) * PanelView.rowHeight) + PanelView.padding * 2)
        let screen = NSScreen.screens.first { $0.frame.intersects(main) }?.visibleFrame ?? NSScreen.main?.visibleFrame ?? main
        let x = FlyoutPlacement.x(padMinX: main.minX, padMaxX: main.maxX, panelMinX: panelFrame.minX, panelMaxX: panelFrame.maxX,
                                  width: size.width, screenMinX: screen.minX, screenMaxX: screen.maxX)
        let y = min(max(top - size.height, screen.minY), screen.maxY - size.height)
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}

@MainActor
private final class FlyoutModel: ObservableObject {
    @Published var rows: [PanelRow] = []
    @Published var hovered: Int?
    var onInsert: (PanelRow) -> Void = { _ in }
}

private final class FlyoutHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct FlyoutView: View {
    @ObservedObject var model: FlyoutModel

    var body: some View {
        ScrollView(.vertical, showsIndicators: model.rows.count > PanelView.maxVisibleRows) {
            VStack(spacing: 4) {
                if model.rows.isEmpty {
                    Text(Loc.t("Leerer Ordner", "Empty folder")).font(DS.Font.secondary).foregroundColor(DS.textTertiary)
                        .frame(maxWidth: .infinity, minHeight: PanelView.rowHeight - 4)
                }
                ForEach(Array(model.rows.enumerated()), id: \.offset) { index, row in
                    if row.isSeparator { SeparatorLine(title: row.title) } else { Button { model.onInsert(row) } label: {
                        LauncherListRow(number: nil, symbol: IconCatalog.symbolName(for: row.iconID), title: row.title,
                                        height: PanelView.rowHeight - 4, active: model.hovered == index,
                                        available: row.isAvailable, color: Color(label: row.colorID), showsNumber: false) {}
                            .opacity(row.isAvailable ? 1 : 0.5)
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        if inside { model.hovered = index } else if model.hovered == index { model.hovered = nil }
                    } }
                }
            }
        }
        .padding(PanelView.padding)
        .modifier(PanelChrome())
        .id(Palette.theme)
    }
}
