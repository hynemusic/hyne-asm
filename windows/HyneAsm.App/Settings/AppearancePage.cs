using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>Page "Appearance" (like the Mac's AppearancePage.swift): the theme, ready-made layouts, grid or list, entries per column
/// (up to 40), pages or scrolling, where the categories sit, the theme's base colours, and the user's own colours.</summary>
sealed class AppearancePage : Page
{
    public AppearancePage(AppModel model, SettingsWindow window) : base(model, window) { }

    /// <summary>A ready-made layout; <c>Variants</c> are buttons inside the tile (the first is what a click on the tile applies).</summary>
    sealed record Preset(string Title, string Subtitle, string Glyph, Action<LauncherConfig> Apply, (string Title, string Tip, Action<LauncherConfig> Apply)[]? Variants = null);

    static Action<LauncherConfig> Classic(CategoryPlacement placement) => c =>
        { c.PanelStyle = PanelStyle.List; c.PanelList = new PanelListSize(1, 24); c.PanelOverflow = PanelOverflow.Scroll; c.CategoryPlacement = placement; };

    static IReadOnlyList<Preset> Presets => new Preset[]
    {
        new(Loc.T("Pads", "Pads"), Loc.T("3 × 3 Raster, Seiten", "3 × 3 grid, pages"), "\uE80A", c =>
            { c.PanelStyle = PanelStyle.Grid; c.PanelGrid = new PanelGridSize(3, 3); c.PanelOverflow = PanelOverflow.Pages; c.CategoryPlacement = CategoryPlacement.Top; }),
        new(Loc.T("Liste", "List"), Loc.T("2 Spalten à 9, Seiten", "2 columns of 9, pages"), "\uE8FD", c =>
            { c.PanelStyle = PanelStyle.List; c.PanelList = new PanelListSize(2, 9); c.PanelOverflow = PanelOverflow.Pages; c.CategoryPlacement = CategoryPlacement.Top; }),
        new(Loc.T("Klassische Liste", "Classic list"), Loc.T("1 lange Spalte, scrollt", "1 long column, scrolls"), "\uE8A0", Classic(CategoryPlacement.Left), new[]
        {
            (Loc.T("Klassisch", "Classic"), Loc.T("Kategorien als Spalte links", "Categories as a column on the left"), Classic(CategoryPlacement.Left)),
            ("LES", Loc.T("Ohne Kategorien: nur Favoriten als eine lange Liste, Ordner darin öffnen sich daneben, wie im LES-Menü",
                          "No categories: Favorites only, one long list whose folders open beside it, like the LES menu"), Classic(CategoryPlacement.Hidden)),
        }),
    };

    bool IsActive(Preset p) => p.Variants is { } v ? v.Any(x => Matches(x.Apply)) : Matches(p.Apply);

    bool Matches(Action<LauncherConfig> apply)
    {
        var m = Model.Config;
        var (style, grid, list, overflow, placement) = (m.PanelStyle, m.PanelGrid, m.PanelList, m.PanelOverflow, m.CategoryPlacement);
        apply(m);
        var same = m.PanelStyle == style && m.PanelOverflow == overflow && m.CategoryPlacement == placement
            && (style == PanelStyle.Grid ? m.PanelGrid == grid : m.PanelList == list);
        (m.PanelStyle, m.PanelGrid, m.PanelList, m.PanelOverflow, m.CategoryPlacement) = (style, grid, list, overflow, placement);
        return same;
    }

    public override UIElement Build()
    {
        var c = Model.Config;
        var panel = new StackPanel();
        panel.Children.Add(UI.PageHeader(SettingsPage.Appearance.Title(),
            Loc.T("Bau dir dein Panel: Raster oder lange Liste, so viele Einträge pro Spalte wie du willst, deine Farben.",
                  "Make the panel yours: a grid or a long list, as many entries per column as you like, your colours.")));

        // Theme
        panel.Children.Add(UI.GroupHeader("\uE771", Loc.T("Design", "Theme")));
        var themes = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1 };
        foreach (var theme in Enum.GetValues<AppTheme>()) themes.Children.Add(ThemeTile(theme));
        panel.Children.Add(themes.Setting(SettingID.Theme));

        // Ready-made layouts
        panel.Children.Add(UI.GroupHeader("\uE8A9", Loc.T("Layout-Vorlagen", "Layouts"),
            Loc.T("Ein Klick stellt alles unten passend ein. Danach kannst du jede Einstellung einzeln ändern.", "One click sets everything below. You can still change each setting afterwards.")));
        var presets = new System.Windows.Controls.Primitives.UniformGrid { Columns = 3 };
        foreach (var preset in Presets)
        {
            var active = IsActive(preset);
            var stack = new StackPanel();
            stack.Children.Add(new TextBlock { Text = preset.Glyph, FontFamily = Theme.Icons, FontSize = 18, Foreground = active ? Theme.Accent : Theme.TextSecondary, Margin = new Thickness(0, 0, 0, 8) });
            stack.Children.Add(UI.Text(preset.Title, 14.5, weight: FontWeights.SemiBold));
            stack.Children.Add(UI.Text(preset.Subtitle, 12, Theme.TextTertiary, wrap: true));
            if (preset.Variants is { } variants)
            {
                var buttons = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 8, 0, 0) };
                foreach (var variant in variants)
                {
                    var on = Matches(variant.Apply);
                    var b = new Border
                    {
                        Padding = new Thickness(10, 3, 10, 3), Margin = new Thickness(0, 0, 4, 0), CornerRadius = new CornerRadius(Theme.Radius(6)), Cursor = Cursors.Hand,
                        Background = on ? Theme.Accent : UI.Hover, ToolTip = variant.Tip,
                        Child = UI.Text(variant.Title, 12, on ? Theme.OnAccent : Theme.TextSecondary, FontWeights.SemiBold),
                    };
                    var apply = variant.Apply;
                    b.MouseLeftButtonUp += (_, e) => { e.Handled = true; apply(c); Changed(); };
                    buttons.Children.Add(b);
                }
                stack.Children.Add(buttons);
            }
            var tile = new Border
            {
                Child = stack, Padding = new Thickness(14, 12, 14, 12), Margin = new Thickness(0, 0, 10, 0), CornerRadius = new CornerRadius(Theme.Radius(10)),
                Background = UI.Raised, BorderBrush = active ? Theme.Accent : Theme.Stroke, BorderThickness = new Thickness(active ? 1.5 : 1), Cursor = Cursors.Hand,
            };
            if (active) UI.Glow(tile);
            tile.MouseEnter += (_, _) => tile.Background = UI.Hover;
            tile.MouseLeave += (_, _) => tile.Background = UI.Raised;
            tile.MouseLeftButtonUp += (_, _) => { preset.Apply(c); Changed(); };
            presets.Children.Add(tile);
        }
        panel.Children.Add(presets.Setting(SettingID.Layouts));

        // Panel
        panel.Children.Add(UI.GroupHeader("\uE80A", Loc.T("Panel", "Panel")));
        var page = c.PanelPage;
        var sizeText = c.PanelStyle == PanelStyle.Grid
            ? Loc.T($"{page.Size} Pads pro Seite. Tasten 1–9 gelten für den ersten 3×3-Block.", $"{page.Size} pads per page. Keys 1–9 go to the first 3×3 block.")
            : Loc.T($"{page.Rows} Einträge pro Spalte, {page.Columns} {(page.Columns == 1 ? "Spalte" : "Spalten")}. Tasten 1–9 laufen die erste Spalte hinunter. Passt eine Spalte nicht auf den Bildschirm, wird sie gekürzt.",
                    $"{page.Rows} entries per column, {page.Columns} {(page.Columns == 1 ? "column" : "columns")}. Keys 1–9 run down the first column. A column taller than the screen is cut to fit.");
        var steppers = new StackPanel();
        if (c.PanelStyle == PanelStyle.Grid)
        {
            steppers.Children.Add(UI.Stepper(Loc.T("Spalten", "Columns"), c.PanelGrid.Columns, PanelGridSize.Range.Lower, PanelGridSize.Range.Upper, v => { c.PanelGrid = new PanelGridSize(v, c.PanelGrid.Rows); Changed(); }));
            steppers.Children.Add(UI.Stepper(Loc.T("Reihen", "Rows"), c.PanelGrid.Rows, PanelGridSize.Range.Lower, PanelGridSize.Range.Upper, v => { c.PanelGrid = new PanelGridSize(c.PanelGrid.Columns, v); Changed(); }));
        }
        else
        {
            steppers.Children.Add(UI.Stepper(Loc.T("Spalten", "Columns"), c.PanelList.Columns, PanelListSize.ColumnRange.Lower, PanelListSize.ColumnRange.Upper, v => { c.PanelList = new PanelListSize(v, c.PanelList.Rows); Changed(); }));
            steppers.Children.Add(UI.Stepper(Loc.T("Pro Spalte", "Per column"), c.PanelList.Rows, PanelListSize.RowRange.Lower, PanelListSize.RowRange.Upper, v => { c.PanelList = new PanelListSize(c.PanelList.Columns, v); Changed(); }));
            var slider = new Slider
            {
                Minimum = PanelListSize.RowRange.Lower, Maximum = PanelListSize.RowRange.Upper, Value = c.PanelList.Rows, Width = 170,
                IsSnapToTickEnabled = true, TickFrequency = 1, Margin = new Thickness(0, 6, 0, 0),
                ToolTip = Loc.T("Einträge pro Spalte (2–40)", "Entries per column (2–40)"),
            };
            // Saved when let go (a redraw while dragging would drop the slider).
            slider.PreviewMouseLeftButtonUp += (_, _) => { if ((int)slider.Value != c.PanelList.Rows) { c.PanelList = new PanelListSize(c.PanelList.Columns, (int)slider.Value); Changed(); } };
            slider.KeyUp += (_, _) => { if ((int)slider.Value != c.PanelList.Rows) { c.PanelList = new PanelListSize(c.PanelList.Columns, (int)slider.Value); Changed(); } };
            steppers.Children.Add(slider);
        }
        var size = new StackPanel { Orientation = Orientation.Horizontal };
        size.Children.Add(SizePreview(c));
        steppers.Margin = new Thickness(16, 0, 0, 0);
        size.Children.Add(steppers);
        var s = c.PanelSize;
        var entry = new StackPanel();
        var resetSize = UI.SmallButton(Loc.T("Standard", "Default"), () => { c.PanelSize = PanelSize.Default; Changed(); });
        resetSize.ToolTip = Loc.T($"Breite {PanelSize.Default.ColumnWidth:0}, Höhe {PanelSize.Default.ItemHeight:0}", $"Width {PanelSize.Default.ColumnWidth:0}, height {PanelSize.Default.ItemHeight:0}");
        resetSize.HorizontalAlignment = HorizontalAlignment.Right;
        resetSize.Margin = new Thickness(0, 6, 0, 0);
        resetSize.IsEnabled = c.PanelSize != PanelSize.Default;
        resetSize.Opacity = resetSize.IsEnabled ? 1 : 0.4;
        entry.Children.Add(SizeSlider(Loc.T("Breite", "Width"), s.ColumnWidth, PanelSize.WidthRange, v => new PanelSize(v, c.PanelSize.ItemHeight)).Setting(SettingID.PanelWidth));
        entry.Children.Add(SizeSlider(Loc.T("Höhe", "Height"), s.ItemHeight, PanelSize.HeightRange, v => new PanelSize(c.PanelSize.ColumnWidth, v)).Setting(SettingID.EntryHeight));
        entry.Children.Add(resetSize);
        panel.Children.Add(UI.Card(
            UI.Row(Loc.T("Darstellung", "Layout"), Loc.T("Quadratische Pads im Raster oder Zeilen als Liste.", "Square pads in a grid, or rows in a list."),
                UI.Segmented(new[] { (Loc.T("Raster", "Grid"), PanelStyle.Grid), (Loc.T("Liste", "List"), PanelStyle.List) }, c.PanelStyle, v => { c.PanelStyle = v; Changed(); })).Setting(SettingID.PanelStyle),
            UI.Row(Loc.T("Kategorien", "Categories"), c.CategoryPlacement == CategoryPlacement.Hidden
                    ? Loc.T("Aus: das Panel zeigt nur Favoriten, wie das LES-Menü. Mit Ordnern in Favoriten baust du Tiefe. Die Suche findet weiter alles.", "Off: the panel shows Favorites only, like the LES menu. Folders in Favorites add depth. The search still finds everything.")
                    : Loc.T("Als Tabs über den Einträgen oder als Spalte links daneben.", "Tabs above the entries, or a column beside them."),
                UI.Segmented(new[] { (Loc.T("Oben", "Top"), CategoryPlacement.Top), (Loc.T("Links", "Left"), CategoryPlacement.Left), (Loc.T("Aus", "Off"), CategoryPlacement.Hidden) }, c.CategoryPlacement, v => { c.CategoryPlacement = v; Changed(); })).Setting(SettingID.CategoryPlacement),
            UI.Row(Loc.T("Größe", "Size"), sizeText, size, minHeight: 110).Setting(SettingID.PanelCount),
            UI.Row(Loc.T("Mehr Einträge als eine Seite", "More entries than one page"),
                c.PanelOverflow == PanelOverflow.Pages
                    ? Loc.T("Weitere Seiten: blättern mit Mausrad oder am Rand.", "Further pages: turn with the scroll wheel or the edges.")
                    : Loc.T("Eine durchgehende Liste, die du mit dem Mausrad scrollst.", "One continuous list you scroll with the wheel."),
                UI.Segmented(new[] { (Loc.T("Seiten", "Pages"), PanelOverflow.Pages), (Loc.T("Scrollen", "Scroll"), PanelOverflow.Scroll) }, c.PanelOverflow, v => { c.PanelOverflow = v; Changed(); })).Setting(SettingID.PanelOverflow),
            UI.Row(Loc.T("Größe der Einträge", "Entry size"), Loc.T($"Breite einer Spalte und Höhe jedes Eintrags (im Panel auch mit dem Griff unten rechts). Unter {PanelSize.CompactHeight:0} wird die Liste kompakt: der Farbstreifen wandert nach rechts, der Rahmen wird schlanker.", $"Width of a column and height of each entry (also with the grip in the panel). Below {PanelSize.CompactHeight:0} the list turns compact: the colour stripe moves right, the frame gets slimmer."), entry, minHeight: 80)));

        if (c.CategoryPlacement == CategoryPlacement.Hidden)
            panel.Children.Add(UI.Notice(Loc.T("LES-Modus: nur Favoriten", "LES mode: Favorites only"),
                Loc.T("Das Panel zeigt nur die Kategorie Favoriten als eine lange Liste. Die anderen Kategorien sind solange deaktiviert (in der Bibliothek ausgegraut), bleiben aber erhalten. Lege Ordner in Favoriten an, um der Liste Tiefe zu geben. Die Suche findet weiter alle Plugins.",
                      "The panel shows only the Favorites category, as one long list. The other categories are disabled meanwhile (greyed out in the Library) but kept. Create folders in Favorites to give the list depth. The search still finds every plugin.")));

        // Colours
        panel.Children.Add(UI.GroupHeader("\uE790", Loc.T("Farben", "Colours")));
        var colorRows = new List<UIElement>
        {
            BaseColorRow(Loc.T("Akzent", "Accent"), Loc.T("Leuchtende Pads, offene Kategorie, Markierungen", "Lit pads, open category, highlights"),
                t => t.Accent, (t, v) => t with { Accent = v }, Palette.Make(c.Theme).Accent),
            BaseColorRow(Loc.T("Hintergrund", "Background"), Loc.T("Panel, Schnellsuche, Einstellungen", "Panel, quick search, settings"),
                t => t.Background, (t, v) => t with { Background = v }, Palette.Make(c.Theme).PanelSurface),
            BaseColorRow(Loc.T("Pads & Zeilen", "Pads & rows"), Loc.T("Die Fläche jedes Eintrags", "The face of every entry"),
                t => t.Pads, (t, v) => t with { Pads = v }, Palette.Make(c.Theme).PanelRow),
            BaseColorRow(Loc.T("Text", "Text"), Loc.T("Namen und Beschriftungen", "Names and labels"),
                t => t.Text, (t, v) => t with { Text = v }, Palette.Make(c.Theme).TextPrimary),
        };
        if (c.ThemeColors != null)
            colorRows.Add(UI.Row(Loc.T("Alle Farben zurücksetzen", "Reset all colours"), null, UI.SmallButton(Loc.T("Zurücksetzen", "Reset"), () => { c.ThemeColors = null; Changed(); })));
        panel.Children.Add(UI.Card(colorRows.ToArray()).Setting(SettingID.ThemeColors));

        // The right-click colour menu
        panel.Children.Add(UI.GroupHeader("\uE790", Loc.T("Farben im Rechtsklick-Menü", "Colours in the right-click menu"),
            Loc.T("Genau diese Farben stehen im Farbmenü von Einträgen, Ordnern und Kategorien. Ändere Namen und Farbe: alles, was die Farbe trägt, ändert sich mit.",
                  "Exactly these colours are in the colour menu of entries, folders and categories. Change a name or a colour and everything using it follows.")));
        var labels = c.LabelList;
        var labelRows = new List<UIElement> { PaletteChooser() };
        for (var i = 0; i < labels.Count; i++) labelRows.Add(LabelRow(labels[i], i == 0, i == labels.Count - 1));
        var tools = new DockPanel { Margin = new Thickness(16, 12, 16, 12), LastChildFill = false };
        var add = UI.SmallButton(Loc.T("Farbe hinzufügen", "Add colour"), () =>
        {
            if (ColorWheel.Pick(Window, Loc.T("Neue Farbe", "New colour"), null, recent: ColorChoices.Recent(Model)) is { } hex)
            { c.AddColorLabel(hex, Loc.T("Neue Farbe", "New colour")); Changed(); }
        }, "\uE710");
        DockPanel.SetDock(add, Dock.Left);
        tools.Children.Add(add);
        if (c.ColorLabels != null)
        {
            var reset = UI.Link(Loc.T("Standardfarben wiederherstellen", "Restore default colours"), () => { c.ResetColorLabels(); Changed(); }, accent: false);
            DockPanel.SetDock(reset, Dock.Right);
            tools.Children.Add(reset);
        }
        labelRows.Add(tools);
        panel.Children.Add(UI.Card(labelRows.ToArray()).Setting(SettingID.MenuColors));
        return UI.PageColumn(panel);
    }

    /// <summary>One theme: its picture and name, framed when chosen.</summary>
    UIElement ThemeTile(AppTheme theme)
    {
        var chosen = Model.Config.Theme == theme;
        var stack = new StackPanel();
        stack.Children.Add(new Viewbox { Child = MiniTheme(theme), Height = 56, HorizontalAlignment = HorizontalAlignment.Left });
        var name = UI.Text(theme.Title(), 13.5, chosen ? Theme.TextPrimary : Theme.TextSecondary, FontWeights.SemiBold);
        name.Margin = new Thickness(0, 8, 0, 0);
        stack.Children.Add(name);
        var tile = new Border
        {
            Child = stack, Padding = new Thickness(12, 12, 12, 10), Margin = new Thickness(0, 0, 10, 0), CornerRadius = new CornerRadius(Theme.Radius(10)),
            Background = UI.Raised, BorderBrush = chosen ? Theme.Accent : Theme.Stroke, BorderThickness = new Thickness(chosen ? 1.5 : 1), Cursor = Cursors.Hand,
            ToolTip = theme.Subtitle(),
        };
        if (chosen) UI.Glow(tile);
        tile.MouseEnter += (_, _) => tile.Background = UI.Hover;
        tile.MouseLeave += (_, _) => tile.Background = UI.Raised;
        tile.MouseLeftButtonUp += (_, _) => { Model.Config.Theme = theme; Changed(); };
        return tile;
    }

    /// <summary>The Mac's little theme picture: a panel with two rows, a highlighted one and the accent.</summary>
    static FrameworkElement MiniTheme(AppTheme theme)
    {
        var p = Palette.Make(theme);
        var stack = new StackPanel { Margin = new Thickness(4, 5, 4, 5) };
        stack.Children.Add(new Border { Height = 4, Width = 14, CornerRadius = new CornerRadius(2), Background = Theme.B(p.Accent), HorizontalAlignment = HorizontalAlignment.Left, Margin = new Thickness(0, 0, 0, 3) });
        stack.Children.Add(new Border { Height = 5, CornerRadius = new CornerRadius(2), Background = Theme.B(p.Accent), Margin = new Thickness(0, 0, 0, 3) });
        stack.Children.Add(new Border { Height = 5, CornerRadius = new CornerRadius(2), Background = Theme.B(p.PanelRow) });
        return new Border { Width = 38, Height = 28, CornerRadius = new CornerRadius(5), Background = Theme.B(p.PanelSurface), BorderBrush = Theme.B(p.PanelStroke), BorderThickness = new Thickness(1), Child = stack };
    }

    /// <summary>One base colour: its swatch opens the colour wheel (live preview while dragging), the arrow goes back to the theme's.</summary>
    UIElement BaseColorRow(string title, string detail, Func<ThemeColors, string?> get, Func<ThemeColors, string?, ThemeColors> set, Color themeDefault)
    {
        var c = Model.Config;
        var own = get(c.ThemeColorSettings);
        var shown = Theme.Hex(own) ?? themeDefault;
        var line = new StackPanel { Orientation = Orientation.Horizontal };
        if (own != null)
        {
            var reset = UI.IconButton("\uE7A7", () => { c.ThemeColorSettings = set(c.ThemeColorSettings, null); Changed(); }, Loc.T("Farbe des Designs verwenden", "Use the theme's colour"));
            reset.Margin = new Thickness(0, 0, 8, 0);
            line.Children.Add(reset);
        }
        var inner = new StackPanel { Orientation = Orientation.Horizontal };
        inner.Children.Add(new Border { Width = 36, Height = 20, CornerRadius = new CornerRadius(5), Background = Theme.B(shown), BorderBrush = Theme.Stroke, BorderThickness = new Thickness(1) });
        var label = UI.Text(own ?? Loc.T("Design", "Theme"), 12, Theme.TextSecondary);
        label.Width = 70;
        label.Margin = new Thickness(10, 0, 0, 0);
        label.VerticalAlignment = VerticalAlignment.Center;
        inner.Children.Add(label);
        var button = new Border
        {
            Child = inner, Padding = new Thickness(8, 5, 8, 5), CornerRadius = new CornerRadius(Theme.Radius(6)), Background = UI.Raised, Cursor = Cursors.Hand,
            ToolTip = Loc.T("Farbe wählen", "Choose a colour"),
        };
        button.MouseLeftButtonUp += (_, _) =>
        {
            var before = c.ThemeColors;
            void Preview(string hex) { c.ThemeColorSettings = set(c.ThemeColorSettings, hex); Theme.Apply(c.Theme, c.ThemeColors); Window.Redraw(); }
            var picked = ColorWheel.Pick(Window, title, Theme.ToHex(shown), Preview, ColorChoices.Recent(Model));
            c.ThemeColors = before;
            if (picked != null) c.ThemeColorSettings = set(c.ThemeColorSettings, picked);
            Changed();
        };
        line.Children.Add(button);
        return UI.Row(title, detail, line);
    }

    static FrameworkElement SizePreview(LauncherConfig c)
    {
        var page = c.PanelPage;
        var grid = c.PanelStyle == PanelStyle.Grid;
        var cellW = grid ? 9.0 : Math.Max(14, 56.0 / page.Columns);
        var cellH = grid ? 9.0 : 4.0;
        var g = new Grid();
        for (var x = 0; x < page.Columns; x++) g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(cellW + 3) });
        for (var y = 0; y < page.Rows; y++) g.RowDefinitions.Add(new RowDefinition { Height = new GridLength(cellH + 3) });
        for (var slot = 0; slot < page.Size; slot++)
        {
            var (row, column) = page.Position(slot);
            var key = grid ? row < 3 && column < 3 : slot < 9;
            var cell = new Border
            {
                Width = cellW, Height = cellH, CornerRadius = new CornerRadius(grid ? 2 : 1),
                Background = key ? Theme.Accent : Theme.Ink(0.2), Margin = new Thickness(0, 0, 3, 3),
            };
            Grid.SetRow(cell, row);
            Grid.SetColumn(cell, column);
            g.Children.Add(cell);
        }
        return new Border
        {
            Child = new Viewbox { Child = g, StretchDirection = StretchDirection.DownOnly, MaxWidth = 92, MaxHeight = 70 },
            Padding = new Thickness(12, 10, 9, 7), CornerRadius = new CornerRadius(Theme.Radius(8)), Background = UI.Canvas,
            BorderBrush = Theme.Stroke, BorderThickness = new Thickness(1), VerticalAlignment = VerticalAlignment.Center,
        };
    }

    /// <summary>One colour of the menu: swatch (opens the colour picker), its name (edit in place), up / down, remove.</summary>
    UIElement LabelRow(ColorLabel label, bool first, bool last)
    {
        var c = Model.Config;
        var swatch = new Border
        {
            Width = 22, Height = 22, CornerRadius = new CornerRadius(11), Background = Theme.B(Theme.Hex(label.Hex) ?? Colors.Transparent),
            BorderBrush = Theme.Stroke, BorderThickness = new Thickness(1), Cursor = Cursors.Hand, ToolTip = Loc.T("Farbe ändern", "Change colour"),
            VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 12, 0),
        };
        swatch.MouseLeftButtonUp += (_, _) =>
        {
            if (ColorWheel.Pick(Window, label.Name, label.Hex, recent: ColorChoices.Recent(Model)) is { } hex) { c.UpdateColorLabel(label.Id, hex: hex); Changed(); }
        };
        var name = UI.TextBox(label.Name, Loc.T("Name", "Name"));
        name.Width = 240;
        name.VerticalAlignment = VerticalAlignment.Center;
        void Commit()
        {
            var t = name.Text.Trim();
            if (t.Length == 0) { name.Text = label.Name; return; }
            if (t != label.Name) { c.UpdateColorLabel(label.Id, name: t); Changed(); }
        }
        name.LostKeyboardFocus += (_, _) => Commit();
        name.KeyDown += (_, e) => { if (e.Key == System.Windows.Input.Key.Enter) Commit(); };
        var left = new StackPanel { Orientation = Orientation.Horizontal };
        left.Children.Add(swatch);
        left.Children.Add(name);
        var hexText = UI.Text(label.Hex, 12, Theme.TextTertiary);
        hexText.Margin = new Thickness(12, 0, 0, 0);
        hexText.VerticalAlignment = VerticalAlignment.Center;
        left.Children.Add(hexText);
        var buttons = new StackPanel { Orientation = Orientation.Horizontal };
        var up = UI.IconButton("\uE70E", () => { c.MoveColorLabel(label.Id, -1); Changed(); }, Loc.T("Nach oben", "Move up"));
        up.IsEnabled = !first; up.Opacity = first ? 0.35 : 1;
        var down = UI.IconButton("\uE70D", () => { c.MoveColorLabel(label.Id, 1); Changed(); }, Loc.T("Nach unten", "Move down"));
        down.IsEnabled = !last; down.Opacity = last ? 0.35 : 1;
        buttons.Children.Add(up);
        buttons.Children.Add(down);
        buttons.Children.Add(UI.IconButton("\uE74D", () => { c.RemoveColorLabel(label.Id); Changed(); }, Loc.T("Farbe entfernen (Einträge mit dieser Farbe verlieren sie)", "Remove colour (entries with it lose it)")));
        var row = new DockPanel { Margin = new Thickness(16, 8, 12, 8), LastChildFill = true };
        DockPanel.SetDock(buttons, Dock.Right);
        row.Children.Add(buttons);
        row.Children.Add(left);
        return row;
    }

    /// <summary>Ready-made colour sets: picking one recolours and renames the nine built-in colours (own colours stay).</summary>
    UIElement PaletteChooser()
    {
        var c = Model.Config;
        var saved = c.ActiveSavedPalette;
        var active = saved ?? c.ActiveColorPreset;
        var outer = new StackPanel { Margin = new Thickness(16, 12, 6, 12) };
        var head = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 0, 10, 8) };
        head.Children.Add(UI.Text(Loc.T("Palette", "Palette"), 13.5, weight: FontWeights.SemiBold));
        var save = UI.SmallButton(Loc.T("Palette speichern …", "Save palette …"), () =>
        {
            if (UI.Ask(Window, Loc.T("Palette speichern", "Save palette"), "", Loc.T("Die aktuellen neun Grundfarben (Namen und Farben) bekommen einen Namen und erscheinen hier als eigene Palette.",
                "The current nine base colours (names and colours) get a name and show up here as a palette of your own.")) is { Length: > 0 } name)
            { c.SavePalette(name); Changed(); }
        }, "\uE74E");
        save.IsEnabled = active == null;
        save.Opacity = active == null ? 1 : 0.4;
        save.ToolTip = active == null ? Loc.T("Die aktuellen Farben als Palette speichern", "Save the current colours as a palette")
                                      : Loc.T("Ändere zuerst Farben oder Namen, dann kannst du sie speichern.", "Change colours or names first, then you can save them.");
        DockPanel.SetDock(save, Dock.Right);
        head.Children.Add(save);
        outer.Children.Add(head);
        var grid = new WrapPanel();
        outer.Children.Add(grid);
        Border Tile(string title, IEnumerable<string> hexes, bool on, string tip, bool mine)
        {
            var strip = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1, Height = 18 };
            foreach (var hex in hexes) strip.Children.Add(new Border { Background = Theme.B(Theme.Hex(hex) ?? Colors.Transparent) });
            var stack = new StackPanel();
            stack.Children.Add(new Border { CornerRadius = new CornerRadius(4), ClipToBounds = true, Child = strip });
            var name = UI.Text((mine ? "★ " : "") + title, 12, on ? Theme.TextPrimary : Theme.TextSecondary, FontWeights.SemiBold);
            name.Margin = new Thickness(0, 7, 0, 0);
            name.TextTrimming = TextTrimming.CharacterEllipsis;
            stack.Children.Add(name);
            return new Border
            {
                Child = stack, Width = 132, Padding = new Thickness(8), Margin = new Thickness(0, 0, 10, 10), CornerRadius = new CornerRadius(Theme.Radius(8)),
                Background = UI.Raised, BorderBrush = on ? Theme.Accent : Theme.Stroke, BorderThickness = new Thickness(on ? 1.5 : 1), Cursor = Cursors.Hand, ToolTip = tip,
            };
        }
        foreach (var palette in c.SavedPalettes.ToList())
        {
            var tile = Tile(palette.Name, palette.Colors.Select(x => x.Hex), palette.Id == saved,
                Loc.T("Deine gespeicherte Palette. Rechtsklick zum Überschreiben oder Löschen.", "Your saved palette. Right-click to overwrite or delete."), true);
            var pid = palette.Id;
            var pname = palette.Name;
            tile.MouseLeftButtonUp += (_, _) => { c.ApplySavedPalette(pid); Changed(); };
            tile.MouseRightButtonUp += (_, e) =>
            {
                e.Handled = true;
                UI.Menu(tile, new[]
                {
                    new UI.MenuItem(Loc.T("Mit aktuellen Farben überschreiben", "Overwrite with the current colours"), () => { c.SavePalette(pname); Changed(); }),
                    new UI.MenuItem(Loc.T("Palette löschen", "Delete palette"), () => { c.RemoveSavedPalette(pid); Changed(); }),
                });
            };
            grid.Children.Add(tile);
        }
        foreach (var preset in ColorPreset.All)
        {
            var tile = Tile(preset.Name, preset.Colors.Select(x => x.Hex), preset.Id == active,
                Loc.T("Färbt und benennt die neun Grundfarben neu. Deine eigenen Farben bleiben.", "Recolours and renames the nine base colours. Your own colours stay."), false);
            var id = preset.Id;
            tile.MouseLeftButtonUp += (_, _) => { c.ApplyColorPreset(id); Changed(); };
            grid.Children.Add(tile);
        }
        // "Custom …": a fade from a start to an end colour, or a palette file.
        var custom = new StackPanel();
        custom.Children.Add(new Border
        {
            Height = 18, CornerRadius = new CornerRadius(4),
            Background = new LinearGradientBrush(Theme.Hex(paletteStart) ?? Colors.Blue, Theme.Hex(paletteEnd) ?? Colors.Violet, 0),
            Child = new TextBlock { Text = "+", FontWeight = FontWeights.Bold, Foreground = Brushes.White, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center },
        });
        var customName = UI.Text(Loc.T("Eigene …", "Custom …"), 12, active == null ? Theme.TextPrimary : Theme.TextSecondary, FontWeights.SemiBold);
        customName.Margin = new Thickness(0, 7, 0, 0);
        custom.Children.Add(customName);
        var customTile = new Border
        {
            Child = custom, Width = 132, Padding = new Thickness(8), Margin = new Thickness(0, 0, 10, 10), CornerRadius = new CornerRadius(Theme.Radius(8)),
            Background = UI.Raised, BorderBrush = active == null ? Theme.Accent : Theme.Stroke, BorderThickness = new Thickness(active == null ? 1.5 : 1), Cursor = Cursors.Hand,
            ToolTip = Loc.T("Eigene Palette: Verlauf aus Start- und Endfarbe, oder aus einer Datei laden", "Your own palette: a fade from a start to an end colour, or load one from a file"),
        };
        customTile.MouseLeftButtonUp += (_, _) => CustomPalette();
        grid.Children.Add(customTile);
        return outer;
    }

    string paletteStart = "#0B3D91", paletteEnd = "#F472B6";

    /// <summary>"Custom palette": the nine base colours spread along a fade from a start to an end colour, or taken from a
    /// palette file (hex codes, GIMP .gpl, any text with "#RRGGBB" in it).</summary>
    void CustomPalette()
    {
        List<string>? fromFile = null;
        var preview = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1, Height = 28, Margin = new Thickness(0, 14, 0, 0) };
        var startDot = new Border { Width = 24, Height = 24, CornerRadius = new CornerRadius(12), BorderBrush = Theme.Stroke, BorderThickness = new Thickness(1), Cursor = Cursors.Hand };
        var endDot = new Border { Width = 24, Height = 24, CornerRadius = new CornerRadius(12), BorderBrush = Theme.Stroke, BorderThickness = new Thickness(1), Cursor = Cursors.Hand };
        var fileText = UI.Text("", 12, Theme.TextSecondary);
        fileText.Margin = new Thickness(10, 0, 0, 0);
        fileText.VerticalAlignment = VerticalAlignment.Center;
        List<string> Colours() => fromFile is { } f ? (f.Count >= 9 ? f.Take(9).ToList() : ColorPaletteFiles.Spread(f, 9)) : ColorPaletteFiles.Spread(new[] { paletteStart, paletteEnd }, 9);
        void Draw()
        {
            startDot.Background = Theme.B(Theme.Hex(paletteStart) ?? Colors.Transparent);
            endDot.Background = Theme.B(Theme.Hex(paletteEnd) ?? Colors.Transparent);
            startDot.Opacity = endDot.Opacity = fromFile == null ? 1 : 0.35;
            preview.Children.Clear();
            foreach (var hex in Colours()) preview.Children.Add(new Border { Background = Theme.B(Theme.Hex(hex) ?? Colors.Transparent) });
        }
        startDot.MouseLeftButtonUp += (_, _) => { if (fromFile == null && ColorWheel.Pick(Window, Loc.T("Startfarbe", "Start colour"), paletteStart) is { } h) { paletteStart = h; Draw(); } };
        endDot.MouseLeftButtonUp += (_, _) => { if (fromFile == null && ColorWheel.Pick(Window, Loc.T("Endfarbe", "End colour"), paletteEnd) is { } h) { paletteEnd = h; Draw(); } };
        var panel = new StackPanel { Width = 380 };
        panel.Children.Add(UI.Text(Loc.T("Eigene Palette", "Custom palette"), 16, weight: FontWeights.Bold));
        var stops = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 14, 0, 0) };
        stops.Children.Add(startDot);
        var startLabel = UI.Text(Loc.T("Start", "Start"), 12.5, Theme.TextSecondary);
        startLabel.Margin = new Thickness(8, 0, 18, 0); startLabel.VerticalAlignment = VerticalAlignment.Center;
        stops.Children.Add(startLabel);
        stops.Children.Add(endDot);
        var endLabel = UI.Text(Loc.T("Ende", "End"), 12.5, Theme.TextSecondary);
        endLabel.Margin = new Thickness(8, 0, 0, 0); endLabel.VerticalAlignment = VerticalAlignment.Center;
        stops.Children.Add(endLabel);
        panel.Children.Add(stops);
        var fileLine = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 12, 0, 0) };
        fileLine.Children.Add(UI.SmallButton(Loc.T("Aus Datei laden …", "Load from file …"), () =>
        {
            var dialog = new Microsoft.Win32.OpenFileDialog { Title = Loc.T("Palette wählen (Hex-Codes, GIMP .gpl …)", "Choose a palette (hex codes, GIMP .gpl …)") };
            if (dialog.ShowDialog() != true) return;
            string text;
            try { text = System.IO.File.ReadAllText(dialog.FileName); } catch { text = ""; }
            var colors = ColorPaletteFiles.Extract(text);
            if (colors.Count >= 2) { fromFile = colors; fileText.Text = System.IO.Path.GetFileName(dialog.FileName); fileText.Foreground = Theme.TextSecondary; }
            else { fileText.Text = Loc.T("Keine zwei Farben (#RRGGBB) in der Datei", "Fewer than two colours (#RRGGBB) in the file"); fileText.Foreground = Theme.Accent; }
            Draw();
        }, "\uE8E5"));
        fileLine.Children.Add(fileText);
        panel.Children.Add(fileLine);
        panel.Children.Add(new Border { CornerRadius = new CornerRadius(6), ClipToBounds = true, Child = preview });
        var note = UI.Caption(Loc.T("Die neun Grundfarben bekommen diese Töne (deine eigenen Farben bleiben).", "The nine base colours take these shades (your own colours stay)."));
        note.Margin = new Thickness(0, 8, 0, 0);
        panel.Children.Add(note);
        Window? w = null;
        var apply = false;
        panel.Children.Add(UI.Buttons(UI.Button(Loc.T("Abbrechen", "Cancel"), () => w!.Close()), UI.Primary(Loc.T("Übernehmen", "Apply"), () => { apply = true; w!.Close(); })));
        w = UI.Dialog(Window, panel);
        w.KeyDown += (_, e) => { if (e.Key == System.Windows.Input.Key.Escape) w.Close(); };
        Draw();
        w.ShowDialog();
        if (!apply) return;
        Model.Config.ApplyCustomPalette(fromFile ?? new List<string> { paletteStart, paletteEnd });
        Changed();
    }

    /// <summary>A slider for the entry width or height with its value; saved when let go (a redraw while dragging would
    /// drop the slider), the arrow keys work too.</summary>
    FrameworkElement SizeSlider(string label, double value, (double Lower, double Upper) range, Func<double, PanelSize> make)
    {
        var c = Model.Config;
        var line = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 2, 0, 2) };
        var title = UI.Text(label, 12.5, Theme.TextSecondary);
        title.Width = 52;
        title.VerticalAlignment = VerticalAlignment.Center;
        line.Children.Add(title);
        var number = UI.Text(((int)Math.Round(value)).ToString(), 13, weight: FontWeights.SemiBold);
        number.Width = 34;
        number.TextAlignment = TextAlignment.Right;
        number.VerticalAlignment = VerticalAlignment.Center;
        var slider = new Slider
        {
            Minimum = range.Lower, Maximum = range.Upper, Value = value, Width = 170, IsSnapToTickEnabled = true, TickFrequency = 1,
            SmallChange = 1, LargeChange = 10, VerticalAlignment = VerticalAlignment.Center,
        };
        slider.ValueChanged += (_, e) => number.Text = ((int)Math.Round(e.NewValue)).ToString();
        void Save() { var p = make(Math.Round(slider.Value)); if (p != c.PanelSize) { c.PanelSize = p; Changed(); } }
        slider.PreviewMouseLeftButtonUp += (_, _) => Save();
        slider.KeyUp += (_, _) => Save();
        line.Children.Add(slider);
        line.Children.Add(number);
        return line;
    }
}
