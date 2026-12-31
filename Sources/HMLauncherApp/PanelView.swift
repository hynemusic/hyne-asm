import SwiftUI
import HMLauncherCore

struct PanelView: View {
    /// Row height of the list windows beside the panel (quick search, folder side list).
    static let rowHeight: CGFloat = 46
    static let padding: CGFloat = 8
    /// Rows of the list windows; more scroll.
    static let maxVisibleRows = 9
    static let footerHeight: CGFloat = 22

    // Pads: one page (columns × rows, set in Settings) at a time; more entries go on further pages.
    static let padSpacing: CGFloat = 6
    /// Between pages in the Settings editor.
    static let blockSpacing: CGFloat = 14
    /// Category name (or count) and page dots above the pads.
    static let headerHeight: CGFloat = 30
    /// Category tabs on top (when categories sit on top).
    static let tabBarHeight: CGFloat = 34
    /// Strip right of the pads: a swipe into it or resting there turns to the next page.
    static let edgeWidth: CGFloat = 30
    /// Categories down the left side (when categories sit on the left).
    static let categoryWidth: CGFloat = 132
    static let categoryRowHeight: CGFloat = 28
    static let categorySpacing: CGFloat = 2
    /// Strip left of the pads ("previous page"); with the left column it includes the hairline.
    static let sidebarGap: CGFloat = 12
    /// How long the mouse rests on a page edge before the page turns, and again for each further page.
    static let edgeDelay: UInt64 = 150_000_000
    static let edgeRepeat: UInt64 = 380_000_000

    /// Pad height for the entry height of the resize grip (34–64 → 72–102).
    static func padHeight(_ size: PanelSize) -> CGFloat { CGFloat(size.itemHeight) + 38 }
    /// `columnWidth` of the resize grip is the width of three pads.
    static func padWidth(columnWidth: CGFloat) -> CGFloat { (columnWidth - padSpacing * 2) / 3 }

    /// Left edge of the pads inside the panel content (after the padding) and inside the window.
    static func gridStart(_ placement: CategoryPlacement, _ chrome: PanelFrame = .standard) -> CGFloat {
        (placement == .left ? categoryWidth + 6 : 0) + chrome.sidebarGap
    }
    static func gridMinX(_ placement: CategoryPlacement, _ chrome: PanelFrame = .standard) -> CGFloat {
        chrome.padding + gridStart(placement, chrome)
    }
    /// From the window's top edge to the first pad row.
    static func gridTopInset(_ placement: CategoryPlacement, _ chrome: PanelFrame = .standard) -> CGFloat {
        chrome.padding + (placement == .left ? headerHeight : tabBarHeight)
    }

    /// The panel is always one page, whatever the category holds.
    static func size(_ metrics: PageMetrics, placement: CategoryPlacement, chrome: PanelFrame = .standard) -> CGSize {
        let width = gridMinX(placement, chrome) + metrics.width + chrome.edgeWidth + chrome.padding
        let height = gridTopInset(placement, chrome) + metrics.height + 6 + chrome.footerHeight + chrome.padding
        return CGSize(width: width, height: height)
    }
    static var width: CGFloat {
        size(PageMetrics(style: .grid, page: PanelPage(columns: 3, rows: 3, columnMajor: false), size: .default), placement: .top).width
    }

    @ObservedObject var viewModel: PanelViewModel
    let onInsert: (PanelRow) -> Void
    let onCloseFolder: () -> Void
    /// Hovering a row: folders open their side list, other rows close it.
    var onHoverRow: (PanelRow) -> Void = { _ in }
    let onSelectTab: (Int) -> Void
    let isFavorite: (PanelRow) -> Bool
    let onToggleFavorite: (PanelRow) -> Void
    /// Other versions of the row's plugin (Mono, other formats) and how to insert one.
    var alternatives: (PanelRow) -> [PluginItem] = { _ in [] }
    var onInsertVersion: (PanelRow, PluginItem) -> Void = { _, _ in }
    /// Entry `from` dropped on slot `to` (category or open folder, no search active).
    var onReorder: (Int, Int) -> Void = { _, _ in }
    /// Resize grip: true while dragging, false when let go.
    var onResize: (Bool) -> Void = { _ in }
    var onOpenSettings: () -> Void = {}

    @State private var edgeTask: Task<Void, Never>?
    @State private var edgeHover: Int? = nil   // -1 left strip, 1 right strip
    /// Last pointer sample for the swipe speed. A plain reference: writing it on every mouse move must not
    /// redraw the panel (only `edgeHover` does, when the pointer enters or leaves a strip).
    @State private var pointer = PointerSample()
    /// Pointer speed into the right strip that counts as a swipe (points per second).
    static let swipeSpeed: CGFloat = 350

    /// Which page strip a point of the panel's content (inside the padding) is in.
    private func edgeZone(_ x: CGFloat) -> Int? {
        let gridStart = Self.gridStart(viewModel.placement, viewModel.chrome)
        let leftStart = gridStart - viewModel.chrome.sidebarGap + (viewModel.placement == .left ? 1 : 0)
        let gridEnd = gridStart + viewModel.metrics.width
        if x >= gridEnd { return 1 }
        if x >= leftStart && x < gridStart { return -1 }
        return nil
    }

    /// Swiping the pointer into the right strip turns the page at once; resting on a strip turns it after a
    /// moment and keeps turning while the pointer stays.
    private func edgeTracking(_ phase: HoverPhase) {
        guard !viewModel.scrolls else { return }
        switch phase {
        case .active(let point):
            let now = ProcessInfo.processInfo.systemUptime
            let zone = edgeZone(point.x)
            let last = pointer.value
            let previous = last.flatMap { edgeZone($0.x) }
            if zone != previous {
                edgeTask?.cancel()
                if edgeHover != zone { edgeHover = zone }
                if let zone {
                    var swiped = false
                    if zone == 1, let last, now - last.time < 0.2,
                       (point.x - last.x) / CGFloat(max(now - last.time, 0.001)) > Self.swipeSpeed {
                        turn(to: viewModel.page + 1)
                        swiped = true
                    }
                    dwell(zone, first: swiped ? Self.edgeRepeat : Self.edgeDelay)
                }
            }
            pointer.value = (point.x, now)
        case .ended:
            edgeTask?.cancel()
            if edgeHover != nil { edgeHover = nil }
            pointer.value = nil
        }
    }

    private func dwell(_ direction: Int, first: UInt64) {
        edgeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: first)
            while !Task.isCancelled {
                let next = viewModel.page + direction
                guard next >= 0, next < pageCount else { return }
                turn(to: next)
                try? await Task.sleep(nanoseconds: Self.edgeRepeat)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if viewModel.placement != .left { topRow }
            HStack(alignment: .top, spacing: 0) {
                if viewModel.placement == .left {
                    categoryColumn
                    Rectangle().fill(Color.panelStroke).frame(width: 1)
                }
                edgeStrip(-1).frame(width: viewModel.chrome.sidebarGap - (viewModel.placement == .left ? 1 : 0))
                VStack(spacing: 0) {
                    if viewModel.placement == .left { header }
                    pagedGrid
                    Spacer(minLength: 0)
                    footer
                }
                .frame(width: viewModel.metrics.width)
                edgeStrip(1).frame(width: viewModel.chrome.edgeWidth)
            }
            .onContinuousHover(coordinateSpace: .local) { edgeTracking($0) }
        }
        .overlay(alignment: .bottomTrailing) { resizeGrip }
        .padding(viewModel.chrome.padding)
        .modifier(PanelChrome(radius: viewModel.chrome.radius * Palette.current.radiusScale))
        .id(Palette.theme)
        .onChange(of: viewModel.state.selectedTab) { _ in viewModel.page = 0 }
        .onChange(of: viewModel.state.filter) { _ in viewModel.page = 0 }
        .onChange(of: viewModel.state.openFolderID) { _ in viewModel.page = 0 }
        .onChange(of: viewModel.state.highlighted) { h in
            // The keyboard highlight brings its page into view (the scrolling list scrolls to it itself).
            let cells = viewModel.layout.cells
            if !viewModel.scrolls, let h, cells.indices.contains(h), cells[h].page != viewModel.page { turn(to: cells[h].page) }
        }
    }

    private var pageCount: Int { viewModel.pageCount }
    private func turn(to page: Int) { viewModel.turn(to: page) }

    /// Strips right and left of the pads; a chevron shows when there is a page that way. What the pointer does
    /// there is handled by `edgeTracking` on the whole panel.
    private func edgeStrip(_ direction: Int) -> some View {
        let possible = !viewModel.scrolls && (direction > 0 ? viewModel.page < pageCount - 1 : viewModel.page > 0)
        return ZStack {
            if possible {
                Image(systemName: direction > 0 ? "chevron.compact.right" : "chevron.compact.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(edgeHover == direction ? .accent : DS.textTertiary.opacity(0.55))
                    .shadow(color: edgeHover == direction ? Color.accent.opacity(0.8) : .clear, radius: 5)
            }
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { if !viewModel.scrolls { turn(to: viewModel.page + direction) } }
    }

    /// Categories on top: the tabs, or while searching the search field, or an open folder.
    @ViewBuilder private var topRow: some View {
        if viewModel.state.openFolderName != nil || !viewModel.state.filter.isEmpty {
            HStack(spacing: 8) { searchOrFolder }
                .frame(height: Self.tabBarHeight - 8)
                .padding(.bottom, 8)
        } else if viewModel.placement == .hidden {
            lesBar
        } else {
            tabBar
        }
    }

    /// Categories off ("LES"): no tabs, only Favorites; its name, the count and the settings gear on top.
    private var lesBar: some View {
        HStack(spacing: 8) {
            Text(categoryTitle).font(DS.Font.columnTitle).foregroundColor(DS.textPrimary)
            Text("\(viewModel.state.entryCount)").font(DS.Font.numeric).foregroundColor(DS.textTertiary)
            Spacer(minLength: 0)
            Button(action: onOpenSettings) {
                Image(systemName: "gearshape").font(.themed(12, .medium)).foregroundColor(DS.textTertiary)
                    .frame(width: 26, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(HoverHighlight())
            .tooltip(Loc.t("Einstellungen öffnen", "Open Settings"))
        }
        .padding(.leading, 4)
        .frame(height: Self.tabBarHeight - 8)
        .padding(.bottom, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.panelStroke).frame(height: 1).padding(.bottom, 3) }
    }

    /// Categories on the left: the category's name and count, or the search, or an open folder.
    private var header: some View {
        HStack(spacing: 8) {
            if viewModel.state.openFolderName != nil || !viewModel.state.filter.isEmpty {
                searchOrFolder
            } else {
                Text(categoryTitle).font(DS.Font.columnTitle).foregroundColor(DS.textPrimary).lineLimit(1)
                Text("\(viewModel.state.entryCount)").font(DS.Font.numeric).foregroundColor(DS.textTertiary)
                Spacer(minLength: 0)
            }
        }
        .padding(.leading, 2)
        .frame(height: Self.headerHeight - 6)
        .padding(.bottom, 6)
    }

    @ViewBuilder private var searchOrFolder: some View {
        if let folder = viewModel.state.openFolderName {
            Button(action: onCloseFolder) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.themed(10, .bold)).foregroundColor(DS.textTertiary)
                    Image(systemName: "folder.fill").foregroundColor(.accent)
                    Text(folder).fontWeight(.semibold).foregroundColor(DS.textPrimary).lineLimit(1)
                }
                .font(DS.Font.body)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Loc.t("Zurück zu \(categoryTitle) (Esc)", "Back to \(categoryTitle) (Esc)"))
            Spacer(minLength: 0)
            escHint
        } else {
            filterField
        }
    }

    /// A dot per page (click to go there); with many pages "3 / 12" instead, so the header never overflows.
    @ViewBuilder private var pageDots: some View {
        if pageCount > 7 {
            Text("\(viewModel.page + 1) / \(pageCount)")
                .font(DS.Font.numeric)
                .foregroundColor(DS.textSecondary)
        } else {
            dotRow
        }
    }

    private var dotRow: some View {
        HStack(spacing: 5) {
            ForEach(0..<pageCount, id: \.self) { p in
                Button { turn(to: p) } label: {
                    Capsule()
                        .fill(p == viewModel.page ? DS.textPrimary : Palette.current.padStripe)
                        .frame(width: 16, height: 6)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Loc.t("Seite \(p + 1)", "Page \(p + 1)"))
            }
        }
    }

    /// Bottom line: what typing does (or that the panel is pinned, or how many hits), page dots on the right.
    private var footer: some View {
        let state = viewModel.state
        return HStack(spacing: 6) {
            Group {
                if viewModel.pinned {
                    Label(Loc.t("Angeheftet, nach dem nächsten Einfügen ⇧ loslassen", "Pinned. Let go of ⇧ to close after the next insert"),
                          systemImage: "pin.fill")
                } else if state.filter.isEmpty {
                    Text(Loc.t("Tippen zum Suchen", "Type to search"))
                } else {
                    let n = state.rows.count
                    Text(n == 1 ? Loc.t("1 Treffer", "1 result") : Loc.t("\(n) Treffer", "\(n) results"))
                }
            }
            .font(DS.Font.caption)
            .foregroundColor(viewModel.pinned ? .accent : DS.textTertiary)
            .lineLimit(1)
            .allowsHitTesting(false)
            Spacer(minLength: 6)
            if pageCount > 1 && !viewModel.scrolls { pageDots }
        }
        .padding(.leading, 2).padding(.trailing, 4)
        .frame(maxWidth: .infinity, minHeight: viewModel.chrome.footerHeight, maxHeight: viewModel.chrome.footerHeight)
    }

    /// Bottom-right corner: drag to make the entries wider or taller (saved).
    private var resizeGrip: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.themed(9.5, .semibold))
            .foregroundColor(DS.textTertiary.opacity(0.8))
            .frame(width: max(viewModel.chrome.edgeWidth + 6, 18), height: viewModel.chrome.footerHeight)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in onResize(true) }
                .onEnded { _ in onResize(false) })
            .tooltip(Loc.t("Größe ändern", "Resize entries"))
    }

    // MARK: Categories on top

    /// Up to `limit` tabs, the selected one always among them.
    private func visibleTabIndices(_ limit: Int) -> [Int] {
        let count = viewModel.state.tabs.count
        var shown = Array(0..<min(limit, count))
        let sel = viewModel.state.selectedTab
        if !shown.isEmpty, !shown.contains(sel) { shown[shown.count - 1] = sel }
        return shown
    }

    /// As many tabs as fit the panel's width; the rest go into the "⋯" menu. Settings on the right.
    private var tabBar: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Array(stride(from: max(viewModel.state.tabs.count, 1), through: 1, by: -1)), id: \.self) { n in
                tabRow(visibleTabIndices(n))
            }
        }
        .frame(height: Self.tabBarHeight - 8)
        .padding(.bottom, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.panelStroke).frame(height: 1).padding(.bottom, 3) }
    }

    private func tabRow(_ shown: [Int]) -> some View {
        HStack(spacing: 2) {
            ForEach(shown, id: \.self) { i in tabButton(i) }
            Spacer(minLength: 0)
            let hidden = viewModel.state.tabs.indices.filter { !shown.contains($0) }
            if !hidden.isEmpty {
                Menu {
                    ForEach(hidden, id: \.self) { i in Button(title(of: i)) { onSelectTab(i) } }
                } label: {
                    Image(systemName: "ellipsis").font(.themed(12, .semibold)).foregroundColor(DS.textSecondary)
                        .frame(width: 26, height: 24)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .tooltip(Loc.t("Weitere Kategorien", "More categories"))
            }
            Button(action: onOpenSettings) {
                Image(systemName: "gearshape").font(.themed(12, .medium)).foregroundColor(DS.textTertiary)
                    .frame(width: 26, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(HoverHighlight())
            .tooltip(Loc.t("Einstellungen öffnen", "Open Settings"))
        }
    }

    private func tabButton(_ index: Int) -> some View {
        let selected = index == viewModel.state.selectedTab
        return Button { onSelectTab(index) } label: {
            HStack(spacing: 6) {
                led(selected, color: tabColor(index))
                tabIcon(index, selected: selected)
                Text(title(of: index))
                    .font(selected ? DS.Font.columnTitle : DS.Font.bodyStrong)
                    .foregroundColor(selected ? DS.textPrimary : DS.textTertiary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: CGFloat(6).themedRadius).fill(selected ? Color.ink.opacity(0.06) : .clear))
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Moving over a category is enough to switch to it.
        .onHover { inside in if inside && !selected { onSelectTab(index) } }
    }

    /// LED: lit (with a glow) on the open category, dark on the others.
    private func led(_ on: Bool, color: Color? = nil) -> some View {
        let lit = color ?? Color.accent
        return Circle()
            .fill(on ? lit : (color?.opacity(0.45) ?? Color.ink.opacity(0.16)))
            .frame(width: 6, height: 6)
            .shadow(color: on ? lit.opacity(0.9) : .clear, radius: 4)
    }

    /// The tab at `index`, nil when it is gone. SwiftUI can still draw a row of the tab list from before the panel
    /// got fewer tabs (switching to "Categories off" leaves one), so the tabs are never read by a bare subscript.
    private func tab(_ index: Int) -> PanelTab? {
        viewModel.state.tabs.indices.contains(index) ? viewModel.state.tabs[index] : nil
    }

    private func tabStyle(_ index: Int) -> (icon: String?, color: String?)? {
        guard case .category(let id, _)? = tab(index) else { return nil }
        return viewModel.categoryStyles[id]
    }

    private func tabColor(_ index: Int) -> Color? { Color(label: tabStyle(index)?.color) }

    /// The category's own icon, else the star of Favorites.
    @ViewBuilder private func tabIcon(_ index: Int, selected: Bool) -> some View {
        if let icon = tabStyle(index)?.icon {
            Image.icon(IconCatalog.symbolName(for: icon), size: 12)
                .font(.themed(11))
                .foregroundColor(tabColor(index) ?? (selected ? .accent : DS.textTertiary))
        } else if case .category(let id, _)? = tab(index), viewModel.isFavorites(id) {
            Image(systemName: "star.fill").font(.themed(9.5)).foregroundColor(selected ? .accent : DS.textTertiary)
        }
    }

    // MARK: Categories on the left

    /// Every category down the left side (scrolls when there are many), settings at the bottom.
    private var categoryColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: Self.categorySpacing) {
                    ForEach(Array(viewModel.state.tabs.enumerated()), id: \.element) { i, _ in categoryButton(i) }
                }
            }
            Spacer(minLength: 4)
            Button(action: onOpenSettings) {
                HStack(spacing: 6) {
                    Image(systemName: "gearshape").font(.themed(12, .medium))
                    Text(Loc.t("Einstellungen", "Settings")).font(DS.Font.caption)
                }
                .foregroundColor(DS.textTertiary)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(HoverHighlight())
            .tooltip(Loc.t("Einstellungen öffnen", "Open Settings"))
        }
        .frame(width: Self.categoryWidth)
        .padding(.trailing, 6)
        .layoutPriority(1)
    }

    private func title(of index: Int) -> String {
        guard case .category(_, let name)? = tab(index) else { return "" }
        return name
    }

    private func categoryButton(_ index: Int) -> some View {
        let selected = index == viewModel.state.selectedTab
        return Button { onSelectTab(index) } label: {
            HStack(spacing: 8) {
                led(selected, color: tabColor(index))
                tabIcon(index, selected: selected)
                Text(title(of: index))
                    .font(selected ? DS.Font.columnTitle : DS.Font.bodyStrong)
                    .foregroundColor(selected ? DS.textPrimary : DS.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: Self.categoryRowHeight)
            .background(RoundedRectangle(cornerRadius: CGFloat(6).themedRadius).fill(selected ? Color.ink.opacity(0.06) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title(of: index))   // long names are cut off in the narrow column
        // Moving over a category is enough to switch to it.
        .onHover { inside in if inside && !selected { onSelectTab(index) } }
    }

    // MARK: Pads

    /// The current page: columns × rows slots, empty ones drawn as dark sockets so the grid keeps its shape.
    private var pagedGrid: some View {
        let rows = viewModel.state.rows
        return ZStack(alignment: .topLeading) {
            if rows.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: viewModel.state.filter.isEmpty ? "tray" : "magnifyingglass")
                    Text(viewModel.state.filter.isEmpty ? Loc.t("Noch keine Einträge. Füg welche in den Einstellungen hinzu.", "No entries yet. Add some in Settings.") : Loc.t("Nichts gefunden", "Nothing found"))
                }
                .font(DS.Font.secondary).foregroundColor(DS.textTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.scrolls {
                scrollingPages(rows)
            } else {
                page(viewModel.page, rows: rows)
                    .id(viewModel.page)
                    .transition(.asymmetric(
                        insertion: .move(edge: viewModel.forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: viewModel.forward ? .leading : .trailing).combined(with: .opacity)))
            }
        }
        .frame(width: viewModel.metrics.width, height: viewModel.metrics.height, alignment: .topLeading)
        .clipped()
    }

    /// Every page stacked under each other in one list that scrolls (Settings → Appearance → "Scroll"): one page tall,
    /// the keyboard highlight scrolls into view, a new category / search / folder starts at the top.
    private func scrollingPages(_ rows: [PanelRow]) -> some View {
        let m = viewModel.metrics
        let pages = viewModel.pageCount
        let reset = "\(viewModel.state.selectedTab)|\(viewModel.state.filter)|\(viewModel.state.openFolderID?.uuidString ?? "")"
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: m.vSpacing) {
                    ForEach(0..<pages, id: \.self) { p in page(p, rows: rows) }
                }
                .background(GeometryReader { g in
                    Color.clear.preference(key: PanelScrollOffset.self, value: -g.frame(in: .named(Self.scrollSpace)).minY)
                })
            }
            .coordinateSpace(name: Self.scrollSpace)
            .onPreferenceChange(PanelScrollOffset.self) { viewModel.scrollOffset = $0 }
            .onChange(of: viewModel.state.highlighted) { h in
                guard let h else { return }
                withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(h) }
            }
            .id(reset)
        }
    }

    private static let scrollSpace = "panelScroll"

    /// One page of pads; while an entry is dragged, the others make room for it. Separator lines run across the grid
    /// (the next pads start a new row) or sit in their list column.
    private func page(_ page: Int, rows: [PanelRow]) -> some View {
        let m = viewModel.metrics
        let reorderable = viewModel.state.filter.isEmpty && viewModel.placement != .hidden
        let order: [Int] = {
            guard reorderable, let d = viewModel.drag else { return Array(0..<rows.count) }
            return PanelGrid.order(count: rows.count, moving: d.from, to: d.to)
        }()
        let placed = PanelLayout(separators: order.map { rows[$0].isSeparator }, page: m.page)
        let own = placed.cells.indices.filter { placed.cells[$0].page == page }
        func cell(_ i: Int) -> some View {
            let source = order[i], row = rows[source], width = m.frame(of: i, in: placed).width
            return Group {
                if row.isSeparator {
                    SeparatorLine(title: row.title)
                        .contentShape(Rectangle())
                        .gesture(reorderable ? reorderGesture(source: source, page: page) : nil)
                } else {
                    padView(row, index: i, number: placed.cells[i].slot ?? 0, source: source, reorderable: reorderable, page: page, metrics: m)
                }
            }
            .frame(width: width)
            .id(i)
        }
        var socket: some View {
            RoundedRectangle(cornerRadius: CGFloat(8).themedRadius)
                .strokeBorder(Color.ink.opacity(0.05))
                .frame(width: m.itemWidth, height: m.itemHeight)
        }
        return Group {
            if m.page.columnMajor {
                HStack(alignment: .top, spacing: m.hSpacing) {
                    ForEach(0..<m.page.columns, id: \.self) { c in
                        let column = own.filter { placed.cells[$0].column == c }
                        let used = column.filter { !placed.cells[$0].isSeparator }.count
                        VStack(spacing: m.vSpacing) {
                            ForEach(column, id: \.self) { cell($0) }
                            ForEach(used..<max(used, m.page.rows), id: \.self) { _ in socket }
                        }
                    }
                }
            } else {
                let bands = Self.bands(own, placed)
                VStack(alignment: .leading, spacing: m.vSpacing) {
                    ForEach(Array(bands.enumerated()), id: \.offset) { _, band in
                        if let first = band.first, placed.cells[first].isSeparator {
                            cell(first)
                        } else {
                            HStack(spacing: m.hSpacing) {
                                ForEach(band, id: \.self) { cell($0) }
                                ForEach(band.count..<max(band.count, m.page.columns), id: \.self) { _ in socket }
                            }
                        }
                    }
                }
            }
        }
        .coordinateSpace(name: Self.reorderSpace)
        .animation(.easeOut(duration: 0.12), value: viewModel.drag?.to)
    }

    /// A grid page from top to bottom: a separator line, or a row of pads (empty rows at the end).
    static func bands(_ own: [Int], _ placed: PanelLayout) -> [[Int]] {
        var bands: [[Int]] = [], padRows = 0
        for i in own {
            let c = placed.cells[i]
            if c.isSeparator { bands.append([i]); continue }
            if c.column == 0 { bands.append([]); padRows += 1 }
            bands[bands.count - 1].append(i)
        }
        return bands + Array(repeating: [], count: max(placed.page.rows - padRows, 0))
    }

    private static let reorderSpace = "panelReorder"

    /// Long enough a move to be a drag, not a click; the slot follows the pointer.
    private func reorderGesture(source: Int, page: Int) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named(Self.reorderSpace))
            .onChanged { value in
                // Measured against the places before the drag: they stand still while the others make room.
                guard let to = viewModel.metrics.nearest(to: value.location, page: page, in: viewModel.layout) else { return }
                let from = viewModel.drag?.from ?? source
                if viewModel.drag?.from != from || viewModel.drag?.to != to { viewModel.drag = (from, to) }
            }
            .onEnded { _ in
                if let d = viewModel.drag, d.from != d.to { onReorder(d.from, d.to) }
                viewModel.drag = nil
            }
    }

    /// What has been typed so far, drawn like a search field.
    private var filterField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.themed(11, .semibold)).foregroundColor(.accent)
            HStack(spacing: 1) {
                Text(viewModel.state.filter).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                    .modifier(SelectedText(isSelected: viewModel.state.isFilterSelected))
                if !viewModel.state.isFilterSelected { TextCaret(height: 15) }
            }
            Spacer()
            escHint
        }
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: CGFloat(7).themedRadius).fill(Color.ink.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: CGFloat(7).themedRadius).strokeBorder(Color.panelStroke))
    }

    private var escHint: some View {
        Text("esc")
            .font(DS.Font.badge)
            .foregroundColor(DS.textTertiary)
            .padding(.horizontal, 5).frame(height: 15)
            .background(RoundedRectangle(cornerRadius: CGFloat(4).themedRadius).strokeBorder(Color.panelStroke))
    }

    private var categoryTitle: String {
        if case .category(_, let name)? = tab(viewModel.state.selectedTab) { return name }
        return ""
    }

    @ViewBuilder private func badges(_ row: PanelRow) -> some View {
        if row.isNew { NewBadge() }
        if row.folderID != nil {
            Text("\(row.childCount)")
                .font(DS.Font.badge.monospacedDigit()).foregroundColor(DS.textSecondary)
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(Capsule().fill(Color.ink.opacity(0.09)))
        }
    }

    /// `number`: the pad's place on its page (keys 1–9).
    private func padView(_ row: PanelRow, index: Int, number: Int, source: Int, reorderable: Bool, page: Int, metrics: PageMetrics) -> some View {
        let dragged = reorderable && viewModel.drag?.from == source
        let active = dragged || (viewModel.drag == nil && (viewModel.state.highlighted == index || viewModel.hovered == index))
        // Folders stand out in the accent (orange) unless they have their own color label.
        let color = Color(label: row.colorID) ?? (row.folderID != nil ? Color.accent : nil)
        let symbol = IconCatalog.symbolName(for: row.iconID)
        return Button { onInsert(row) } label: {
            Group {
                if viewModel.style == .grid {
                    LauncherPad(number: number, symbol: symbol, title: row.title, height: metrics.itemHeight,
                                active: active, available: row.isAvailable, color: color) { badges(row) }
                } else {
                    LauncherListRow(number: number, symbol: symbol, title: row.title, height: metrics.itemHeight,
                                    active: active, available: row.isAvailable, color: color) { badges(row) }
                }
            }
            .opacity(row.isAvailable ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .scaleEffect(dragged ? 1.02 : 1)
        .shadow(color: .black.opacity(dragged ? 0.35 : 0), radius: 6, y: 2)
        .zIndex(dragged ? 1 : 0)
        .highPriorityGesture(reorderable ? reorderGesture(source: source, page: page) : nil)
        .onHover { inside in
            guard viewModel.drag == nil else { return }
            if inside { viewModel.hovered = index; onHoverRow(row) } else if viewModel.hovered == index { viewModel.hovered = nil }
        }
        .contextMenu {
            if row.folderID == nil {
                Button(isFavorite(row) ? Loc.t("Aus Favoriten entfernen", "Remove from Favorites") : Loc.t("Zu Favoriten hinzufügen", "Add to Favorites")) { onToggleFavorite(row) }
                let others = alternatives(row)
                if !others.isEmpty {
                    Divider()
                    ForEach(others, id: \.uri) { v in
                        Button(Loc.t("Als \(PluginVariants.label(v)) einfügen", "Insert as \(PluginVariants.label(v))")) { onInsertVersion(row, v) }
                    }
                }
            }
        }
        .help(row.isAvailable ? row.path.joined(separator: " / ") : Loc.t("Nicht mehr in Live gefunden", "No longer found in Live"))
    }
}

/// Sizes of one page of the panel for its style: square pads in a grid, or rows of a list.
/// `PanelSize.columnWidth` is three pads wide in the grid and one row wide in the list.
struct PageMetrics {
    let style: PanelStyle
    let page: PanelPage
    let size: PanelSize

    var itemWidth: CGFloat {
        style == .grid ? PanelView.padWidth(columnWidth: CGFloat(size.columnWidth)) : CGFloat(size.columnWidth)
    }
    var itemHeight: CGFloat { style == .grid ? PanelView.padHeight(size) : CGFloat(size.itemHeight) }
    var hSpacing: CGFloat { PanelView.padSpacing }
    var vSpacing: CGFloat { style == .grid ? PanelView.padSpacing : (size.isCompact ? 2 : 4) }
    var width: CGFloat { CGFloat(page.columns) * itemWidth + CGFloat(page.columns - 1) * hSpacing }
    /// Separator lines.
    static let lineHeight: CGFloat = 14
    /// Room for the separator lines of the tallest page.
    var minHeight: CGFloat = 0
    var plainHeight: CGFloat { CGFloat(page.rows) * itemHeight + CGFloat(page.rows - 1) * vSpacing }
    var height: CGFloat { max(plainHeight, minHeight) }

    func height(of layout: PanelLayout) -> CGFloat {
        CGFloat(layout.height(itemHeight: Double(itemHeight), lineHeight: Double(Self.lineHeight), spacing: Double(vSpacing)))
    }

    func height(ofPage p: Int, in layout: PanelLayout) -> CGFloat {
        CGFloat(layout.height(ofPage: p, itemHeight: Double(itemHeight), lineHeight: Double(Self.lineHeight), spacing: Double(vSpacing)))
    }

    /// A row's frame inside its page (origin top left).
    func frame(of index: Int, in layout: PanelLayout) -> CGRect {
        let c = layout.cells[index]
        let top = layout.top(index, itemHeight: Double(itemHeight), lineHeight: Double(Self.lineHeight), spacing: Double(vSpacing))
        return CGRect(x: CGFloat(c.column) * (itemWidth + hSpacing), y: CGFloat(top),
                      width: c.isSeparator && !page.columnMajor ? width : itemWidth, height: c.isSeparator ? Self.lineHeight : itemHeight)
    }

    /// The row of a page closest to a point.
    func nearest(to p: CGPoint, page: Int, in layout: PanelLayout) -> Int? {
        layout.cells.indices.filter { layout.cells[$0].page == page }
            .map { i -> (Int, CGFloat) in
                let f = frame(of: i, in: layout)
                let dx = max(f.minX - p.x, 0, p.x - f.maxX), dy = max(f.minY - p.y, 0, p.y - f.maxY)
                return (i, dx * dx + dy * dy)
            }
            .min { $0.1 < $1.1 }?.0
    }
}

/// A separator in the panel, the folder side list and the settings: a thin line, its text (if any) in front.
struct SeparatorLine: View {
    let title: String

    var body: some View {
        HStack(spacing: 7) {
            if !title.isEmpty {
                Text(title).font(DS.Font.badge).foregroundColor(DS.textTertiary).lineLimit(1).layoutPriority(1)
            }
            Rectangle().fill(Color.ink.opacity(0.16)).frame(height: 1)
        }
        .padding(.horizontal, 2)
        .frame(height: PageMetrics.lineHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.isEmpty ? Loc.t("Trenner", "Separator") : title)
    }
}

/// Mutable pointer sample kept outside SwiftUI's change tracking (see `PanelView.pointer`).
final class PointerSample {
    var value: (x: CGFloat, time: TimeInterval)?
}

/// How far the panel's scrolling list is scrolled (points from the top).
private struct PanelScrollOffset: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// The panel's frame around the entries. A scrolling list needs no page-turning strips, and compact list rows
/// (`PanelSize.isCompact`) get a tighter, lighter frame.
struct PanelFrame: Equatable {
    var padding: CGFloat = 8
    var edgeWidth: CGFloat = 30
    var sidebarGap: CGFloat = 12
    var footerHeight: CGFloat = 22
    var radius: CGFloat = 14

    static let standard = PanelFrame()

    static func make(scrolls: Bool, compact: Bool) -> PanelFrame {
        var f = PanelFrame()
        if scrolls { f.edgeWidth = 12; f.sidebarGap = 6 }
        if compact { f.padding = 5; f.footerHeight = 18; f.radius = 10; f.edgeWidth = min(f.edgeWidth, 12); f.sidebarGap = min(f.sidebarGap, 4) }
        return f
    }
}
