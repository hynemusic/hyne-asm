import AppKit
import SwiftUI
import HMLauncherCore

/// Settings page "Appearance": the theme, how the panel is laid out (ready-made layouts, grid or list, entries per column,
/// pages or scrolling, where the categories sit), the theme's base colours, and the user's own colour labels.
struct AppearancePage: View {
    @ObservedObject var model: AppModel
    @State private var customPalette = false
    @State private var savingPalette = false
    @State private var paletteName = ""
    @State private var paletteStart = "#0B3D91"
    @State private var paletteEnd = "#F472B6"

    var body: some View {
        PageContainer(title: SettingsPage.appearance.title,
                      subtitle: Loc.t("Bau dir dein Panel: Raster oder lange Liste, so viele Einträge pro Spalte wie du willst, deine Farben.",
                                      "Make the panel yours: a grid or a long list, as many entries per column as you like, your colours."),
                      maxWidth: 780) { EmptyView() } content: {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                if Dev.env("HM_CUSTOMIZE_COLORS") != nil {   // developer aid: colour cards first, for screenshots
                    menuColorsCard
                    colorsCard
                } else {
                    themeCard
                    presetsCard
                    panelCard
                    colorsCard
                    menuColorsCard
                }
            }
            .padding(.bottom, DS.Space.l)
        }
    }

    // MARK: Theme

    private var themeCard: some View {
        SettingsCard(Loc.t("Design", "Theme"), symbol: "circle.lefthalf.filled", setting: .theme) {
            HStack(spacing: DS.Space.s) {
                ForEach(AppTheme.allCases, id: \.self) { theme in
                    let chosen = theme == model.config.theme, palette = Palette.make(theme)
                    Button { model.config.theme = theme } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ThemeSwatch(palette: palette).frame(height: 62)
                            Text(theme.title).font(.system(size: 13, weight: .semibold, design: palette.displayDesign))
                                .foregroundColor(chosen ? DS.textPrimary : DS.textSecondary).lineLimit(1)
                        }
                        .padding(DS.Space.s)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .plate(lit: chosen, radius: DS.Radius.m, filled: true)
                        .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).stroke(chosen ? Color.accent.opacity(0.7) : DS.hairline))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(theme.subtitle)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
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
                              ("LES", Loc.t("Ohne Kategorien: nur Favoriten als eine lange Liste, Ordner darin öffnen sich daneben, wie im LES-Menü",
                                            "No categories: Favorites only, one long list whose folders open beside it, like the LES menu"),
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
        SettingsCard(Loc.t("Layout-Vorlagen", "Layouts"), symbol: "rectangle.3.group", setting: .layouts) {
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
            SettingsCaption(Loc.t("Ein Klick stellt alles unten passend ein. Danach kannst du jede Einstellung einzeln ändern.",
                          "One click sets everything below. You can still change each setting afterwards."))
        }
    }

    // MARK: Panel

    private var panelCard: some View {
        SettingsCard(Loc.t("Panel", "Panel"), symbol: "square.grid.3x3") {
            SettingsRow(Loc.t("Darstellung", "Layout"), Loc.t("Quadratische Pads im Raster oder Zeilen als Liste.", "Square pads in a grid, or rows in a list."), setting: .panelStyle) {
                Picker("", selection: $model.config.panelStyle) {
                    Text(Loc.t("Raster", "Grid")).tag(PanelStyle.grid)
                    Text(Loc.t("Liste", "List")).tag(PanelStyle.list)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            SettingsDivider()
            SettingsRow(Loc.t("Kategorien", "Categories"), model.config.categoryPlacement == .hidden
                ? Loc.t("Aus: das Panel zeigt nur Favoriten, wie das LES-Menü. Mit Ordnern in Favoriten baust du Tiefe. Die Suche findet weiter alles.", "Off: the panel shows Favorites only, like the LES menu. Folders in Favorites add depth. The search still finds everything.")
                : Loc.t("Als Tabs über den Einträgen oder als Spalte links daneben.", "Tabs above the entries, or a column beside them."), setting: .categoryPlacement) {
                Picker("", selection: $model.config.categoryPlacement) {
                    Text(Loc.t("Oben", "Top")).tag(CategoryPlacement.top)
                    Text(Loc.t("Links", "Left")).tag(CategoryPlacement.left)
                    Text(Loc.t("Aus", "Off")).tag(CategoryPlacement.hidden)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if model.config.categoryPlacement == .hidden {
                NoticeBox(title: Loc.t("LES-Modus: nur Favoriten", "LES mode: Favorites only"),
                          text: Loc.t("Das Panel zeigt nur die Kategorie Favoriten als eine lange Liste. Die anderen Kategorien sind solange deaktiviert (in der Bibliothek ausgegraut), bleiben aber erhalten. Lege Ordner in Favoriten an, um der Liste Tiefe zu geben. Die Suche findet weiter alle Plugins.",
                                      "The panel shows only the Favorites category, as one long list. The other categories are disabled meanwhile (greyed out in the Library) but kept. Create folders in Favorites to give the list depth. The search still finds every plugin."))
            }
            SettingsDivider()
            HStack(alignment: .center, spacing: DS.Space.l) {
                VStack(alignment: .leading, spacing: 2) {
                    let page = model.config.panelPage
                    Text(Loc.t("Größe", "Size")).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                    SettingsCaption(model.config.panelStyle == .grid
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
            .setting(.panelCount)
            SettingsDivider()
            sizeSlider(Loc.t("Höhe der Einträge", "Entry height"),
                       Loc.t("Wie hoch jeder Eintrag im Panel ist. Unter \(Int(PanelSize.compactHeight)) wird die Liste kompakt: der Farbstreifen wandert nach rechts, der Rahmen wird schlanker.", "How tall each entry in the panel is. Below \(Int(PanelSize.compactHeight)) the list turns compact: the colour stripe moves to the right, the frame gets slimmer."),
                       setting: .entryHeight, value: model.config.panelSize.itemHeight, range: PanelSize.heightRange, defaultValue: PanelSize.default.itemHeight) {
                model.config.panelSize = PanelSize(columnWidth: model.config.panelSize.columnWidth, itemHeight: $0)
            }
            SettingsDivider()
            sizeSlider(Loc.t("Breite", "Width"),
                       Loc.t("Breite einer Spalte (Raster: drei Pads). Geht auch mit dem Griff unten rechts im Panel.", "Width of a column (grid: three pads). Also with the grip at the bottom right of the panel."),
                       setting: .panelWidth, value: model.config.panelSize.columnWidth, range: PanelSize.widthRange, defaultValue: PanelSize.default.columnWidth) {
                model.config.panelSize = PanelSize(columnWidth: $0, itemHeight: model.config.panelSize.itemHeight)
            }
            SettingsDivider()
            SettingsRow(Loc.t("Mehr Einträge als eine Seite", "More entries than one page"),
                model.config.panelOverflow == .pages
                    ? Loc.t("Weitere Seiten: blättern mit Mausrad, Wischen oder am Rand.", "Further pages: turn with the scroll wheel, a swipe or the edges.")
                    : Loc.t("Eine durchgehende Liste, die du mit dem Mausrad scrollst.", "One continuous list you scroll with the wheel."), setting: .panelOverflow) {
                Picker("", selection: $model.config.panelOverflow) {
                    Text(Loc.t("Seiten", "Pages")).tag(PanelOverflow.pages)
                    Text(Loc.t("Scrollen", "Scroll")).tag(PanelOverflow.scroll)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
        }
    }

    private func sizeSlider(_ title: String, _ subtitle: String, setting: SettingID, value: Double, range: ClosedRange<Double>, defaultValue: Double,
                            set: @escaping (Double) -> Void) -> some View {
        SettingsRow(title, subtitle, setting: setting) {
            HStack(spacing: DS.Space.s) {
                Button(Loc.t("Standard", "Default")) { set(defaultValue) }
                    .controlSize(.small)
                    .disabled(value == defaultValue)
                    .help(Loc.t("Auf \(Int(defaultValue)) zurücksetzen", "Reset to \(Int(defaultValue))"))
                Slider(value: Binding(get: { value }, set: { set($0.rounded()) }), in: range).frame(width: 170).controlSize(.small)
                Text("\(Int(value))").font(DS.Font.bodyStrong.monospacedDigit()).foregroundColor(DS.textPrimary).frame(width: 30, alignment: .trailing)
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
        SettingsCard(Loc.t("Farben", "Colours"), symbol: "paintpalette", setting: .themeColors) {
            SettingsCaption(Loc.t("Ändert einzelne Farben des Designs „\(model.config.theme.title)“.", "Changes single colours of the theme “\(model.config.theme.title)”."))
            ForEach(BaseColor.allCases, id: \.self) { base in
                SettingsDivider()
                baseColorRow(base)
            }
            if model.config.themeColors != nil {
                SettingsDivider()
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
        return SettingsRow(base.title, base.subtitle) {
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
                    ColorWell.shared.open(initial: start, onChange: { hex in
                        model.config.themeColorSettings[keyPath: base.keyPath] = hex
                    })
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

    /// Ready-made colour sets: picking one recolours and renames the nine built-in colours (own colours stay).
    private var paletteChooser: some View {
        let saved = model.config.activeSavedPalette
        let active = saved ?? model.config.activeColorPreset
        return VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack {
                Text(Loc.t("Palette", "Palette")).font(DS.Font.bodyStrong).foregroundColor(DS.textPrimary)
                Spacer()
                Button { paletteName = ""; savingPalette = true } label: {
                    Label(Loc.t("Palette speichern …", "Save palette …"), systemImage: "square.and.arrow.down")
                }
                .controlSize(.small)
                .disabled(active != nil)
                .help(active != nil ? Loc.t("Ändere zuerst Farben oder Namen, dann kannst du sie als eigene Palette speichern.",
                                            "Change colours or names first, then save them as a palette of your own.")
                                    : Loc.t("Die aktuellen neun Grundfarben (Namen und Farben) als Palette speichern", "Save the current nine base colours (names and colours) as a palette"))
                .popover(isPresented: $savingPalette, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: DS.Space.s) {
                        Text(Loc.t("Palette speichern", "Save palette")).font(DS.Font.bodyStrong)
                        TextField(Loc.t("Name, z. B. Meine Drums", "Name, e.g. My drums"), text: $paletteName)
                            .textFieldStyle(.roundedBorder).frame(width: 220)
                            .onSubmit(savePalette)
                        HStack {
                            Spacer()
                            Button(Loc.t("Speichern", "Save"), action: savePalette)
                                .keyboardShortcut(.defaultAction)
                                .disabled(paletteName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    .padding(DS.Space.m)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: DS.Space.s)], alignment: .leading, spacing: DS.Space.s) {
                ForEach(model.config.savedPalettes) { palette in
                    let on = palette.id == saved
                    Button { model.config.applySavedPalette(palette.id) } label: {
                        paletteTile(name: palette.name, hexes: palette.colors.map(\.hex), on: on, icon: "bookmark.fill")
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("Deine gespeicherte Palette. Rechtsklick zum Löschen.", "Your saved palette. Right-click to delete."))
                    .contextMenu {
                        Button(Loc.t("Mit aktuellen Farben überschreiben", "Overwrite with the current colours")) {
                            model.config.savePalette(named: palette.name)
                        }
                        Button(Loc.t("Palette löschen", "Delete palette"), role: .destructive) { model.config.removeSavedPalette(palette.id) }
                    }
                }
                ForEach(ColorPreset.all) { preset in
                    let on = preset.id == active
                    Button { model.config.applyColorPreset(preset.id) } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 0) {
                                ForEach(Array(preset.colors.enumerated()), id: \.offset) { _, c in
                                    Rectangle().fill(Palette.rgb(c.hex).map { Color(nsColor: $0) } ?? .clear)
                                }
                            }
                            .frame(height: 18)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            Text(preset.name).font(DS.Font.caption.weight(.semibold)).foregroundColor(on ? DS.textPrimary : DS.textSecondary)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .plate(lit: on, radius: DS.Radius.m, filled: true)
                        .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).stroke(on ? Color.accent.opacity(0.7) : DS.hairline))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("Färbt und benennt die neun Grundfarben neu. Deine eigenen Farben bleiben.",
                                "Recolours and renames the nine base colours. Your own colours stay."))
                }
                Button { customPalette = true } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        LinearGradient(colors: [Color(nsColor: Palette.rgb(paletteStart) ?? .blue), Color(nsColor: Palette.rgb(paletteEnd) ?? .purple)],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(height: 18).clipShape(RoundedRectangle(cornerRadius: 4))
                            .overlay(Image(systemName: "plus").font(.system(size: 10, weight: .bold)).foregroundColor(.white))
                        Text(Loc.t("Eigene …", "Custom …")).font(DS.Font.caption.weight(.semibold))
                            .foregroundColor(active == nil ? DS.textPrimary : DS.textSecondary)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .plate(lit: active == nil, radius: DS.Radius.m, filled: true)
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).stroke(active == nil ? Color.accent.opacity(0.7) : DS.hairline))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Loc.t("Eigene Palette: Verlauf aus Start- und Endfarbe, oder aus einer Datei laden", "Your own palette: a fade from a start to an end colour, or load one from a file"))
                // A sheet, not a popover: the colour picker window opens next to it and must not close it.
                .sheet(isPresented: $customPalette) {
                    CustomPaletteEditor(start: $paletteStart, end: $paletteEnd, onApply: { colors in
                        model.config.applyCustomPalette(colors)
                        customPalette = false
                    }, onCancel: { customPalette = false })
                    .themedColorScheme()
                }
            }
        }
    }

    private func savePalette() {
        guard model.config.savePalette(named: paletteName) != nil else { return }
        savingPalette = false
    }

    private func paletteTile(name: String, hexes: [String], on: Bool, icon: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 0) {
                ForEach(Array(hexes.enumerated()), id: \.offset) { _, hex in
                    Rectangle().fill(Palette.rgb(hex).map { Color(nsColor: $0) } ?? .clear)
                }
            }
            .frame(height: 18)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.system(size: 9)).foregroundColor(.accent) }
                Text(name).font(DS.Font.caption.weight(.semibold)).foregroundColor(on ? DS.textPrimary : DS.textSecondary).lineLimit(1)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(lit: on, radius: DS.Radius.m, filled: true)
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).stroke(on ? Color.accent.opacity(0.7) : DS.hairline))
        .contentShape(Rectangle())
    }

    /// The colours of the right-click colour menu, in menu order: rename them, change their colour, add, remove, sort.
    /// Entries and categories keep pointing at the same colour, so a change shows everywhere it is used.
    private var menuColorsCard: some View {
        let labels = model.config.labelList
        return SettingsCard(Loc.t("Farben im Rechtsklick-Menü", "Colours in the right-click menu"), symbol: "eyedropper.halffull", setting: .menuColors) {
            paletteChooser
            SettingsDivider()
            SettingsCaption(Loc.t("Genau diese Farben stehen im Farbmenü von Einträgen, Ordnern und Kategorien. Ändere Namen und Farbe: alles, was die Farbe trägt, ändert sich mit.",
                          "Exactly these colours are in the colour menu of entries, folders and categories. Change a name or a colour and everything using it follows."))
            VStack(spacing: 0) {
                ForEach(Array(labels.enumerated()), id: \.element.id) { i, label in
                    if i > 0 { SettingsDivider() }
                    ColorLabelRow(label: label, isFirst: i == 0, isLast: i == labels.count - 1,
                                  onRename: { model.config.updateColorLabel(label.id, name: $0) },
                                  onColor: { model.config.updateColorLabel(label.id, hex: $0) },
                                  onMove: { model.config.moveColorLabel(label.id, by: $0) },
                                  onRemove: { model.config.removeColorLabel(label.id) })
                }
            }
            HStack(spacing: DS.Space.s) {
                Button {
                    guard let id = model.config.addColorLabel(hex: "#FF8C1A", name: Loc.t("Neue Farbe", "New colour")) else { return }
                    ColorWell.shared.open(initial: "#FF8C1A", onChange: { model.config.updateColorLabel(id, hex: $0) })
                } label: { Label(Loc.t("Farbe hinzufügen", "Add colour"), systemImage: "plus") }
                Spacer()
                if model.config.colorLabels != nil {
                    Button(Loc.t("Standardfarben wiederherstellen", "Restore default colours")) { model.config.resetColorLabels() }
                }
            }
            .controlSize(.small)
        }
    }
}

/// One colour of the menu: swatch (opens the colour picker), its name (edit in place), move up / down, remove.
private struct ColorLabelRow: View {
    let label: ColorLabel
    let isFirst: Bool
    let isLast: Bool
    let onRename: (String) -> Void
    let onColor: (String) -> Void
    let onMove: (Int) -> Void
    let onRemove: () -> Void
    @State private var name = ""
    @FocusState private var editing: Bool

    var body: some View {
        HStack(spacing: DS.Space.m) {
            Button {
                ColorWell.shared.open(initial: label.hex, onChange: onColor)
            } label: {
                Circle().fill(Palette.rgb(label.hex).map { Color(nsColor: $0) } ?? .clear)
                    .overlay(Circle().strokeBorder(DS.hairline))
                    .frame(width: 22, height: 22)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(Loc.t("Farbe ändern", "Change colour"))
            TextField(Loc.t("Name", "Name"), text: $name)
                .textFieldStyle(.plain)
                .font(DS.Font.body)
                .focused($editing)
                .onSubmit { commit() }
                .onChange(of: editing) { focused in if !focused { commit() } }
            Text(label.hex).font(DS.Font.caption.monospacedDigit()).foregroundColor(DS.textTertiary)
            IconButton(symbol: "chevron.up", help: Loc.t("Nach oben", "Move up")) { onMove(-1) }.disabled(isFirst)
            IconButton(symbol: "chevron.down", help: Loc.t("Nach unten", "Move down")) { onMove(1) }.disabled(isLast)
            IconButton(symbol: "trash", help: Loc.t("Farbe entfernen (Einträge mit dieser Farbe verlieren sie)", "Remove colour (entries with it lose it)"), action: onRemove)
        }
        .frame(height: 38)
        .onAppear { name = label.name }
        .onChange(of: label.name) { name = $0 }
    }

    private func commit() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { name = label.name } else if trimmed != label.name { onRename(trimmed) }
    }
}

/// "Custom palette": the nine base colours spread along a fade from a start to an end colour, or taken from a
/// palette file (hex codes, GIMP .gpl, any text with "#RRGGBB" in it).
private struct CustomPaletteEditor: View {
    @Binding var start: String
    @Binding var end: String
    let onApply: ([String]) -> Void
    let onCancel: () -> Void
    @State private var fromFile: [String]?
    @State private var fileName: String?
    @State private var fileError = false

    private var preview: [String] {
        if let fromFile { return fromFile.count >= 9 ? Array(fromFile.prefix(9)) : ColorHex.spread(fromFile, count: 9) }
        return ColorHex.spread([start, end], count: 9)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text(Loc.t("Eigene Palette", "Custom palette")).font(DS.Font.columnTitle).foregroundColor(DS.textPrimary)
            HStack(spacing: DS.Space.m) {
                colorButton(Loc.t("Start", "Start"), $start)
                Image(systemName: "arrow.right").foregroundColor(DS.textTertiary)
                colorButton(Loc.t("Ende", "End"), $end)
                Spacer()
            }
            .opacity(fromFile == nil ? 1 : 0.4)
            HStack(spacing: DS.Space.s) {
                Button {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = false
                    panel.message = Loc.t("Palette wählen: Textdatei mit Hex-Codes, GIMP-Palette (.gpl) …", "Choose a palette: a text file with hex codes, a GIMP palette (.gpl) …")
                    guard panel.runModal() == .OK, let url = panel.url else { return }
                    let text = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) ?? ""
                    let colors = ColorHex.extract(from: text)
                    if colors.count >= 2 { fromFile = colors; fileName = url.lastPathComponent; fileError = false } else { fileError = true }
                } label: { Label(Loc.t("Aus Datei laden …", "Load from file …"), systemImage: "square.and.arrow.down") }
                if let fileName {
                    Text(fileName).font(DS.Font.caption).foregroundColor(DS.textSecondary).lineLimit(1)
                    Button { fromFile = nil; self.fileName = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundColor(DS.textTertiary)
                }
            }
            .controlSize(.small)
            if fileError {
                Text(Loc.t("In der Datei stehen keine zwei Farben (#RRGGBB).", "The file holds fewer than two colours (#RRGGBB)."))
                    .font(DS.Font.caption).foregroundColor(DS.warning)
            }
            HStack(spacing: 0) {
                ForEach(Array(preview.enumerated()), id: \.offset) { _, hex in
                    Rectangle().fill(Palette.rgb(hex).map { Color(nsColor: $0) } ?? .clear)
                }
            }
            .frame(height: 28)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            Text(Loc.t("Die neun Grundfarben bekommen diese Töne (deine eigenen Farben bleiben).", "The nine base colours take these shades (your own colours stay)."))
                .font(DS.Font.caption).foregroundColor(DS.textTertiary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(Loc.t("Abbrechen", "Cancel"), action: onCancel).keyboardShortcut(.cancelAction)
                Button(Loc.t("Übernehmen", "Apply")) { onApply(fromFile ?? [start, end]) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(DS.Space.l)
        .frame(width: 380)
        .background(DS.surface)
    }

    private func colorButton(_ title: String, _ value: Binding<String>) -> some View {
        Button {
            ColorWell.shared.open(initial: value.wrappedValue, onChange: { value.wrappedValue = $0 })
        } label: {
            HStack(spacing: 6) {
                Circle().fill(Palette.rgb(value.wrappedValue).map { Color(nsColor: $0) } ?? .clear)
                    .overlay(Circle().strokeBorder(DS.hairline)).frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(DS.Font.caption).foregroundColor(DS.textTertiary)
                    Text(value.wrappedValue).font(DS.Font.caption.monospacedDigit()).foregroundColor(DS.textPrimary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(fromFile != nil)
    }
}
