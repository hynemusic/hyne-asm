import AppKit
import SwiftUI
import HMLauncherCore

/// Settings page "Customize": how the panel is laid out (ready-made layouts, grid or list, entries per column, pages
/// or scrolling, where the categories sit), the theme and its base colours, and the user's own colour labels.
struct CustomizePage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        PageContainer(title: Loc.t("Anpassen", "Customize"),
                      subtitle: Loc.t("Bau dir dein Panel: Raster oder lange Liste, so viele Einträge pro Spalte wie du willst, deine Farben.",
                                      "Make the panel yours: a grid or a long list, as many entries per column as you like, your colours."),
                      maxWidth: 780) { EmptyView() } content: {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                presetsCard
                panelCard
                colorsCard
                customColorsCard
            }
            .padding(.bottom, DS.Space.l)
        }
    }

    // MARK: Ready-made layouts

    private struct Preset: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let symbol: String
        let apply: (inout LauncherConfig) -> Void
        /// Buttons inside the tile for variants of the layout (the first is what a click on the tile applies).
        var variants: [(title: String, help: String, apply: (inout LauncherConfig) -> Void)] = []
    }

    private var presets: [Preset] {
        [
            Preset(id: "pads", title: Loc.t("Pads", "Pads"), subtitle: Loc.t("3 × 3 Raster, Seiten", "3 × 3 grid, pages"),
                   symbol: "square.grid.3x3") { c in
                c.panelStyle = .grid; c.panelGrid = PanelGridSize(columns: 3, rows: 3); c.panelOverflow = .pages; c.categoryPlacement = .top
            },
            Preset(id: "list", title: Loc.t("Liste", "List"), subtitle: Loc.t("2 Spalten à 9, Seiten", "2 columns of 9, pages"),
                   symbol: "list.bullet.rectangle") { c in
                c.panelStyle = .list; c.panelList = PanelListSize(columns: 2, rows: 9); c.panelOverflow = .pages; c.categoryPlacement = .top
            },
            Preset(id: "classic", title: Loc.t("Klassische Liste", "Classic list"),
                   subtitle: Loc.t("1 lange Spalte, scrollt", "1 long column, scrolls"),
                   symbol: "sidebar.left", apply: Self.classic(.left),
                   variants: [(Loc.t("Klassisch", "Classic"), Loc.t("Kategorien als Spalte links", "Categories as a column on the left"), Self.classic(.left)),
                              ("LES", Loc.t("Ohne Kategorien: jede Kategorie ist eine Zeile der Liste und öffnet ihre Plugins daneben, wie im LES-Menü",
                                            "No categories: each category is a row of the list and opens its plugins beside it, like the LES menu"),
                               Self.classic(.hidden))]),
        ]
    }

    private static func classic(_ placement: CategoryPlacement) -> (inout LauncherConfig) -> Void {
        { c in c.panelStyle = .list; c.panelList = PanelListSize(columns: 1, rows: 24); c.panelOverflow = .scroll; c.categoryPlacement = placement }
    }

    private func isActive(_ preset: Preset) -> Bool {
        preset.variants.isEmpty ? matches(preset.apply) : preset.variants.contains { matches($0.apply) }
    }

    private func matches(_ apply: (inout LauncherConfig) -> Void) -> Bool {
        var c = model.config
        apply(&c)
        let m = model.config
        return c.panelStyle == m.panelStyle && c.panelOverflow == m.panelOverflow && c.categoryPlacement == m.categoryPlacement
            && (m.panelStyle == .grid ? c.panelGrid == m.panelGrid : c.panelList == m.panelList)
    }

    private var presetsCard: some View {
        card(Loc.t("Layout-Vorlagen", "Layouts"), symbol: "rectangle.3.group") {
            HStack(spacing: DS.Space.m) {
                ForEach(presets) { preset in
                    let active = isActive(preset)
                    Button { preset.apply(&model.config) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: preset.symbol).font(.system(size: 18, weight: .medium))
                                .foregroundColor(active ? .accent : DS.textSecondary)
                            Text(preset.title).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                            Text(preset.subtitle).font(DS.Font.caption).foregroundColor(DS.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                            if !preset.variants.isEmpty {
                                HStack(spacing: 4) {
                                    ForEach(Array(preset.variants.enumerated()), id: \.offset) { _, variant in
                                        let on = matches(variant.apply)
                                        Button { variant.apply(&model.config) } label: {
                                            Text(variant.title).font(DS.Font.caption.weight(.semibold))
                                                .foregroundColor(on ? .onAccent : DS.textSecondary)
                                                .padding(.horizontal, 10).frame(height: 22)
                                                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Color.accent : DS.raised))
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .help(variant.help)
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }
                        .padding(DS.Space.m)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .plate(lit: active, radius: DS.Radius.m, filled: true)
                        .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).stroke(active ? Color.accent.opacity(0.7) : DS.hairline))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            caption(Loc.t("Ein Klick stellt alles unten passend ein. Danach kannst du jede Einstellung einzeln ändern.",
                          "One click sets everything below. You can still change each setting afterwards."))
        }
    }

    // MARK: Panel

    private var panelCard: some View {
        card(Loc.t("Panel", "Panel"), symbol: "square.grid.3x3") {
            row(Loc.t("Darstellung", "Layout"), Loc.t("Quadratische Pads im Raster oder Zeilen als Liste.", "Square pads in a grid, or rows in a list.")) {
                Picker("", selection: $model.config.panelStyle) {
                    Text(Loc.t("Raster", "Grid")).tag(PanelStyle.grid)
                    Text(Loc.t("Liste", "List")).tag(PanelStyle.list)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            divider
            row(Loc.t("Kategorien", "Categories"), model.config.categoryPlacement == .hidden
                ? Loc.t("Aus: jede Kategorie ist eine Zeile und öffnet ihre Plugins daneben (wie im LES-Menü).", "Off: each category is a row and opens its plugins beside it (like the LES menu).")
                : Loc.t("Als Tabs über den Einträgen oder als Spalte links daneben.", "Tabs above the entries, or a column beside them.")) {
                Picker("", selection: $model.config.categoryPlacement) {
                    Text(Loc.t("Oben", "Top")).tag(CategoryPlacement.top)
                    Text(Loc.t("Links", "Left")).tag(CategoryPlacement.left)
                    Text(Loc.t("Aus", "Off")).tag(CategoryPlacement.hidden)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            divider
            HStack(alignment: .center, spacing: DS.Space.l) {
                VStack(alignment: .leading, spacing: 2) {
                    let page = model.config.panelPage
                    Text(Loc.t("Größe", "Size")).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                    caption(model.config.panelStyle == .grid
                            ? Loc.t("\(page.size) Pads pro Seite. Die Tasten 1–9 wählen aus den ersten neun.",
                                    "\(page.size) pads per page. Keys 1–9 pick from the first nine.")
                            : Loc.t("\(page.rows) Einträge pro Spalte, \(page.columns) \(page.columns == 1 ? "Spalte" : "Spalten"). Die Tasten 1–9 laufen die erste Spalte hinunter. Passt eine Spalte nicht auf den Bildschirm, wird sie gekürzt.",
                                    "\(page.rows) entries per column, \(page.columns) \(page.columns == 1 ? "column" : "columns"). Keys 1–9 run down the first column. A column taller than the screen is cut to fit."))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: DS.Space.m)
                sizePreview
                VStack(alignment: .trailing, spacing: DS.Space.xs) {
                    if model.config.panelStyle == .grid {
                        sizeStepper(Loc.t("Spalten", "Columns"), value: $model.config.panelGrid.columns, range: PanelGridSize.range)
                        sizeStepper(Loc.t("Reihen", "Rows"), value: $model.config.panelGrid.rows, range: PanelGridSize.range)
                    } else {
                        sizeStepper(Loc.t("Spalten", "Columns"), value: $model.config.panelList.columns, range: PanelListSize.columnRange)
                        sizeStepper(Loc.t("Pro Spalte", "Per column"), value: $model.config.panelList.rows, range: PanelListSize.rowRange)
                        Slider(value: Binding(get: { Double(model.config.panelList.rows) },
                                              set: { model.config.panelList.rows = Int($0.rounded()) }),
                               in: Double(PanelListSize.rowRange.lowerBound)...Double(PanelListSize.rowRange.upperBound))
                            .frame(width: 150)
                            .controlSize(.small)
                            .help(Loc.t("Einträge pro Spalte (2–40)", "Entries per column (2–40)"))
                    }
                }
            }
            divider
            row(Loc.t("Mehr Einträge als eine Seite", "More entries than one page"),
                model.config.panelOverflow == .pages
                    ? Loc.t("Weitere Seiten: blättern mit Mausrad, Wischen oder am Rand.", "Further pages: turn with the scroll wheel, a swipe or the edges.")
                    : Loc.t("Eine durchgehende Liste, die du mit dem Mausrad scrollst.", "One continuous list you scroll with the wheel.")) {
                Picker("", selection: $model.config.panelOverflow) {
                    Text(Loc.t("Seiten", "Pages")).tag(PanelOverflow.pages)
                    Text(Loc.t("Scrollen", "Scroll")).tag(PanelOverflow.scroll)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
        }
    }

    private func sizeStepper(_ label: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        Stepper(value: value, in: range) {
            HStack(spacing: 6) {
                Text(label).font(DS.Font.secondary).foregroundColor(DS.textSecondary)
                Text("\(value.wrappedValue)").font(DS.Font.bodyStrong.monospacedDigit()).foregroundColor(DS.textPrimary)
                    .frame(minWidth: 18, alignment: .trailing)
            }
        }
        .fixedSize()
    }

    /// Tiny picture of one panel page: pads or list rows, the ones with keys 1–9 lit. Long columns are drawn squeezed.
    private var sizePreview: some View {
        let page = model.config.panelPage
        let isGrid = model.config.panelStyle == .grid
        let rowHeight: CGFloat = isGrid ? 7 : max(1.5, min(4, 66 / CGFloat(page.rows) - 1))
        return VStack(spacing: isGrid ? 2 : max(0.5, min(2, 66 / CGFloat(page.rows) - rowHeight))) {
            ForEach(0..<page.rows, id: \.self) { r in
                HStack(spacing: 2) {
                    ForEach(0..<page.columns, id: \.self) { c in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(page.slot(row: r, column: c) < 9 ? Color.accent.opacity(0.7) : DS.textTertiary.opacity(0.35))
                            .frame(width: isGrid ? 8 : 22, height: rowHeight)
                    }
                }
            }
            if model.config.panelOverflow == .scroll {
                Image(systemName: "arrow.down").font(.system(size: 8, weight: .bold)).foregroundColor(DS.textTertiary)
            }
        }
        .padding(6)
        .frame(minWidth: 84, minHeight: 64)
        .plate(lit: false, radius: DS.Radius.s, filled: true)
        .accessibilityHidden(true)
    }

    // MARK: Colours

    private enum BaseColor: CaseIterable {
        case accent, background, pads, text

        var title: String {
            switch self {
            case .accent: return Loc.t("Akzent", "Accent")
            case .background: return Loc.t("Hintergrund", "Background")
            case .pads: return Loc.t("Pads & Zeilen", "Pads & rows")
            case .text: return Loc.t("Text", "Text")
            }
        }

        var subtitle: String {
            switch self {
            case .accent: return Loc.t("Leuchtende Pads, offene Kategorie, Markierungen", "Lit pads, open category, highlights")
            case .background: return Loc.t("Panel, Schnellsuche, Einstellungen", "Panel, quick search, settings")
            case .pads: return Loc.t("Die Fläche jedes Eintrags", "The face of every entry")
            case .text: return Loc.t("Namen und Beschriftungen", "Names and labels")
            }
        }

        var keyPath: WritableKeyPath<ThemeColors, String?> {
            switch self {
            case .accent: return \.accent
            case .background: return \.background
            case .pads: return \.pads
            case .text: return \.text
            }
        }

        func themeDefault(_ theme: AppTheme) -> Color {
            let p = Palette.make(theme)
            switch self {
            case .accent: return p.accent
            case .background: return p.panelSurface
            case .pads: return p.panelRow
            case .text: return p.textPrimary
            }
        }
    }

    private var colorsCard: some View {
        card(Loc.t("Farben", "Colours"), symbol: "paintpalette") {
            row(Loc.t("Design", "Theme"), Loc.t("Die Grundlage. Darunter kannst du einzelne Farben ändern.", "The starting point. Change single colours below.")) {
                ThemeButton(theme: $model.config.theme).frame(width: 190)
            }
            ForEach(BaseColor.allCases, id: \.self) { base in
                divider
                baseColorRow(base)
            }
            if model.config.themeColors != nil {
                divider
                HStack {
                    Spacer()
                    Button(Loc.t("Alle Farben zurücksetzen", "Reset all colours")) { model.config.themeColors = nil }
                        .controlSize(.small)
                }
            }
        }
    }

    private func baseColorRow(_ base: BaseColor) -> some View {
        let own = model.config.themeColorSettings[keyPath: base.keyPath]
        let shown = own.flatMap(Palette.rgb).map { Color(nsColor: $0) } ?? base.themeDefault(model.config.theme)
        return row(base.title, base.subtitle) {
            HStack(spacing: DS.Space.s) {
                if own != nil {
                    Button { model.config.themeColorSettings[keyPath: base.keyPath] = nil } label: {
                        Image(systemName: "arrow.uturn.backward").font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.plain).foregroundColor(DS.textTertiary)
                    .help(Loc.t("Farbe des Designs verwenden", "Use the theme's colour"))
                }
                Button {
                    let start = own ?? NSColor(shown).usingColorSpace(.sRGB).map { ColorHex.format((Double($0.redComponent), Double($0.greenComponent), Double($0.blueComponent))) }
                    ColorWell.shared.open(initial: start, remember: false) { hex in
                        model.config.themeColorSettings[keyPath: base.keyPath] = hex
                    }
                } label: {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 5).fill(shown)
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(DS.hairline))
                            .frame(width: 34, height: 20)
                        Text(own ?? Loc.t("Design", "Theme")).font(DS.Font.caption.monospacedDigit()).foregroundColor(DS.textSecondary)
                            .frame(width: 64, alignment: .leading)
                        Image(systemName: "eyedropper").font(.system(size: 11)).foregroundColor(DS.textTertiary)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: DS.Radius.s).fill(DS.raised))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Loc.t("Farbe wählen", "Choose a colour"))
            }
        }
    }

    private var customColorsCard: some View {
        card(Loc.t("Eigene Farben", "Your colours"), symbol: "eyedropper.halffull") {
            caption(Loc.t("Erscheinen im Farbmenü von Einträgen, Ordnern und Kategorien unter den fertigen Farben. Rechtsklick entfernt eine Farbe.",
                          "Show up in the colour menu of entries, folders and categories, below the ready-made colours. Right-click to remove one."))
            HStack(spacing: 8) {
                ForEach(model.config.customColors, id: \.self) { hex in
                    Circle().fill(Palette.rgb(hex).map { Color(nsColor: $0) } ?? .clear)
                        .overlay(Circle().strokeBorder(DS.hairline))
                        .frame(width: 24, height: 24)
                        .help(hex)
                        .contextMenu {
                            Button(Loc.t("Farbe entfernen", "Remove colour"), role: .destructive) { model.config.removeCustomColor(hex) }
                        }
                }
                Button {
                    ColorWell.shared.open(initial: nil, remember: true) { _ in }
                } label: {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundColor(DS.textSecondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().strokeBorder(DS.hairline, style: StrokeStyle(lineWidth: 1, dash: [3])))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(Loc.t("Eigene Farbe hinzufügen", "Add a colour of your own"))
                Spacer()
            }
        }
    }

    // MARK: Building blocks

    private func row<Trailing: View>(_ title: String, _ subtitle: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .center, spacing: DS.Space.l) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                caption(subtitle).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: DS.Space.m)
            trailing()
        }
    }

    private func card<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Label { Text(title).font(DS.Font.sectionTitle).foregroundColor(DS.textPrimary) } icon: { Image(systemName: symbol).foregroundColor(.accent) }
            VStack(alignment: .leading, spacing: DS.Space.m) { content() }
                .padding(DS.Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .plate(lit: false, radius: DS.Radius.l, filled: true)
        }
    }

    private var divider: some View { Rectangle().fill(DS.hairline).frame(height: 1) }
    private func caption(_ text: String) -> some View { Text(text).font(DS.Font.caption).foregroundColor(DS.textTertiary) }
}
