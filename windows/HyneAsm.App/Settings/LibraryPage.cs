using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>Page "Library", laid out like the Mac's: Live's plugins & presets on the left (a tree to add from),
/// the categories in the middle, the selected category as a panel preview on the right.
/// Double-click or drag to add; Shift/Ctrl pick several; drag pads to reorder; right-click for name, icon, colour.</summary>
sealed class LibraryPage : Page
{
    const string ItemsFormat = "HyneAsm.Items", EntriesFormat = "HyneAsm.Entries", CategoryFormat = "HyneAsm.Category";

    Guid? selectedCategory;
    string search = "";
    readonly HashSet<string> expanded = new();
    readonly List<object> browserSelection = new();   // PluginItem or LiveActionKind
    object? browserAnchor;
    readonly HashSet<Guid> selectedEntries = new();
    Guid? entryAnchor;
    bool padPreview = true;
    TextBox? searchBox;
    FrameworkElement? searchField;
    readonly ScrollViewer browserScroll = UI.Scroll(new StackPanel());
    readonly ScrollViewer previewScroll = UI.Scroll(new StackPanel());
    /// <summary>Kept across redraws so a click on a category doesn't jump the list back to the top.</summary>
    readonly ScrollViewer categoryScroll = UI.Scroll(new StackPanel());
    Point dragStart;
    /// <summary>One of this page's own drags is under way.</summary>
    bool dragging;
    /// <summary>The folder a drag rests on, and since when: it opens after a moment, to drop at a place inside.</summary>
    (Guid Folder, DateTime Since)? dragRest;

    void Drag(DependencyObject source, DataObject data, DragDropEffects effects)
    {
        dragging = true;
        try { DragDrop.DoDragDrop(source, data, effects); }
        finally { dragging = false; dragRest = null; }
    }

    static DragDropEffects DropEffect(IDataObject data) =>
        data.GetDataPresent(ItemsFormat) || data.GetDataPresent(DataFormats.FileDrop) ? DragDropEffects.Copy
        : data.GetDataPresent(EntriesFormat) ? DragDropEffects.Move : DragDropEffects.None;

    public LibraryPage(AppModel model, SettingsWindow window) : base(model, window) { }

    Category? Selected => Model.Config.Categories.FirstOrDefault(c => c.Id == selectedCategory) ?? Model.Config.Categories.FirstOrDefault();

    public override UIElement Build()
    {
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1.25, GridUnitType.Star), MinWidth = 320 });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(0.8, GridUnitType.Star), MinWidth = 220 });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 300 });
        var browser = Browser();
        var categories = Categories();
        var preview = Preview();
        Grid.SetColumn(categories, 1);
        Grid.SetColumn(preview, 2);
        grid.Children.Add(browser);
        grid.Children.Add(categories);
        grid.Children.Add(preview);
        return grid;
    }

    static FrameworkElement Column(UIElement head, UIElement body, string? footer, bool divider = true)
    {
        var dock = new DockPanel { LastChildFill = true, Margin = new Thickness(18, 22, 18, 12) };
        DockPanel.SetDock(head, Dock.Top);
        dock.Children.Add(head);
        if (footer != null)
        {
            var foot = new DockPanel { LastChildFill = true, Margin = new Thickness(0, 10, 0, 0) };
            var i = UI.Icon("", 11, Theme.TextTertiary);
            i.Margin = new Thickness(0, 0, 6, 0);
            foot.Children.Add(i);
            foot.Children.Add(UI.Text(footer, 12, Theme.TextTertiary, wrap: true));
            DockPanel.SetDock(foot, Dock.Bottom);
            dock.Children.Add(foot);
        }
        dock.Children.Add(body);
        return new Border { Child = dock, BorderBrush = Theme.Stroke, BorderThickness = new Thickness(0, 0, divider ? 1 : 0, 0) };
    }

    static FrameworkElement Head(string title, string? count, params UIElement[] tools) => HeadWithAccessory(title, count, null, tools);

    /// <summary><paramref name="afterCount"/> sits right after the count (the Library's wrench), the tools on the right.</summary>
    static FrameworkElement HeadWithAccessory(string title, string? count, UIElement? afterCount, params UIElement[] tools)
    {
        var line = new DockPanel { LastChildFill = true, Margin = new Thickness(0, 0, 0, 14), Height = 30 };
        var right = new StackPanel { Orientation = Orientation.Horizontal };
        foreach (var t in tools) right.Children.Add(t);
        DockPanel.SetDock(right, Dock.Right);
        line.Children.Add(right);
        var left = new StackPanel { Orientation = Orientation.Horizontal };
        left.Children.Add(UI.Text(title, 16, weight: FontWeights.Bold));
        if (count != null) { var c = UI.Text(count, 13, Theme.TextTertiary, FontWeights.SemiBold); c.Margin = new Thickness(10, 0, 0, 0); left.Children.Add(c); }
        if (afterCount is FrameworkElement extra) { extra.Margin = new Thickness(4, 0, 0, 0); left.Children.Add(extra); }
        line.Children.Add(left);
        return line;
    }

    // MARK: Plugins & Presets (left)

    sealed record BrowserGroup(string Key, string Title, string Glyph, List<object> Items);

    List<(string Section, List<BrowserGroup> Groups)> Sections()
    {
        var live = new List<BrowserGroup>();
        var actions = Enum.GetValues<LiveActionKind>().Cast<object>()
            .Where(k => search.Length == 0 || SearchMatcher.Score(((LiveActionKind)k).Title(), search) != null).ToList();
        if (actions.Count > 0) live.Add(new BrowserGroup("live-actions", Loc.T("Live-Befehle", "Live Actions"), "", actions));
        var presets = new List<BrowserGroup>();
        var devices = new List<BrowserGroup>();
        var plugins = new List<BrowserGroup>();
        var livePresets = new List<BrowserGroup>();
        foreach (var g in PluginGrouping.Groups(Model.Catalog.Items, search))
        {
            var items = g.Items.Cast<object>().ToList();
            if (g.Title.StartsWith(PresetFormat.GroupPrefix)) presets.Add(new BrowserGroup(g.Title, g.Title[PresetFormat.GroupPrefix.Length..], "", items));
            else if (g.Title.StartsWith(PresetFormat.LivePrefix)) livePresets.Add(new BrowserGroup(g.Title, g.Title[PresetFormat.LivePrefix.Length..], "", items));
            else if (g.Title.StartsWith("Live · ")) devices.Add(new BrowserGroup(g.Title, g.Title["Live · ".Length..], "", items));
            else plugins.Add(new BrowserGroup(g.Title, g.Title, "", items));
        }
        return new() { ("Live", live), (Loc.T("Eigene Presets", "Your Presets"), presets), (Loc.T("Live-Devices", "Live Devices"), devices), ("Plugins", plugins),
            (Loc.T("Live-Presets nach Device", "Live Presets by Device"), livePresets) };
    }

    FrameworkElement Browser()
    {
        if (searchField == null)
        {
            var (f, box) = UI.SearchField(search, Loc.T("Plugins und Presets suchen", "Search plugins and presets"));
            searchField = f;
            searchBox = box;
            box.TextChanged += (_, _) => { search = box.Text; RefreshBrowser(top: true); };
        }
        var field = searchField;
        if (field.Parent is Panel old) old.Children.Remove(field);
        var head = new StackPanel();
        head.Children.Add(HeadWithAccessory(Loc.T("Plugins & Presets", "Plugins & Presets"), Loc.Number(Model.Catalog.Items.Count),
            LibraryLocationsPopup.Button(() => Model.Hello?.LiveVersion, Model.RefreshCatalog).Setting(SettingID.LibraryLocations),
            UI.IconButton("\uE713", () => Window.Go(SettingID.OwnPresets), Loc.T("Ordner für deine Presets", "Folders for your presets")),
            UI.IconButton("", Model.RefreshCatalog, Loc.T("Live-Liste neu laden", "Reload Live's list"))));
        head.Children.Add(field);
        field.Margin = new Thickness(0, 0, 0, 12);
        if (Model.Hello is { } hello && (int.TryParse(hello.ScriptVersion, out var scriptVersion) ? scriptVersion : 0) < 8)
        {
            var outdated = UI.Caption(Loc.T("Neues Live-Script verfügbar: listet Lives eigene Presets und meldet die Track-Art, damit das Panel die passende Kategorie öffnet. Aktualisier es unter „Verbindung“ und starte Live neu.",
                                            "A newer Live script is available: it lists Live's own presets and reports the kind of track, so the panel opens the matching category. Update it under “Connection”, then restart Live."));
            outdated.Margin = new Thickness(0, -4, 0, 12);
            head.Children.Add(outdated);
            head.Children.Add(ConnectionButton());
        }

        RefreshBrowser();
        Detach(browserScroll);
        var drop = new Border { Child = browserScroll, Background = Brushes.Transparent, AllowDrop = true };
        drop.DragOver += (_, e) => { e.Effects = e.Data.GetDataPresent(DataFormats.FileDrop) ? DragDropEffects.Copy : DragDropEffects.None; e.Handled = true; };
        drop.Drop += (_, e) => { if (e.Data.GetData(DataFormats.FileDrop) is string[] files) ImportPresets(files, null, null); };
        return Column(head, drop, Loc.T("Doppelklick oder ziehen zum Hinzufügen. Umschalt oder Strg für mehrere. Presets auch aus dem Explorer.", "Double-click or drag to add. Hold Shift or Ctrl to pick several. Presets also from Explorer."));
    }

    Border ConnectionButton()
    {
        var button = UI.SmallButton(Loc.T("Verbindung öffnen", "Open Connection"), () => Window.Go(SettingID.LiveScript));
        button.HorizontalAlignment = HorizontalAlignment.Left;
        button.Margin = new Thickness(0, 6, 0, 12);
        return button;
    }

    static void Detach(FrameworkElement e)
    {
        if (e.Parent is Panel p) p.Children.Remove(e);
        else if (e.Parent is Decorator d) d.Child = null;
        else if (e.Parent is ContentControl c) c.Content = null;
    }

    /// <summary>Rebuilds the list only (keeps the search field focused and the scroll position).</summary>
    void RefreshBrowser(bool top = false)
    {
        var offset = top ? 0 : browserScroll.VerticalOffset;
        var list = new StackPanel();
        if (Model.Catalog.Items.Count == 0)
        {
            list.Children.Add(UI.Caption(Loc.T("Noch keine Liste. Verbinde zuerst Live.", "No list yet. Connect Live first.")));
            list.Children.Add(ConnectionButton());
        }
        var visible = new List<object>();   // in display order, for Shift ranges
        foreach (var (section, groups) in Sections())
        {
            if (groups.Count == 0) continue;
            var label = UI.Text(section, 12.5, Theme.TextTertiary, FontWeights.SemiBold);
            label.Margin = new Thickness(6, 12, 0, 6);
            list.Children.Add(label);
            foreach (var g in groups)
            {
                var open = expanded.Contains(g.Key) || (search.Length > 0 && g.Items.Count <= 40);
                list.Children.Add(GroupRow(g, open));
                if (!open) continue;
                foreach (var item in g.Items.Take(300)) { visible.Add(item); list.Children.Add(ItemRow(item, visible)); }
            }
        }
        browserScroll.Content = list;
        browserScroll.Dispatcher.BeginInvoke(() => browserScroll.ScrollToVerticalOffset(offset), System.Windows.Threading.DispatcherPriority.Loaded);
    }

    FrameworkElement GroupRow(BrowserGroup g, bool open)
    {
        var line = new DockPanel { LastChildFill = true };
        var count = UI.Text(g.Items.Count.ToString(), 12.5, Theme.TextTertiary);
        DockPanel.SetDock(count, Dock.Right);
        line.Children.Add(count);
        var chev = UI.Icon(open ? "" : "", 9, Theme.TextTertiary);
        chev.Width = 18;
        DockPanel.SetDock(chev, Dock.Left);
        line.Children.Add(chev);
        var icon = UI.Icon(g.Glyph, 14, Theme.TextSecondary);
        icon.Width = 28;
        DockPanel.SetDock(icon, Dock.Left);
        line.Children.Add(icon);
        line.Children.Add(UI.Text(g.Title, 14));
        var row = new Border { Child = line, Padding = new Thickness(6, 6, 10, 6), CornerRadius = new CornerRadius(Theme.Radius(6)), Background = Brushes.Transparent, Cursor = Cursors.Hand };
        row.MouseEnter += (_, _) => row.Background = Theme.Ink(0.04);
        row.MouseLeave += (_, _) => row.Background = Brushes.Transparent;
        row.MouseLeftButtonUp += (_, _) => { if (!expanded.Remove(g.Key)) expanded.Add(g.Key); RefreshBrowser(); };
        return row;
    }

    FrameworkElement ItemRow(object item, List<object> visible)
    {
        var selected = browserSelection.Contains(item);
        var (title, detail, glyph) = item switch
        {
            PluginItem p => (p.Name, PluginGrouping.FormatLabel(p), IconGlyphs.Glyph(IconGuesser.Guess(p))),
            LiveActionKind k => (k.Title(), Loc.T("Befehl", "Command"), IconGlyphs.Glyph(k.IconID())),
            _ => ("", "", ""),
        };
        var line = new DockPanel { LastChildFill = true };
        var d = UI.Text(detail, 11.5, selected ? Theme.OnAccent : Theme.TextTertiary);
        DockPanel.SetDock(d, Dock.Right);
        line.Children.Add(d);
        if (item is PluginItem own && InsertStyleText.Mark(Model.Config.InsertStyleOf(own.Uri, Model.SearchIndex), selected ? Theme.OnAccent : Theme.TextTertiary) is { } mark)
        {
            DockPanel.SetDock(mark, Dock.Right);
            line.Children.Add(mark);
        }
        var icon = new TextBlock { Text = glyph, FontFamily = Theme.Icons, FontSize = 12, Width = 24, Foreground = selected ? Theme.OnAccent : Theme.TextTertiary, VerticalAlignment = VerticalAlignment.Center };
        DockPanel.SetDock(icon, Dock.Left);
        line.Children.Add(icon);
        line.Children.Add(UI.Text(title, 13, selected ? Theme.OnAccent : Theme.TextPrimary));
        var row = new Border
        {
            Child = line, Padding = new Thickness(46, 4, 10, 4), CornerRadius = new CornerRadius(Theme.Radius(6)),
            Background = selected ? Theme.Accent : Brushes.Transparent, Cursor = Cursors.Hand,
        };
        if (!selected)
        {
            row.MouseEnter += (_, _) => row.Background = Theme.Ink(0.05);
            row.MouseLeave += (_, _) => row.Background = Brushes.Transparent;
        }
        row.PreviewMouseLeftButtonDown += (_, e) =>
        {
            dragStart = e.GetPosition(Window);
            if (e.ClickCount == 2) { e.Handled = true; Add(new List<object> { item }, Selected?.Id, null); return; }
            if (Keyboard.Modifiers.HasFlag(ModifierKeys.Shift) && browserAnchor != null && visible.Contains(browserAnchor))
            {
                var a = visible.IndexOf(browserAnchor);
                var b = visible.IndexOf(item);
                browserSelection.Clear();
                browserSelection.AddRange(visible.Skip(Math.Min(a, b)).Take(Math.Abs(a - b) + 1));
            }
            else if (Keyboard.Modifiers.HasFlag(ModifierKeys.Control)) { if (!browserSelection.Remove(item)) browserSelection.Add(item); browserAnchor = item; }
            else if (!selected) { browserSelection.Clear(); browserSelection.Add(item); browserAnchor = item; }
            else return;   // keep a multi-selection so it can be dragged
            RefreshBrowser();
        };
        row.MouseRightButtonUp += (_, e) =>
        {
            e.Handled = true;
            if (item is not PluginItem plugin) return;
            var plugins = browserSelection.Contains(item) ? browserSelection.OfType<PluginItem>().ToList() : new List<PluginItem> { plugin };
            var menu = new List<UI.MenuItem> { new(Loc.T($"Zu „{Selected?.Name}“ hinzufügen", $"Add to “{Selected?.Name}”"), () => Add(plugins.Cast<object>().ToList(), Selected?.Id, null), Glyph: "\uE710") };
            menu.AddRange(StyleItems(plugins.Select(p => StyleTarget.Item(p, Model.SearchIndex)).ToList()));
            UI.Menu(row, menu);
        };
        row.MouseMove += (_, e) =>
        {
            if (e.LeftButton != MouseButtonState.Pressed || !Far(e.GetPosition(Window))) return;
            var items = browserSelection.Contains(item) ? browserSelection.ToList() : new List<object> { item };
            Drag(row, new DataObject(ItemsFormat, items), DragDropEffects.Copy);
        };
        return row;
    }

    bool Far(Point p) => Math.Abs(p.X - dragStart.X) > 6 || Math.Abs(p.Y - dragStart.Y) > 6;

    /// <summary>Adds plugins, presets or Live commands to a category (or one of its folders).</summary>
    void Add(List<object> items, Guid? category, Guid? folder)
    {
        if (category is not { } cat || items.Count == 0) return;
        var target = Model.Config.Categories.First(c => c.Id == cat);
        var container = folder is { } f ? target.Entries.FirstOrDefault(e => e.Id == f)?.Children ?? target.Entries : target.Entries;
        var before = container.Count;
        foreach (var item in items)
        {
            if (item is PluginItem p) Model.Config.AddEntry(p, cat, folder);
            else if (item is LiveActionKind k && ActionFor(k) is { } action) Model.Config.AddAction(action, cat, folder);
        }
        Changed();
        Model.Hud.Show(Loc.T($"{container.Count - before} zu „{target.Name}“ hinzugefügt", $"{container.Count - before} added to “{target.Name}”"));
    }

    /// <summary>Drag and drop: the items land together in front of <paramref name="before"/> (null = at the end), in the
    /// order dragged. A plugin the target already has moves there.</summary>
    void DropItems(List<object> items, Guid category, Guid? folder, Guid? before)
    {
        var actions = items.OfType<LiveActionKind>().Select(ActionFor).OfType<LiveAction>();
        var selection = new BrowserSelection(items: items.OfType<PluginItem>(), actions: actions);
        if (selection.IsEmpty) return;
        Model.Config.InsertSelection(selection, category, folder, before);
        Changed();
        var name = Model.Config.Categories.First(c => c.Id == category).Name;
        Model.Hud.Show(Loc.T($"{selection.PluginCount} in „{name}“ eingefügt", $"{selection.PluginCount} placed in “{name}”"));
    }

    /// <summary>Entries dragged onto a gap of <paramref name="category"/>: into the folder (or its top level) in front of
    /// <paramref name="before"/> (null = at the end), from another category too.</summary>
    void DropEntries(Guid from, List<Guid> ids, Guid category, Guid? folder, Guid? before)
    {
        if (from != category) Model.Config.MoveEntries(ids, category, from);
        Model.Config.MoveEntries(ids, folder, before, category);
        selectedEntries.Clear();
        Changed();
    }

    /// <summary>The entry a drop at <paramref name="index"/> lands in front of; dragged ones make way.</summary>
    static Guid? Anchor(List<Entry> entries, int index, List<Guid>? dragged = null) =>
        entries.Skip(index).FirstOrDefault(x => dragged?.Contains(x.Id) != true)?.Id;

    static int EntryCount(Category c) => c.Entries.Count(e => !e.IsSeparator);

    LiveAction? ActionFor(LiveActionKind k)
    {
        if (!k.TakesValue()) return new LiveAction(k);
        var tempo = k == LiveActionKind.SetTempo;
        if (UI.Ask(Window, tempo ? Loc.T("Tempo (BPM)", "Tempo (BPM)") : Loc.T("Taktart", "Time signature"), tempo ? "120" : "4/4",
                tempo ? null : Loc.T("Zum Beispiel 3/4 oder 7/8.", "For example 3/4 or 7/8.")) is not { } text) return null;
        if (tempo && double.TryParse(text.Replace(',', '.'), System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out var bpm))
            return new LiveAction(k, Math.Clamp(bpm, 20, 999));
        if (!tempo && text.Split('/') is [var n, var d] && int.TryParse(n, out var num) && int.TryParse(d, out var den)) return new LiveAction(k, num, den);
        return null;
    }

    // MARK: Categories (middle)

    FrameworkElement Categories()
    {
        var cats = Model.Config.Categories;
        var head = Head(Loc.T("Kategorien", "Categories"), cats.Count.ToString(), UI.IconButton("", () =>
        {
            if (UI.Ask(Window, Loc.T("Neue Kategorie", "New category"), Loc.T("Neue Kategorie", "New category")) is { Length: > 0 } n)
            { selectedCategory = Model.Config.AddCategory(n); Changed(); }
        }, Loc.T("Kategorie hinzufügen", "Add category")).Setting(SettingID.Categories));
        var list = new StackPanel();
        var selected = Selected;
        for (var i = 0; i < cats.Count; i++) list.Children.Add(CategoryRow(cats[i], i, cats.Count, cats[i].Id == selected?.Id));
        var offset = categoryScroll.VerticalOffset;
        categoryScroll.Content = list;
        Detach(categoryScroll);
        categoryScroll.Dispatcher.BeginInvoke(() => categoryScroll.ScrollToVerticalOffset(offset), System.Windows.Threading.DispatcherPriority.Loaded);
        return Column(head, categoryScroll, null);
    }

    FrameworkElement CategoryRow(Category c, int index, int count, bool selected)
    {
        var line = new DockPanel { LastChildFill = true };
        var n = UI.Text(EntryCount(c).ToString(), 12.5, Theme.TextTertiary);
        DockPanel.SetDock(n, Dock.Right);
        line.Children.Add(n);
        if (Model.Config.TrackTypesOf(c.Id) is { Count: > 0 } types)
        {
            var bolt = UI.Icon("\uE945", 10, Theme.TextTertiary);
            bolt.Margin = new Thickness(0, 0, 7, 0);
            bolt.ToolTip = Loc.T("Öffnet automatisch bei: ", "Opens automatically for: ") + string.Join(", ", types.Select(t => t.Label()));
            DockPanel.SetDock(bolt, Dock.Right);
            line.Children.Add(bolt);
        }
        if (InsertStyleText.Mark(c.InsertStyle ?? new(), Theme.TextTertiary) is { } mark) { DockPanel.SetDock(mark, Dock.Right); line.Children.Add(mark); }
        var label = Theme.LabelColor(c.ColorID);
        FrameworkElement icon = c.IconID is { } own
            ? Theme.Icon(own, 13, label is { } lc ? Theme.B(lc) : selected ? Theme.Accent : Theme.TextTertiary)
            : UI.Icon(c.IsFavorites ? "" : "", 13, label is { } lc2 ? Theme.B(lc2) : c.IsFavorites ? Theme.Accent : Theme.TextTertiary);
        icon.Width = 28;
        DockPanel.SetDock(icon, Dock.Left);
        line.Children.Add(icon);
        line.Children.Add(UI.Text(c.Name, 14.5, weight: selected ? FontWeights.SemiBold : FontWeights.Normal));
        var row = new Border
        {
            Child = line, Padding = new Thickness(10, 8, 10, 8), CornerRadius = new CornerRadius(Theme.Radius(8)), Cursor = Cursors.Hand,
            Background = selected ? UI.Raised : Brushes.Transparent, Margin = new Thickness(0, 2, 0, 2), BorderThickness = new Thickness(1.5),
            BorderBrush = Brushes.Transparent, AllowDrop = true,
        };
        if (selected) UI.Glow(row);
        // Categories off ("LES"): only Favorites is in the panel; the others stay editable but look inactive.
        if (Model.Config.CategoryPlacement == CategoryPlacement.Hidden && !c.IsFavorites)
        {
            line.Opacity = 0.42;
            row.ToolTip = Loc.T("Nicht im Panel: Kategorien sind aus (LES), es zeigt nur Favoriten. Die Suche findet diese Plugins trotzdem.",
                                "Not in the panel: categories are off (LES), it shows Favorites only. The search still finds these plugins.");
        }
        row.MouseLeftButtonUp += (_, _) => { selectedCategory = c.Id; selectedEntries.Clear(); Window.Redraw(); };
        // Drag a category onto another to move it there.
        row.PreviewMouseLeftButtonDown += (_, e) => dragStart = e.GetPosition(Window);
        row.MouseMove += (_, e) =>
        {
            if (e.LeftButton != MouseButtonState.Pressed || !Far(e.GetPosition(Window))) return;
            DragDrop.DoDragDrop(row, new DataObject(CategoryFormat, c.Id), DragDropEffects.Move);
        };
        row.MouseRightButtonUp += (_, e) =>
        {
            e.Handled = true;
            var items = new List<UI.MenuItem>
            {
                ColorChoices.Row(Model, Window, c.ColorID, color => { Model.Config.SetCategoryColor(c.Id, color); Changed(); }, Loc.T("Keine", "None")),
                UI.Separator,
                new(Loc.T("Umbenennen …", "Rename …"), () => { if (UI.Ask(Window, Loc.T("Kategorie umbenennen", "Rename category"), c.Name) is { Length: > 0 } name) { Model.Config.RenameCategory(c.Id, name); Changed(); } }, Glyph: ""),
                new(Loc.T("Icon wählen …", "Choose icon …"), () => IconPickerPopup.Show(Window, c.IconID ?? "", icon => { Model.Config.SetCategoryIcon(c.Id, icon); Changed(); }), Glyph: IconGlyphs.Glyph(c.IconID ?? "generic")),
            };
            if (c.IconID != null) items.Add(new(Loc.T("Icon entfernen", "Remove icon"), () => { Model.Config.SetCategoryIcon(c.Id, null); Changed(); }, Glyph: "\uE711"));
            items.AddRange(StyleItems(new[] { StyleTarget.Place(c.Id) }));
            items.AddRange(new UI.MenuItem[]
            {
                UI.Separator,
                new(Loc.T("Automatisch öffnen bei", "Open automatically for"), Submenu: TrackTypeItems(c), Glyph: "\uE945"),
                new(Loc.T("Link zu dieser Kategorie kopieren", "Copy link to this category"), () => Model.Hud.Show(Model.CopyMenuLink(c.Name, new[] { c }).Text), Glyph: "\uE71B"),
                new(Loc.T("Nach oben", "Move up"), index > 0 ? () => { Model.Config.MoveCategory(index, index - 1); Changed(); } : null, Glyph: ""),
                new(Loc.T("Nach unten", "Move down"), index < count - 1 ? () => { Model.Config.MoveCategory(index, index + 1); Changed(); } : null, Glyph: ""),
            });
            if (!c.IsFavorites)
            {
                items.Add(UI.Separator);
                items.Add(new(Loc.T("Löschen …", "Delete …"), () =>
                {
                    if (UI.Confirm(Window, Loc.T($"„{c.Name}“ löschen?", $"Delete “{c.Name}”?"), Loc.T($"Die Kategorie mit {EntryCount(c)} Einträgen wird entfernt.", $"The category and its {EntryCount(c)} entries are removed."), Loc.T("Löschen", "Delete")))
                    { Model.Config.DeleteCategory(c.Id); selectedCategory = null; Changed(); }
                }, Glyph: "") { Danger = true });
            }
            UI.Menu(row, items);
        };
        // Drop plugins from the left, or pads from the preview (moves them here).
        row.DragOver += (_, e) => { e.Effects = e.Data.GetDataPresent(ItemsFormat) || e.Data.GetDataPresent(DataFormats.FileDrop) ? DragDropEffects.Copy : e.Data.GetDataPresent(EntriesFormat) || e.Data.GetDataPresent(CategoryFormat) ? DragDropEffects.Move : DragDropEffects.None; 
            // A category being moved shows the orange bar where it lands; anything else highlights the target.
            if (e.Data.GetDataPresent(CategoryFormat)) DropBar.Show(row, e, horizontal: false);
            else row.Background = UI.AccentTint(0.18);
            e.Handled = true;
        };
        row.DragLeave += (_, _) => { DropBar.Clear(row); row.Background = selected ? UI.Raised : Brushes.Transparent; };
        row.Drop += (_, e) =>
        {
            DropBar.Clear(row);
            if (e.Data.GetData(CategoryFormat) is Guid moved)
            {
                var from = Model.Config.Categories.FindIndex(x => x.Id == moved);
                var insertAt = DropBar.After(row, e, false) ? index + 1 : index;
                var to = from < insertAt ? insertAt - 1 : insertAt;
                if (from >= 0 && to != from) { Model.Config.MoveCategory(from, to); Changed(); }
                return;
            }
            if (e.Data.GetData(ItemsFormat) is List<object> items) DropItems(items, c.Id, null, null);
            else if (e.Data.GetData(DataFormats.FileDrop) is string[] files) ImportPresets(files, c.Id, null);
            else if (e.Data.GetData(EntriesFormat) is (Guid from, List<Guid> ids) && from != c.Id) MoveToCategory(from, ids, c.Id);
        };
        return row;
    }

    void MoveToCategory(Guid from, List<Guid> ids, Guid to)
    {
        Model.Config.MoveEntries(ids, to, from);
        selectedEntries.Clear();
        Changed();
    }

    /// <summary>Kinds of track this category opens on; one that belongs to another category names it (choosing takes it over).</summary>
    List<UI.MenuItem> TrackTypeItems(Category c)
    {
        var items = Enum.GetValues<TrackType>().Select(type =>
        {
            (string, bool) State()
            {
                var owner = Model.Config.CategoryFor(type);
                var on = owner?.Id == c.Id;
                return (type.Label() + (owner == null || on ? "" : Loc.T($" (jetzt „{owner.Name}“)", $" (now “{owner.Name}”)")), on);
            }
            return new UI.MenuItem(type.Label(), () => { Model.Config.SetTrackType(type, c.Id, !State().Item2); Changed(); }) { Switch = State };
        }).ToList();
        if (Model.Config.CategoryPlacement == CategoryPlacement.Hidden)
        {
            items.Add(UI.Separator);
            items.Add(UI.Header(Loc.T("Wirkt nicht im LES-Modus (Kategorien aus)", "No effect in LES mode (categories off)")));
        }
        return items;
    }

    // MARK: Panel preview (right)

    FrameworkElement Preview()
    {
        var category = Selected;
        if (category == null) return new Border();
        Entry? folder = null;   // folders open as a pop-over beside their pad
        var entries = folder?.Children ?? category.Entries;

        var toggle = UI.Link(Loc.T("Panel-Vorschau", "Panel preview"), () => { padPreview = !padPreview; Window.Redraw(); }, padPreview ? "" : "", accent: padPreview);
        Border? folderButton = null;
        folderButton = UI.IconButton("", () =>
        {
            if (UI.Ask(Window, Loc.T("Neuer Ordner", "New folder"), Loc.T("Ordner", "Folder")) is { Length: > 0 } n) { Model.Config.AddFolder(n, category.Id); Changed(); }
        }, Loc.T("Neuer Ordner", "New folder"));
        Border? live = null;
        live = UI.IconButton("", () => UI.Menu(live!, Enum.GetValues<LiveActionKind>().Select(k =>
            new UI.MenuItem(k.Title(), () => Add(new List<object> { k }, category.Id, null), Glyph: IconGlyphs.Glyph(k.IconID()))).ToList(), atMouse: false),
            Loc.T("Live-Befehl hinzufügen", "Add a Live command"));
        var chain = UI.IconButton("", () => ChainEditor.Create(Window, Model, category.Id, browserSelection.OfType<PluginItem>().ToList()), Loc.T("Neue Kette …", "New chain …"));
        var template = UI.IconButton("\uE9E9", () => ChainEditor.CreateTrack(Window, Model, category.Id), Loc.T("Neue Spur-Vorlage …", "New track template …"));
        var line = UI.IconButton("\uE738", () => NewSeparator(category), Loc.T("Neue Trennlinie (unter der Auswahl, sonst am Ende)", "New separator line (below the selection, else at the end)"));
        var head = new StackPanel();
        head.Children.Add(Head(folder?.Title ?? category.Name, entries.Count(x => !x.IsSeparator).ToString(), toggle.Setting(SettingID.PanelPreview), chain.Setting(SettingID.Chains), template.Setting(SettingID.TrackTemplates), live, line, folderButton.Setting(SettingID.Folders)));
        var hints = new WrapPanel { Margin = new Thickness(0, -4, 0, 14) };
        foreach (var (key, text) in new[] { (Loc.T("Umschalt", "Shift"), Loc.T("Bereich", "range")), (Loc.T("Strg", "Ctrl"), Loc.T("einzeln", "single")), (Loc.T("Strg/Win+G", "Ctrl/Win+G"), Loc.T("Ordner", "group")), (Loc.T("Strg+X Strg+V", "Ctrl+X Ctrl+V"), Loc.T("verschieben", "move")), (Loc.T("Entf", "Del"), Loc.T("entfernen", "remove")) })
        {
            var h = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 14, 4) };
            h.Children.Add(KeyChip(key));
            var t = UI.Text(text, 12.5, Theme.TextSecondary);
            t.Margin = new Thickness(6, 0, 0, 0);
            h.Children.Add(t);
            hints.Children.Add(h);
        }
        head.Children.Add(hints);
        if (Model.Config.CategoryPlacement == CategoryPlacement.Hidden && !category.IsFavorites)
            head.Children.Add(UI.Notice(Loc.T("Im LES-Modus deaktiviert", "Disabled in LES mode"),
                Loc.T("Diese Kategorie ist nicht im Panel, es zeigt nur Favoriten. Du kannst sie hier weiter sortieren und Einträge in Favoriten ziehen. Die Suche findet ihre Plugins trotzdem.",
                      "This category is not in the panel, it shows Favorites only. You can still sort it here and drag entries into Favorites. The search still finds its plugins.")));

        FrameworkElement body;
        if (entries.Count == 0)
            body = UI.Caption(Loc.T("Noch leer. Zieh Plugins von links hierher oder doppelklick sie.", "Still empty. Drag plugins here from the left or double-click them."));
        else body = padPreview ? Pads(category, folder, entries) : Rows(category, folder, entries);
        var offset = previewScroll.VerticalOffset;
        previewScroll.Content = body;
        Detach(previewScroll);
        previewScroll.Dispatcher.BeginInvoke(() => previewScroll.ScrollToVerticalOffset(offset), System.Windows.Threading.DispatcherPriority.Loaded);
        var drop = new Border { Child = previewScroll, Background = Brushes.Transparent, AllowDrop = true };
        drop.DragOver += (_, e) =>
        {
            e.Effects = e.Data.GetDataPresent(ItemsFormat) || e.Data.GetDataPresent(DataFormats.FileDrop) ? DragDropEffects.Copy
                : e.Data.GetDataPresent(EntriesFormat) ? DragDropEffects.Move : DragDropEffects.None;
            e.Handled = true;
        };
        drop.Drop += (_, e) =>
        {
            if (e.Data.GetData(ItemsFormat) is List<object> items) DropItems(items, category.Id, folder?.Id, null);
            else if (e.Data.GetData(DataFormats.FileDrop) is string[] files) ImportPresets(files, category.Id, folder?.Id);
            // The empty area is the end of the category.
            else if (e.Data.GetData(EntriesFormat) is (Guid from, List<Guid> ids)) DropEntries(from, ids, category.Id, null, null);
        };
        return Column(head, drop, Loc.T("Ziehen zum Umsortieren. Rechtsklick für Icon, Name und Farbe.", "Drag to reorder. Right-click for icon, name and colour."), divider: false);
    }

    /// <summary>Below the selected entry (in its folder), without a selection at the end.</summary>
    void NewSeparator(Category category)
    {
        Guid? folder = null, before = null;
        if (category.Entries.FindLastIndex(x => selectedEntries.Contains(x.Id) || x.Children?.Any(k => selectedEntries.Contains(k.Id)) == true) is var at and >= 0)
        {
            var parent = category.Entries[at];
            var child = selectedEntries.Contains(parent.Id) ? -1 : parent.Children!.FindLastIndex(k => selectedEntries.Contains(k.Id));
            if (child >= 0) { folder = parent.Id; before = Anchor(parent.Children!, child + 1); }
            else before = Anchor(category.Entries, at + 1);
        }
        var id = Model.Config.AddSeparator(category.Id, "", folder, before);
        selectedEntries.Clear();
        selectedEntries.Add(id);
        entryAnchor = id;
        Changed();
    }

    /// <summary>A track read in Live becomes a template in the open category.</summary>
    public void NewTemplate(TrackReading reading) { if (Selected is { } c) ChainEditor.CreateTrack(Window, Model, c.Id, reading); }

    static Border KeyChip(string key) => new()
    {
        Background = Theme.Ink(0.08), CornerRadius = new CornerRadius(Theme.Radius(4)), Padding = new Thickness(6, 1, 6, 1),
        Child = UI.Text(key, 11.5, Theme.TextPrimary, FontWeights.SemiBold),
    };

    /// <summary>The entry's ticks (a chain: of its steps), for the mark on its pad.</summary>
    InsertStyle StyleOf(Entry e) => e.IsFolder ? e.InsertStyle ?? new()
        : e.Chain != null ? (e.ChainStyles ?? new()).Aggregate(new InsertStyle(), (a, b) => a.Union(b))
        : e.Uri.Length == 0 ? new() : Model.Config.InsertStyleOf(Model.SearchIndex.Resolver.Resolve(e)?.Uri ?? e.Uri, Model.SearchIndex);

    /// <summary>The two switches for a right-click menu, for one or several entries, as a group of their own.</summary>
    IEnumerable<UI.MenuItem> StyleItems(IReadOnlyList<StyleTarget> targets)
    {
        if (targets.Count == 0) yield break;
        UI.MenuItem Tick(string title, string glyph, StyleTick tick)
        {
            bool On() => Model.Config.HasInsertStyle(tick, targets);
            return new(title, () => { Model.Config.SetInsertStyle(tick, !On(), targets); Changed(); }, Glyph: glyph) { Switch = () => (title, On()) };
        }
        yield return UI.Separator;
        yield return UI.Header(Loc.T("Beim Einfügen", "When Inserting"));
        yield return Tick(InsertStyleText.Fold, InsertStyleText.FoldGlyph, StyleTick.Fold);
        if (targets.Any(t => t.HasWindow)) yield return Tick(InsertStyleText.Closed, InsertStyleText.ClosedGlyph, StyleTick.KeepClosed);
    }

    PadData Data(Entry e, int? number)
    {
        var available = e.IsFolder || e.Action != null || e.Chain != null || Model.Catalog.Items.Count == 0 || Model.SearchIndex.Resolver.Resolve(e) != null;
        return new PadData(e.Title, e.IconID, Model.Config.ColorID(e), e.IsFolder, e.Children?.Count(x => !x.IsSeparator) ?? 0, Model.NewUris.Contains(e.Uri), available, number, StyleOf(e));
    }

    /// <summary>The entries as the panel draws them: its page layout (grid or list), pages one under the other.</summary>
    FrameworkElement Pads(Category category, Entry? folder, List<Entry> entries)
    {
        var layout = Model.Config.PanelPage;
        var isGrid = Model.Config.PanelStyle == PanelStyle.Grid;
        var height = isGrid ? Model.Config.PanelSize.ItemHeight + 38 : Model.Config.PanelSize.ItemHeight;
        var stack = new StackPanel();
        var placed = new PanelLayout(entries.Select(x => x.IsSeparator), layout);
        for (var p = 0; p < placed.PageCount; p++)
        {
            var grid = new Grid { Margin = new Thickness(0, 0, 0, 16) };
            var own = Enumerable.Range(0, entries.Count).Where(i => placed.Cells[i].Page == p).ToList();
            var columns = layout.ColumnMajor ? Math.Max(placed.Cells[own[^1]].Column + 1, Math.Min(layout.Columns, 2)) : layout.Columns;
            for (var c = 0; c < columns; c++) grid.ColumnDefinitions.Add(new ColumnDefinition());
            FrameworkElement Holder(int i) => PadHolder(category, folder, entries, i, placed.Cells[i].Slot ?? 0, entries[i].IsSeparator ? SeparatorLine.LineHeight : height);
            if (layout.ColumnMajor)
                for (var c = 0; c < columns; c++)
                {
                    var column = new StackPanel();
                    foreach (var i in own.Where(i => placed.Cells[i].Column == c)) column.Children.Add(Holder(i));
                    Grid.SetColumn(column, c);
                    grid.Children.Add(column);
                }
            else
                foreach (var i in own)
                {
                    // A new row of pads, or a line across the page (the next pads start below it).
                    var cell = placed.Cells[i];
                    var row = cell.Row + cell.Lines;
                    while (grid.RowDefinitions.Count <= row) grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
                    var pad = Holder(i);
                    Grid.SetRow(pad, row);
                    Grid.SetColumn(pad, cell.Column);
                    if (cell.IsSeparator) Grid.SetColumnSpan(pad, columns);
                    grid.Children.Add(pad);
                }
            if (placed.PageCount > 1) stack.Children.Add(UI.Text(Loc.T($"Seite {p + 1}", $"Page {p + 1}"), 11.5, Theme.TextTertiary, FontWeights.SemiBold));
            stack.Children.Add(grid);
        }
        return stack;
    }

    FrameworkElement PadHolder(Category category, Entry? folder, List<Entry> entries, int index, int slot, double height)
    {
        var e = entries[index];
        var isGrid = Model.Config.PanelStyle == PanelStyle.Grid;
        // The gaps between the pads belong to the pads: a drop on the marker lands there, not at the end.
        var holder = new Border { Padding = new Thickness(3), Height = height + 6, Background = Brushes.Transparent, Cursor = Cursors.Hand, AllowDrop = true };
        if (e.IsSeparator)
        {
            holder.Child = SeparatorLine.Build(e.Title, selectedEntries.Contains(e.Id));
            WireEntry(holder, category, folder, entries, index);
            return holder;
        }
        var data = Data(e, slot);
        bool Selected() => selectedEntries.Contains(e.Id);
        holder.Child = PadView.Build(data, isGrid, false, Selected());
        holder.MouseEnter += (_, _) => holder.Child = PadView.Build(data, isGrid, true, Selected());
        holder.MouseLeave += (_, _) => holder.Child = PadView.Build(data, isGrid, false, Selected());
        WireEntry(holder, category, folder, entries, index);
        if (e.IsFolder) holder.MouseEnter += (_, _) => HoverFolder(holder, category, e);
        return holder;
    }

    /// <summary>The entries as plain rows (preview switched off).</summary>
    FrameworkElement Rows(Category category, Entry? folder, List<Entry> entries)
    {
        var stack = new StackPanel();
        for (var i = 0; i < entries.Count; i++)
        {
            var e = entries[i];
            if (e.IsSeparator)
            {
                var separator = new Border { Padding = new Thickness(6, 3, 6, 3), Background = Brushes.Transparent, AllowDrop = true, Cursor = Cursors.Hand, Child = SeparatorLine.Build(e.Title, selectedEntries.Contains(e.Id)) };
                WireEntry(separator, category, folder, entries, i);
                stack.Children.Add(separator);
                continue;
            }
            var line = new DockPanel { LastChildFill = true };
            var color = Theme.LabelColor(Model.Config.ColorID(e));
            var icon = Theme.Icon(e.IconID, 14, color is { } c ? Theme.B(c) : Theme.TextSecondary);
            icon.Width = 26;
            DockPanel.SetDock(icon, Dock.Left);
            line.Children.Add(icon);
            if (InsertStyleText.Mark(StyleOf(e), Theme.TextTertiary) is { } mark) { DockPanel.SetDock(mark, Dock.Right); line.Children.Add(mark); }
            line.Children.Add(UI.Text(e.Title, 13.5));
            var row = new Border
            {
                Child = line, Padding = new Thickness(8, 7, 8, 7), CornerRadius = new CornerRadius(Theme.Radius(7)),
                Background = selectedEntries.Contains(e.Id) ? UI.AccentTint(0.2) : UI.Raised,
            };
            var holder = new Border { Child = row, Padding = new Thickness(0, 1, 0, 1), Background = Brushes.Transparent, AllowDrop = true, Cursor = Cursors.Hand };
            WireEntry(holder, category, folder, entries, i);
            stack.Children.Add(holder);
        }
        return stack;
    }

    /// <summary>Selection (click, Ctrl, Shift), open folders, rename, menu, drag to reorder, drops from the left.</summary>
    void WireEntry(Border element, Category category, Entry? folder, List<Entry> entries, int index)
    {
        var e = entries[index];
        element.PreviewMouseLeftButtonDown += (_, ev) =>
        {
            // Take the keyboard from the search field, so Del, Ctrl+G and Ctrl+A act on the pads.
            Keyboard.Focus(Window);
            dragStart = ev.GetPosition(Window);
            if (ev.ClickCount == 2)
            {
                ev.Handled = true;
                if (e.IsFolder) FolderPopover(element, category, e);
                else Rename(category, e);
                return;
            }
            if (Keyboard.Modifiers.HasFlag(ModifierKeys.Shift) && entryAnchor is { } a && entries.FindIndex(x => x.Id == a) is var ai and >= 0)
            {
                selectedEntries.Clear();
                for (var i = Math.Min(ai, index); i <= Math.Max(ai, index); i++) selectedEntries.Add(entries[i].Id);
            }
            else if (Keyboard.Modifiers.HasFlag(ModifierKeys.Control)) { if (!selectedEntries.Remove(e.Id)) selectedEntries.Add(e.Id); entryAnchor = e.Id; }
            else if (!selectedEntries.Contains(e.Id)) { selectedEntries.Clear(); selectedEntries.Add(e.Id); entryAnchor = e.Id; }
            else return;
            Window.Redraw();
        };
        element.MouseMove += (_, ev) =>
        {
            if (ev.LeftButton != MouseButtonState.Pressed || !Far(ev.GetPosition(Window))) return;
            var ids = selectedEntries.Contains(e.Id) ? entries.Where(x => selectedEntries.Contains(x.Id)).Select(x => x.Id).ToList() : new List<Guid> { e.Id };
            Drag(element, new DataObject(EntriesFormat, (category.Id, ids)), DragDropEffects.Move);
        };
        element.MouseRightButtonUp += (_, ev) =>
        {
            ev.Handled = true;
            if (!selectedEntries.Contains(e.Id)) { selectedEntries.Clear(); selectedEntries.Add(e.Id); entryAnchor = e.Id; }
            EntryMenu(element, category, e, folder);
        };
        // Onto a pad: the orange bar shows the gap the drop lands in (before or after it). Onto a folder: into the
        // folder, except its thin leading edge (left in the grid, top in a list), which drops in front of it — the Mac's rule.
        // (It used to be only the middle half, so drops near a folder's sides often landed next to it.)
        var horizontal = Model.Config.PanelStyle == PanelStyle.Grid && padPreview && !e.IsSeparator;
        bool IntoFolder(DragEventArgs ev)
        {
            if (!e.IsFolder) return false;
            var b = element;
            var p = ev.GetPosition(b);
            return horizontal ? p.X >= 12 : p.Y >= 10;
        }
        element.DragOver += (_, ev) =>
        {
            ev.Effects = DropEffect(ev.Data);
            if (ev.Effects != DragDropEffects.None)
            {
                if (IntoFolder(ev))
                {
                    DropBar.Clear(element);
                    element.Opacity = 0.6;
                    // Resting on a folder opens it (not for a folder being dragged: folders don't nest).
                    if (dragRest?.Folder != e.Id) dragRest = (e.Id, DateTime.UtcNow);
                    else if (DateTime.UtcNow - dragRest.Value.Since > TimeSpan.FromMilliseconds(600) &&
                             (ev.Data.GetData(EntriesFormat) is not (Guid _, List<Guid> dragged) || !category.Entries.Any(x => x.IsFolder && dragged.Contains(x.Id))))
                        FolderPopover(element, category, e);
                }
                else { element.Opacity = 1; DropBar.Show(element, ev, horizontal); }
            }
            ev.Handled = true;
        };
        element.DragLeave += (_, _) => { element.Opacity = 1; DropBar.Clear(element); dragRest = null; };
        element.Drop += (_, ev) =>
        {
            ev.Handled = true;
            element.Opacity = 1;
            var into = IntoFolder(ev);
            // A folder's leading edge always means "in front of it".
            var insertAt = !e.IsFolder && DropBar.After(element, ev, horizontal) ? index + 1 : index;
            DropBar.Clear(element);
            if (ev.Data.GetData(ItemsFormat) is List<object> items)
            {
                if (into) DropItems(items, category.Id, e.Id, null);
                else DropItems(items, category.Id, folder?.Id, Anchor(entries, insertAt));
                return;
            }
            if (ev.Data.GetData(DataFormats.FileDrop) is string[] files)
            {
                if (into) ImportPresets(files, category.Id, e.Id);
                else ImportPresets(files, category.Id, folder?.Id, Anchor(entries, insertAt));
                return;
            }
            if (ev.Data.GetData(EntriesFormat) is (Guid from, List<Guid> ids))
            {
                if (into && !ids.Contains(e.Id)) DropEntries(from, ids, category.Id, e.Id, null);
                else DropEntries(from, ids, category.Id, folder?.Id, Anchor(entries, insertAt, ids));
            }
        };
    }

    static PluginItem Item(Entry e) => new(e.Uri, e.Name, e.Source, e.Path);

    /// <summary>Double-click on a folder: its entries in a pop-over beside it (not "into" the folder), so they can be
    /// dragged straight back out, or new ones dropped in.</summary>
    void FolderPopover(FrameworkElement at, Category category, Entry folder)
    {
        if (openPopover is { IsOpen: true } && popoverFolder == folder.Id) return;
        if (openPopover != null) openPopover.IsOpen = false;
        var popup = new System.Windows.Controls.Primitives.Popup
        {
            // After a switch in the menu the pad has been drawn anew: then beside the mouse.
            PlacementTarget = at.IsLoaded ? at : Window, StaysOpen = true,
            Placement = at.IsLoaded ? System.Windows.Controls.Primitives.PlacementMode.Right : System.Windows.Controls.Primitives.PlacementMode.MousePoint, AllowsTransparency = true,
            HorizontalOffset = 6,
        };
        var list = new StackPanel { Width = 280 };
        var head = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(4, 2, 0, 10) };
        head.Children.Add(Theme.Icon("folder", 14, Theme.Accent));
        var title = UI.Text(folder.Title, 14, weight: FontWeights.Bold);
        title.Margin = new Thickness(8, 0, 0, 0);
        head.Children.Add(title);
        var count = UI.Text((folder.Children?.Count(x => !x.IsSeparator) ?? 0).ToString(), 12, Theme.TextTertiary, FontWeights.SemiBold);
        count.Margin = new Thickness(8, 0, 0, 0);
        head.Children.Add(count);
        list.Children.Add(head);
        var children = folder.Children ?? new List<Entry>();
        void DropInto(DragEventArgs ev, int at)
        {
            popup.IsOpen = false;
            if (ev.Data.GetData(ItemsFormat) is List<object> items) DropItems(items, category.Id, folder.Id, Anchor(children, at));
            else if (ev.Data.GetData(DataFormats.FileDrop) is string[] files) ImportPresets(files, category.Id, folder.Id, Anchor(children, at));
            else if (ev.Data.GetData(EntriesFormat) is (Guid from, List<Guid> ids)) DropEntries(from, ids, category.Id, folder.Id, Anchor(children, at, ids));
        }
        var number = 0;
        for (var i = 0; i < children.Count; i++)
        {
            var child = children[i];
            var height = child.IsSeparator ? SeparatorLine.LineHeight : Math.Max(38, Model.Config.PanelSize.ItemHeight);
            // The gap below belongs to the row, so a drop on the marker lands there.
            var holder = new Border { Height = height + 4, Padding = new Thickness(0, 0, 0, 4), Background = Brushes.Transparent, Cursor = Cursors.Hand, AllowDrop = true };
            if (child.IsSeparator) holder.Child = SeparatorLine.Build(child.Title);
            else
            {
                var data = Data(child, number++);
                holder.Child = PadView.Build(data, false, false);
                holder.MouseEnter += (_, _) => holder.Child = PadView.Build(data, false, true);
                holder.MouseLeave += (_, _) => holder.Child = PadView.Build(data, false, false);
            }
            var index = i;
            holder.DragOver += (_, ev) =>
            {
                ev.Handled = true;
                ev.Effects = DropEffect(ev.Data);
                if (ev.Effects != DragDropEffects.None) DropBar.Show(holder, ev, horizontal: false);
            };
            holder.DragLeave += (_, _) => DropBar.Clear(holder);
            holder.Drop += (_, ev) =>
            {
                ev.Handled = true;
                DropInto(ev, DropBar.After(holder, ev, false) ? index + 1 : index);
            };
            holder.PreviewMouseLeftButtonDown += (_, ev) => { dragStart = ev.GetPosition(Window); if (ev.ClickCount == 2) { popup.IsOpen = false; Rename(category, child); } };
            holder.MouseMove += (_, ev) =>
            {
                if (ev.LeftButton != MouseButtonState.Pressed || !Far(ev.GetPosition(Window))) return;
                // The list stays open for sorting inside the folder; it closes once the pointer leaves it.
                Drag(holder, new DataObject(EntriesFormat, (category.Id, new List<Guid> { child.Id })), DragDropEffects.Move);
            };
            // The same right-click menu as every other entry: name, icon, colour, shortcut, take out, remove.
            holder.MouseRightButtonUp += (_, ev) =>
            {
                ev.Handled = true;
                selectedEntries.Clear();
                selectedEntries.Add(child.Id);
                entryAnchor = child.Id;
                EntryMenu(holder, category, child, folder);
            };
            list.Children.Add(holder);
        }
        if (children.Count == 0) list.Children.Add(UI.Caption(Loc.T("Leer. Zieh Plugins hierher.", "Empty. Drag plugins here.")));
        var hint = UI.Caption(Loc.T("Zum Herausnehmen aus dem Fenster ziehen.", "Drag out of this window to take entries out."));
        hint.Margin = new Thickness(4, 8, 0, 0);
        list.Children.Add(hint);
        var box = new Border
        {
            Child = new ScrollViewer { Content = list, MaxHeight = 560, VerticalScrollBarVisibility = ScrollBarVisibility.Auto },
            Background = UI.Surface, BorderBrush = Theme.Accent, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(Theme.Radius(12)),
            Padding = new Thickness(10), Margin = new Thickness(0, 0, 14, 14), AllowDrop = true,
            Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 22, ShadowDepth = 5, Opacity = 0.5, Color = Colors.Black },
        };
        box.DragOver += (_, e) => { e.Effects = DropEffect(e.Data); e.Handled = true; };
        box.Drop += (_, e) => { e.Handled = true; DropInto(e, children.Count); };
        popup.Child = box;
        openPopover = popup;
        popoverFolder = folder.Id;
        popoverAnchor = at;
        box.MouseLeave += (_, _) => SchedulePopoverClose();
        at.MouseLeave += (_, _) => SchedulePopoverClose();
        box.MouseEnter += (_, _) => popoverLeftAt = null;
        popoverLeftAt = null;
        popup.IsOpen = true;
        EnsureTimer();
        popoverTimer.Start();
    }

    System.Windows.Controls.Primitives.Popup? openPopover;
    Guid? popoverFolder;
    FrameworkElement? popoverAnchor;
    readonly System.Windows.Threading.DispatcherTimer popoverTimer = new() { Interval = TimeSpan.FromMilliseconds(260) };

    DateTime? popoverLeftAt;

    /// <summary>Hovering a folder pad opens its pop-over right away (not while a button is held, e.g. dragging).</summary>
    void HoverFolder(FrameworkElement pad, Category category, Entry folder)
    {
        if (Mouse.LeftButton == MouseButtonState.Pressed) return;
        FolderPopover(pad, category, folder);
    }

    /// <summary>Leaving starts the grace period; the poll closes the pop-over unless the pointer comes back.</summary>
    void SchedulePopoverClose() { if (openPopover != null) popoverLeftAt ??= DateTime.UtcNow; }

    bool timerWired;
    /// <summary>While a pop-over is open, check where the pointer really is (leave events don't always arrive):
    /// outside both the folder pad and the pop-over for 150 ms closes it.</summary>
    void EnsureTimer()
    {
        if (timerWired) return;
        timerWired = true;
        popoverTimer.Interval = TimeSpan.FromMilliseconds(100);
        popoverTimer.Tick += (_, _) =>
        {
            if (openPopover is not { IsOpen: true } popup) { popoverTimer.Stop(); return; }
            if (!dragging && Mouse.LeftButton == MouseButtonState.Pressed) { popoverLeftAt = null; return; }
            Native.GetCursorPos(out var p);
            if (ScreenRect.Contains(popup.Child as FrameworkElement, p) || ScreenRect.Contains(popoverAnchor, p)) { popoverLeftAt = null; return; }
            popoverLeftAt ??= DateTime.UtcNow;
            if (DateTime.UtcNow - popoverLeftAt < TimeSpan.FromMilliseconds(150)) return;
            popup.IsOpen = false;
            openPopover = null;
            popoverFolder = null;
            popoverTimer.Stop();
        };
    }

    /// <summary>Preset files from Explorer: the ones Live lists are found, the others copied into the preset folder
    /// (Search &amp; Projects) and picked up once Live has scanned them. With a category, they are added to it too.</summary>
    async void ImportPresets(string[] paths, Guid? category, Guid? folder, Guid? before = null)
    {
        var files = paths.SelectMany(p => System.IO.Directory.Exists(p) ? System.IO.Directory.EnumerateFiles(p, "*", System.IO.SearchOption.AllDirectories) : new[] { p })
            .Where(PresetFormat.IsPresetFile).ToList();
        if (files.Count == 0)
        {
            UI.Tell(Window, Loc.T("Keine Presets", "No presets"), Loc.T("Ziehen kannst du .adg, .adv, .vstpreset, .fxp, .fxb und .amxd.", "You can drag in .adg, .adv, .vstpreset, .fxp, .fxb and .amxd files."));
            return;
        }
        var library = ScriptInstaller.UserLibrary;
        List<string> AddFound(List<string> list)
        {
            var missing = new List<string>();
            var found = new List<object>();
            foreach (var f in list)
                if (PresetImport.Match(f, Model.Catalog.Items, library) is { } item) found.Add(item); else missing.Add(f);
            if (found.Count > 0 && category is { } target) DropItems(found, target, folder, before);
            return missing;
        }
        var missing = AddFound(files);
        if (missing.Count == 0) { if (category == null) Model.Hud.Show(Loc.T("Schon in Live", "Already in Live")); return; }
        try { await Model.Catalog.Refresh(rescan: true); } catch (Exception) { }
        missing = AddFound(missing);
        if (missing.Count == 0) return;
        var settings = WindowsSettings.Current;
        var target = settings.PresetFolder;
        var names = string.Join("\n", missing.Select(System.IO.Path.GetFileName).Take(8));
        if (settings.Folders.Count > 1)
        {
            var pick = UI.Choose(Window, Loc.T("Wohin kopieren?", "Copy where?"),
                Loc.T($"Live kennt diese Presets noch nicht:\n{names}\n\nHYNE ASM kopiert sie in einen deiner Preset-Ordner. Die Originale bleiben, wo sie sind.",
                      $"Live doesn't know these presets yet:\n{names}\n\nHYNE ASM copies them into one of your preset folders. The originals stay where they are."),
                settings.Folders.Select(f => (System.IO.Path.GetFileName(f.TrimEnd('\\', '/')), f)).ToList(), Math.Clamp(settings.DefaultPresetFolder, 0, settings.Folders.Count - 1));
            if (pick is not { } chosen) return;
            target = settings.Folders[chosen];
        }
        else if (!UI.Confirm(Window, Loc.T("Presets kopieren?", "Copy the presets?"),
                Loc.T($"Live kennt diese Presets noch nicht:\n{names}\n\nHYNE ASM kopiert sie nach „{target}“, damit Live sie laden kann. Die Originale bleiben, wo sie sind.",
                      $"Live doesn't know these presets yet:\n{names}\n\nHYNE ASM copies them to “{target}” so Live can load them. The originals stay where they are."),
                Loc.T("Kopieren", "Copy"))) return;
        var copies = new List<string>();
        foreach (var file in missing)
        {
            try
            {
                System.IO.Directory.CreateDirectory(target);
                var name = System.IO.Path.GetFileNameWithoutExtension(file);
                var ext = System.IO.Path.GetExtension(file);
                var dest = System.IO.Path.Combine(target, name + ext);
                for (var n = 2; System.IO.File.Exists(dest); n++) dest = System.IO.Path.Combine(target, $"{name} {n}{ext}");
                System.IO.File.Copy(file, dest);
                copies.Add(dest);
            }
            catch (Exception ex) { UI.Tell(Window, Loc.T("Kopieren fehlgeschlagen", "Copy failed"), System.IO.Path.GetFileName(file) + ": " + ex.Message); }
        }
        Model.Hud.Show(Loc.T($"{copies.Count} kopiert – Live liest sie ein …", $"{copies.Count} copied – Live is scanning …"));
        // Live scans the User Library on its own (~6 s). Each check makes Live walk its browser, so check sparingly.
        for (var i = 0; i < 6 && copies.Count > 0; i++)
        {
            await System.Threading.Tasks.Task.Delay(3000);
            try { await Model.Catalog.Refresh(rescan: true); } catch (Exception) { }
            copies = AddFound(copies);
        }
        if (copies.Count > 0)
            UI.Tell(Window, Loc.T("Noch nicht in Live", "Not in Live yet"),
                Loc.T($"Live hat {copies.Count} Preset(s) noch nicht eingelesen. Liegt der Ordner außerhalb der User Library, füg ihn in Live unter „Orte“ hinzu. Danach die Liste mit ↻ neu laden.",
                      $"Live hasn't picked up {copies.Count} preset(s) yet. If the folder is outside the User Library, add it in Live under “Places”. Then reload the list with ↻."));
        else Model.Hud.Show(Loc.T("Presets sind in Live", "Presets are in Live"));
    }


    void Rename(Category category, Entry e)
    {
        if (e.IsSeparator)
        {
            if (UI.Ask(Window, Loc.T("Text der Trennlinie", "Text on the line"), e.Name, Loc.T("Leer lassen für eine Linie ohne Text.", "Leave empty for a plain line.")) is { } text)
            { Model.Config.RenameSeparator(e.Id, category.Id, text); Changed(); }
            return;
        }
        if (e.IsFolder)
        {
            if (UI.Ask(Window, Loc.T("Ordner umbenennen", "Rename folder"), e.Name) is { Length: > 0 } n) { Model.Config.RenameFolder(e.Id, category.Id, n); Changed(); }
            return;
        }
        var name = UI.Ask(Window, Loc.T("Anzeigename", "Display name"), e.Title, Loc.T($"Leer lassen für den Originalnamen „{e.Name}“.", $"Leave empty for the original name “{e.Name}”."));
        if (name == null) return;
        Model.Config.SetDisplayName(name.Length == 0 || name == e.Name ? null : name, e.Id, category.Id);
        Changed();
    }

    void EntryMenu(FrameworkElement at, Category category, Entry e, Entry? folder)
    {
        var ids = selectedEntries.ToList();
        var many = ids.Count > 1;
        var items = new List<UI.MenuItem>();
        var separators = category.Entries.SelectMany(x => (x.Children ?? new()).Append(x)).Where(x => x.IsSeparator).Select(x => x.Id).ToHashSet();
        var onlyLines = ids.All(separators.Contains);   // no icon, colour or folder of their own
        if (!onlyLines)
        {
            items.Add(ColorChoices.Row(Model, Window, e.ColorID, color => SetColor(category, ids, color), Loc.T("Keine (Regel folgen)", "None (follow the rules)")));
            items.Add(UI.Separator);
        }
        if (!many)
        {
            items.Add(new(Loc.T("Umbenennen …", "Rename …"), () => Rename(category, e), Glyph: ""));
        }
        if (!many && e.IsSeparator && e.Name.Length > 0)
            items.Add(new(Loc.T("Text entfernen", "Remove text"), () => { Model.Config.RenameSeparator(e.Id, category.Id, ""); Changed(); }, Glyph: "\uE711"));
        if (!onlyLines) items.Add(new(Loc.T("Icon wählen …", "Choose icon …"), () => IconPicker(Window, category, ids, e.IconID), Glyph: IconGlyphs.Glyph(e.IconID)));
        if (!many && !e.IsFolder && !e.IsSeparator && e.Action == null && e.Chain == null)
            items.Add(new(Loc.T("Tastenkürzel …", "Shortcut …"), () => ShortcutDialog.Show(Window, Model, Item(e), e.Title), Glyph: ""));
        if (!many && e.IsFolder) items.Add(new(Loc.T("Öffnen", "Open"), () => FolderPopover(at, category, e), Glyph: "\uE8DA"));
        if (!many && e.Chain != null) items.Add(new(e.Track != null ? Loc.T("Spur-Vorlage bearbeiten …", "Edit track template …") : Loc.T("Kette bearbeiten …", "Edit chain …"), () => ChainEditor.Edit(Window, Model, category.Id, e), Glyph: e.Track != null ? "\uE9E9" : "\uE71B"));
        items.AddRange(StyleItems(StyleTarget.Of(category.Entries.SelectMany(x => (x.Children ?? new()).Prepend(x)).Where(x => ids.Contains(x.Id)), Model.SearchIndex)));
        items.Add(UI.Separator);
        var folders = category.Entries.Where(x => x.IsFolder && x.Id != folder?.Id && !ids.Contains(x.Id)).ToList();
        if (!e.IsFolder && folders.Count > 0)
            items.Add(new(Loc.T("In Ordner", "Into folder"), Submenu: folders.Select(f => new UI.MenuItem(f.Title, () => { foreach (var id in ids) Model.Config.MoveEntry(id, f.Id, category.Id); Changed(); }, Glyph: "")).ToList(), Glyph: ""));
        if (folder != null) items.Add(new(Loc.T("Aus dem Ordner nehmen", "Take out of the folder"), () => { foreach (var id in ids) Model.Config.MoveEntry(id, null, category.Id); Changed(); }, Glyph: ""));
        if (folder == null && !e.IsFolder && !onlyLines) items.Add(new(Loc.T("Als Ordner gruppieren …", "Group into a folder …") + Loc.T("   Strg+G", "   Ctrl+G"), () => Group(category), Glyph: ""));
        if (!many && e.IsFolder) items.Add(new(Loc.T("Ordner auflösen", "Dissolve folder"), () => { Model.Config.DissolveFolder(e.Id, category.Id); Changed(); }, Glyph: ""));
        var others = Model.Config.Categories.Where(c => c.Id != category.Id).ToList();
        if (others.Count > 0)
            items.Add(new(Loc.T("In Kategorie verschieben", "Move to category"), Submenu: others.Select(c => new UI.MenuItem(c.Name, () => MoveToCategory(category.Id, ids, c.Id))).ToList(), Glyph: ""));
        items.Add(UI.Separator);
        items.Add(new(many ? Loc.T($"{ids.Count} entfernen", $"Remove {ids.Count}") : Loc.T("Entfernen", "Remove"), () => RemoveSelected(category), Glyph: "") { Danger = true });
        UI.Menu(at, items);
    }

    /// <summary>The icon grid (search, own icons, import); applies to every selected entry.</summary>
    void IconPicker(FrameworkElement at, Category category, List<Guid> ids, string current) =>
        IconPickerPopup.Show(at, current, icon =>
        {
            foreach (var entry in ids) Model.Config.SetIcon(icon, entry, category.Id);
            Changed();
        });

    void SetColor(Category category, List<Guid> ids, string? color)
    {
        foreach (var id in ids) Model.Config.SetColor(color, id, category.Id);
        Changed();
    }

    void RemoveSelected(Category category)
    {
        foreach (var id in selectedEntries.ToList()) Model.Config.RemoveEntry(id, category.Id);
        selectedEntries.Clear();
        Changed();
    }

    /// <summary>Ctrl+G: the selected entries into a new folder, where the first of them was.</summary>
    public void GroupSelection() { if (Selected is { } c) Group(c); }

    void Group(Category category)
    {
        var ids = category.Entries.Where(x => selectedEntries.Contains(x.Id) && !x.IsFolder && !x.IsSeparator).Select(x => x.Id).ToList();
        if (ids.Count == 0)
        {
            Model.Hud.Show(Loc.T("Erst Einträge markieren (Klick, Umschalt oder Strg)", "Select entries first (click, Shift or Ctrl)"));
            return;
        }
        if (UI.Ask(Window, Loc.T("Neuer Ordner", "New folder"), Loc.T("Ordner", "Folder")) is not { Length: > 0 } name) return;
        var first = category.Entries.FindIndex(x => x.Id == ids[0]);
        var folderId = Model.Config.AddFolder(name, category.Id);
        foreach (var id in ids) Model.Config.MoveEntry(id, folderId, category.Id);
        var at = category.Entries.FindIndex(x => x.Id == folderId);
        Model.Config.MoveEntry(category.Id, null, at, Math.Min(first, category.Entries.Count - 1));
        selectedEntries.Clear();
        Changed();
    }

    public override bool Key(KeyEventArgs e)
    {
        if (searchBox?.IsKeyboardFocused == true || Selected is not { } category) return false;
        if ((e.Key == System.Windows.Input.Key.Delete || e.Key == System.Windows.Input.Key.Back) && selectedEntries.Count > 0) { RemoveSelected(category); return true; }
        if (e.Key == System.Windows.Input.Key.G && Keyboard.Modifiers == ModifierKeys.Control) { Group(category); return true; }
        if (e.Key == System.Windows.Input.Key.A && Keyboard.Modifiers == ModifierKeys.Control)
        {
            var list = category.Entries;
            foreach (var x in list) selectedEntries.Add(x.Id);
            Window.Redraw();
            return true;
        }
        if (e.Key == System.Windows.Input.Key.Escape && selectedEntries.Count > 0) { selectedEntries.Clear(); Window.Redraw(); return true; }
        // Ctrl+C / Ctrl+X / Ctrl+V on the pads (a text field being edited keeps them for its text).
        if (Keyboard.Modifiers == ModifierKeys.Control && Keyboard.FocusedElement is not TextBox)
        {
            if (e.Key == System.Windows.Input.Key.C) { CopySelected(category, cut: false); return true; }
            if (e.Key == System.Windows.Input.Key.X) { CopySelected(category, cut: true); return true; }
            if (e.Key == System.Windows.Input.Key.V) { Paste(category); return true; }
        }
        return false;
    }

    // MARK: Copy, cut, paste

    /// <summary>Copied (Ctrl+C) or cut (Ctrl+X) pads, put back with Ctrl+V.</summary>
    EntryClipboard? entryClipboard;

    void CopySelected(Category category, bool cut)
    {
        if (Model.Config.Clipboard(selectedEntries, category.Id, cut) is not { } clip) return;
        entryClipboard = clip;
        var n = clip.Entries.Count;
        Model.Hud.Show(cut ? Loc.T($"{n} ausgeschnitten – mit Strg+V woanders einsetzen", $"{n} cut. Press Ctrl+V where they should go.")
                           : Loc.T($"{n} kopiert", $"{n} copied"));
    }

    /// <summary>Into the open folder pop-over; else into a selected folder; else right after the selected pad (in its
    /// folder, if it sits in one); else at the end of the category. Same as the Mac.</summary>
    void Paste(Category category)
    {
        if (entryClipboard is not { } clip) return;
        Guid? folder = null, anchor = null;
        if (openPopover is { IsOpen: true } && popoverFolder is { } open && category.Entries.Any(x => x.Id == open)) folder = open;
        else if ((entryAnchor is { } a && selectedEntries.Contains(a) ? a : selectedEntries.Count == 1 ? selectedEntries.First() : (Guid?)null) is { } target)
        {
            var top = category.Entries.FirstOrDefault(x => x.Id == target);
            if (top is { IsFolder: true }) folder = top.Id;
            else
            {
                var parent = top == null ? category.Entries.FirstOrDefault(x => x.Children?.Any(k => k.Id == target) == true) : null;
                folder = parent?.Id;
                var list = parent?.Children ?? category.Entries;
                var moving = clip.IsCut ? clip.Entries.Select(x => x.Id).ToHashSet() : new HashSet<Guid>();
                var i = list.FindIndex(x => x.Id == target);
                anchor = i < 0 ? null : list.Skip(i + 1).FirstOrDefault(x => !moving.Contains(x.Id))?.Id;
            }
        }
        var pasted = Model.Config.Paste(clip, category.Id, folder, anchor);
        if (clip.IsCut) entryClipboard = clip with { IsCut = false }; // pasting again makes copies
        if (pasted.Count > 0)
        {
            selectedEntries.Clear();
            foreach (var id in pasted) selectedEntries.Add(id);
            entryAnchor = pasted[^1];
        }
        if (openPopover != null) openPopover.IsOpen = false;
        Changed();
    }
}
