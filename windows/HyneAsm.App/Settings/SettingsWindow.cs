using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>The settings window, laid out like the Mac's: sidebar with a search field, the pages (glowing selection), Live
/// status and language at the bottom; the page on the right.</summary>
sealed class SettingsWindow : Window
{
    readonly AppModel model;
    readonly Grid root = new();
    readonly ContentControl content = new();
    readonly ContentControl nav = new() { Focusable = false };
    readonly Dictionary<SettingsPage, Page> made = new();
    SettingsPage current;
    SettingsPage? drawn;
    bool redrawing;
    /// <summary>The text in the search field, and which result the arrow keys have picked.</summary>
    string query = "";
    int picked;
    TextBox? searchBox;
    /// <summary>A setting that only exists in a right-click menu: the Library shows where to click.</summary>
    SettingInfo? hint;

    public SettingsWindow(AppModel model, SettingsPage startPage = SettingsPage.Library)
    {
        this.model = model;
        Title = Loc.T("HYNE ASM – Einstellungen", "HYNE ASM – Settings");
        Width = 1320; Height = 820; MinWidth = 1120; MinHeight = 600;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Icon = TrayIcon.ImageSource();
        current = startPage;
        root.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(272) });
        root.ColumnDefinitions.Add(new ColumnDefinition());
        Grid.SetColumn(content, 1);
        Content = root;
        model.Changed += OnModelChanged;
        model.Updater.Changed += OnUpdaterChanged;
        Closed += (_, _) => { model.Changed -= OnModelChanged; model.Updater.Changed -= OnUpdaterChanged; };
        Activated += (_, _) => { if (NeedsYou != drawnNeedsYou) Redraw(); };   // Live was opened or closed meanwhile
        PreviewKeyDown += (_, e) =>
        {
            if (searchBox?.IsKeyboardFocused == true) { e.Handled = SearchKey(e.Key); return; }
            if (e.Key == Key.Z && Keyboard.Modifiers == ModifierKeys.Control && Keyboard.FocusedElement is not TextBox) { Undo(); e.Handled = true; return; }
            if (Page.Key(e)) e.Handled = true;
        };
        Redraw();
    }

    static (string Icon, Func<AppModel, SettingsWindow, Page> Make) Look(SettingsPage page) => page switch
    {
        SettingsPage.Library => ("\uF0E2", (m, w) => new LibraryPage(m, w)),
        SettingsPage.Profiles => ("\uE716", (m, w) => new ProfilesPage(m, w)),
        SettingsPage.Appearance => ("\uE790", (m, w) => new AppearancePage(m, w)),
        SettingsPage.Open => ("\uE765", (m, w) => new ShortcutsPage(m, w)),
        SettingsPage.Insert => ("\uE737", (m, w) => new InsertPage(m, w)),
        SettingsPage.Search => ("\uE721", (m, w) => new SearchPage(m, w)),
        SettingsPage.Stats => ("\uE9D2", (m, w) => new StatsPage(m, w)),
        _ => ("\uE71B", (m, w) => new ConnectionPage(m, w)),
    };

    Page Page => made.TryGetValue(current, out var p) ? p : made[current] = Look(current).Make(model, this);

    void OnModelChanged() => Redraw();

    string? drawnUpdate;

    /// <summary>A new version also shows in the sidebar; everything else only changes its card.</summary>
    void OnUpdaterChanged()
    {
        if (model.Updater.Update?.Version != drawnUpdate) Redraw();
        else if (Page is ConnectionPage page) page.RefreshUpdates();
    }

    /// <summary>A track read in Live: opens the editor for a new template in the Library.</summary>
    public void NewTemplate(TrackReading reading)
    {
        Select(SettingsPage.Library);
        ((LibraryPage)Page).NewTemplate(reading);
    }

    public void Select(SettingsPage page) { hint = null; current = page; Redraw(); }

    /// <summary>Opens the page the setting is on, scrolls to it and lights it up.</summary>
    public void Go(SettingID setting)
    {
        if (SettingsSearch.All.FirstOrDefault(i => i.Id == setting) is not { } info) return;
        hint = info.RightClickHint != null ? info : null;
        current = info.Page ?? current;
        Page.Reveal(setting);
        Redraw();
        Dispatcher.BeginInvoke(() => SettingMarks.Show(this, setting), System.Windows.Threading.DispatcherPriority.Loaded);
    }

    /// <summary>For a text field on a page that saves while typing: a redraw would take the field away.</summary>
    public void WithoutRedraw(Action change)
    {
        var before = redrawing;
        redrawing = true;
        try { change(); } finally { redrawing = before; }
    }

    /// <summary>Something on the Connection page is left to do. Live simply not being open doesn't count.</summary>
    bool NeedsYou => ScriptInstaller.State == ScriptState.Outdated || model.RunsOldScript ||
        (!model.IsConnected && (ScriptInstaller.State == ScriptState.Missing || model.IsLiveRunning));
    bool drawnNeedsYou;

    /// <summary>Ctrl+Z / Win+Z: back one change.</summary>
    public void Undo()
    {
        if (model.Undo()) model.Hud.Show(Loc.T("Rückgängig", "Undone"), 0.6);
        else model.Hud.Show(Loc.T("Nichts mehr rückgängig zu machen", "Nothing left to undo"), 0.9);
    }

    /// <summary>Win+G from the keyboard hook (Windows would otherwise open the Game Bar).</summary>
    public void GroupSelection() { if (Page is LibraryPage library) library.GroupSelection(); }

    /// <summary>Re-reads the config into the sidebar and the page (pages keep their own state, e.g. a search).</summary>
    public void Redraw()
    {
        if (redrawing) return;
        redrawing = true;
        try
        {
            // Every change redraws the page with new scroll areas, which start at the top. On the same page the
            // positions are taken over, so picking a colour or a category doesn't jump the page back up.
            var samePage = drawn == current;
            var sidebarOffsets = samePage && root.Children.Count > 0 ? ScrollOffsets(root.Children[0]) : null;
            var pageOffsets = samePage ? ScrollOffsets(content) : null;
            FontFamily = Theme.Font;
            Background = UI.Canvas;
            UI.ThemeTitleBar(this);
            var searching = searchBox?.IsKeyboardFocused == true;
            var caret = searchBox?.CaretIndex ?? 0;
            root.Children.Clear();
            var sidebar = Sidebar();
            root.Children.Add(sidebar);
            if (!samePage) Page.Shown();
            content.Content = hint == null ? Page.Build() : WithHint(hint, Page.Build());
            root.Children.Add(content);
            drawn = current;
            if (searching) Dispatcher.BeginInvoke(() => { searchBox!.Focus(); searchBox.CaretIndex = caret; }, System.Windows.Threading.DispatcherPriority.Loaded);
            if (sidebarOffsets != null || pageOffsets != null)
                Dispatcher.BeginInvoke(() =>
                {
                    RestoreOffsets(sidebar, sidebarOffsets);
                    RestoreOffsets(content, pageOffsets);
                }, System.Windows.Threading.DispatcherPriority.Loaded);
        }
        finally { redrawing = false; }
    }

    /// <summary>Vertical positions of the scroll areas under <paramref name="element"/>, outermost first.</summary>
    static List<double> ScrollOffsets(DependencyObject element) => ScrollViewers(element).Select(s => s.VerticalOffset).ToList();

    /// <summary>Puts the positions back: the outermost area (the page itself) always, the others when the page still
    /// has the same scroll areas.</summary>
    static void RestoreOffsets(DependencyObject element, List<double>? offsets)
    {
        if (offsets is not { Count: > 0 }) return;
        var viewers = ScrollViewers(element);
        if (viewers.Count == 0) return;
        if (viewers.Count != offsets.Count) { viewers[0].ScrollToVerticalOffset(offsets[0]); return; }
        for (var i = 0; i < viewers.Count; i++)
            if (offsets[i] > 0 && viewers[i].VerticalOffset == 0) viewers[i].ScrollToVerticalOffset(offsets[i]);
    }

    static List<ScrollViewer> ScrollViewers(DependencyObject element)
    {
        var found = new List<ScrollViewer>();
        void Walk(DependencyObject e)
        {
            if (e is ScrollViewer s) found.Add(s);
            var n = e is Visual or System.Windows.Media.Media3D.Visual3D ? VisualTreeHelper.GetChildrenCount(e) : 0;
            for (var i = 0; i < n; i++) Walk(VisualTreeHelper.GetChild(e, i));
        }
        Walk(element);
        return found;
    }

    UIElement Sidebar()
    {
        drawnNeedsYou = NeedsYou;
        var brand = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(18, 16, 10, 18) };
        var logo = new Image { Source = TrayIcon.ImageSource(), Width = 38, Height = 38, Margin = new Thickness(0, 0, 12, 0) };
        RenderOptions.SetBitmapScalingMode(logo, BitmapScalingMode.HighQuality);
        brand.Children.Add(logo);
        var name = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        name.Children.Add(UI.Text("HYNE ASM", 17, weight: FontWeights.Bold));
        name.Children.Add(UI.Text("Ableton Shortcuts Manager", 12, Theme.TextSecondary));
        brand.Children.Add(name);
        var (field, box) = UI.SearchField(query, Loc.T("Einstellungen suchen", "Search settings"));
        searchBox = box;
        field.Margin = new Thickness(12, 0, 12, 10);
        box.TextChanged += (_, _) => { query = box.Text; picked = 0; FillNav(); };
        FillNav();
        nav.Margin = new Thickness(10, 0, 10, 10);

        var bottom = new StackPanel { Margin = new Thickness(14, 0, 14, 14) };
        var status = new Grid { Margin = new Thickness(0, 0, 0, 12) };
        status.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(18) });
        status.ColumnDefinitions.Add(new ColumnDefinition());
        var script = model.IsConnected ? ScriptState.Installed : ScriptInstaller.State;
        status.Children.Add(UI.Dot(model.IsConnected ? Color.FromRgb(0x4C, 0xCC, 0x80) : script != ScriptState.Installed ? Color.FromRgb(0xF5, 0x9E, 0x3A) : Color.FromRgb(0x88, 0x84, 0x7E), 8));
        var lines = new StackPanel();
        lines.Children.Add(UI.Text(model.IsConnected ? Loc.T("Mit Live verbunden", "Connected to Live") : Loc.T("Live nicht verbunden", "Live not connected"), 13, weight: FontWeights.SemiBold));
        lines.Children.Add(UI.Text(model.IsConnected
            ? $"Live {model.Hello?.LiveVersion} · {Loc.Number(model.Catalog.Items.Count)} " + Loc.T("Einträge", "items")
            : script == ScriptState.Missing ? Loc.T("Live-Script installieren", "Install the Live script")
            : script == ScriptState.Outdated ? Loc.T("Live-Script aktualisieren", "Update the Live script")
            : Loc.T("In Live ASMbridge wählen", "Select ASMbridge in Live"), 12.5, Theme.TextSecondary));
        Grid.SetColumn(lines, 1);
        status.Children.Add(lines);
        status.Background = Brushes.Transparent;   // clickable between the words too
        status.Cursor = Cursors.Hand;
        status.MouseLeftButtonUp += (_, _) => Select(SettingsPage.Connection);
        drawnUpdate = model.Updater.Update?.Version;
        if (drawnUpdate != null)
        {
            var update = new Border
            {
                Child = UI.Text(Loc.T($"Update auf {drawnUpdate}", $"Update to {drawnUpdate}"), 13.5, Theme.Accent, FontWeights.SemiBold), Background = UI.AccentTint(0.12),
                CornerRadius = new CornerRadius(Theme.Radius(8)), Padding = new Thickness(12, 8, 12, 8), Margin = new Thickness(0, 0, 0, 12), Cursor = Cursors.Hand,
            };
            update.MouseLeftButtonUp += (_, _) => Go(SettingID.Updates);
            bottom.Children.Add(update);
        }
        bottom.Children.Add(status);
        bottom.Children.Add(LanguagePicker().Setting(SettingID.Language));
        var version = UI.Text("Version " + typeof(SettingsWindow).Assembly.GetName().Version?.ToString(3), 12, Theme.TextTertiary);
        version.Margin = new Thickness(2, 12, 0, 0);
        bottom.Children.Add(version);

        var dock = new DockPanel { LastChildFill = true };
        DockPanel.SetDock(bottom, Dock.Bottom);
        dock.Children.Add(bottom);
        DockPanel.SetDock(brand, Dock.Top);
        dock.Children.Add(brand);
        DockPanel.SetDock(field, Dock.Top);
        dock.Children.Add(field);
        if (nav.Parent is ScrollViewer old) old.Content = null;
        dock.Children.Add(UI.Scroll(nav));
        return new Border { Background = UI.Sidebar, BorderBrush = Theme.Stroke, BorderThickness = new Thickness(0, 0, 1, 0), Child = dock };
    }

    // MARK: Search and pages

    bool IsSearching => !string.IsNullOrWhiteSpace(query);

    /// <summary>The pages under their headings, or what the search found.</summary>
    void FillNav()
    {
        var list = new StackPanel();
        nav.Content = list;
        if (IsSearching)
        {
            var results = SettingsSearch.Results(query);
            for (var i = 0; i < results.Count; i++) list.Children.Add(ResultItem(results[i], i == picked));
            if (results.Count > 0) return;
            var none = UI.Text(Loc.T("Keine Einstellung gefunden", "No setting found"), 13, Theme.TextTertiary);
            none.HorizontalAlignment = HorizontalAlignment.Center;
            none.Margin = new Thickness(0, 18, 0, 0);
            list.Children.Add(none);
            return;
        }
        foreach (var group in Enum.GetValues<SettingsGroup>())
        {
            var label = UI.Text(group.Title().ToUpperInvariant(), 11.5, Theme.TextTertiary, FontWeights.SemiBold);
            label.Margin = new Thickness(8, group == SettingsGroup.Menu ? 4 : 16, 0, 4);
            list.Children.Add(label);
            foreach (var page in group.Pages()) list.Children.Add(SidebarItem(page));
        }
    }

    /// <summary>Arrows pick a result, Enter opens it, Esc clears the field.</summary>
    bool SearchKey(Key key)
    {
        if (!IsSearching) return false;
        var results = SettingsSearch.Results(query);
        switch (key)
        {
            case Key.Down: picked = Math.Min(picked + 1, Math.Max(results.Count - 1, 0)); FillNav(); return true;
            case Key.Up: picked = Math.Max(picked - 1, 0); FillNav(); return true;
            case Key.Enter: if (picked < results.Count) Open(results[picked]); return true;
            case Key.Escape: searchBox!.Text = ""; return true;
            default: return false;
        }
    }

    void Open(SettingInfo info)
    {
        query = "";
        picked = 0;
        Keyboard.ClearFocus();
        Go(info.Id);
    }

    UIElement ResultItem(SettingInfo info, bool selected)
    {
        var text = new StackPanel();
        text.Children.Add(UI.Text(info.Title, 14, selected ? Theme.TextPrimary : Theme.TextSecondary, FontWeights.SemiBold, wrap: true));
        text.Children.Add(UI.Text(info.Page?.Title() ?? Loc.T("Unten in dieser Leiste", "At the bottom of this bar"), 12, Theme.TextTertiary));
        var item = new Border
        {
            Child = text, Padding = new Thickness(10, 7, 10, 7), CornerRadius = new CornerRadius(Theme.Radius(9)), Cursor = Cursors.Hand,
            Background = selected ? UI.Raised : Brushes.Transparent, Margin = new Thickness(0, 2, 0, 2), BorderThickness = new Thickness(1.5),
            BorderBrush = Brushes.Transparent,
        };
        if (selected) UI.Glow(item);
        else
        {
            item.MouseEnter += (_, _) => item.Background = Theme.Ink(0.04);
            item.MouseLeave += (_, _) => item.Background = Brushes.Transparent;
        }
        item.MouseLeftButtonUp += (_, _) => Open(info);
        return item;
    }

    /// <summary>A line above the page: where to right-click for the setting the search found.</summary>
    UIElement WithHint(SettingInfo info, UIElement page)
    {
        var dock = new DockPanel { LastChildFill = true };
        var line = new DockPanel { LastChildFill = true };
        var close = UI.IconButton("\uE711", () => { hint = null; Redraw(); }, Loc.T("Schließen", "Close"));
        DockPanel.SetDock(close, Dock.Right);
        line.Children.Add(close);
        line.Children.Add(UI.Notice(info.Title, info.RightClickHint!, "\uE8B0"));
        var box = new Border { Child = line, Padding = new Thickness(18, 14, 10, 0) };
        DockPanel.SetDock(box, Dock.Top);
        dock.Children.Add(box);
        dock.Children.Add(page);
        return dock;
    }

    UIElement SidebarItem(SettingsPage page)
    {
        var selected = page == current;
        var icon = Look(page).Icon;
        var title = page.Title();
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        var tile = new Border
        {
            Width = 30, Height = 30, CornerRadius = new CornerRadius(Theme.Radius(7)), Background = selected ? UI.AccentTint(0.15) : Theme.Ink(0.06),
            Child = UI.Icon(icon, 14, selected ? Theme.Accent : Theme.TextSecondary),
        };
        ((TextBlock)tile.Child).HorizontalAlignment = HorizontalAlignment.Center;
        row.Children.Add(tile);
        var t = UI.Text(title, 16, weight: FontWeights.SemiBold);
        t.Margin = new Thickness(12, 0, 0, 0);
        row.Children.Add(t);
        if (page == SettingsPage.Connection && drawnNeedsYou)
        {
            var dot = UI.Dot(Color.FromRgb(0xF5, 0x9E, 0x3A), 8);
            dot.Margin = new Thickness(12, 2, 0, 0);
            dot.ToolTip = Loc.T("Hier fehlt noch etwas", "Something is missing here");
            row.Children.Add(dot);
        }
        var item = new Border
        {
            Child = row, Padding = new Thickness(6, 6, 8, 6), CornerRadius = new CornerRadius(Theme.Radius(9)), Cursor = Cursors.Hand,
            Background = selected ? UI.Raised : Brushes.Transparent, Margin = new Thickness(0, 2, 0, 2), BorderThickness = new Thickness(1.5),
            BorderBrush = Brushes.Transparent,
        };
        if (selected) UI.Glow(item);
        else
        {
            item.MouseEnter += (_, _) => item.Background = Theme.Ink(0.04);
            item.MouseLeave += (_, _) => item.Background = Brushes.Transparent;
        }
        item.MouseLeftButtonUp += (_, _) => Select(page);
        return item;
    }

    UIElement LanguagePicker()
    {
        var c = model.Config;
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        var globe = UI.Icon("", 14, Theme.TextSecondary);
        globe.Margin = new Thickness(2, 0, 10, 0);
        row.Children.Add(globe);
        var title = c.Language switch { HyneAsm.Core.Language.De => "Deutsch", HyneAsm.Core.Language.En => "English", _ => Loc.T("Automatisch", "Automatic") };
        var pill = new StackPanel { Orientation = Orientation.Horizontal };
        pill.Children.Add(UI.Text(title, 13.5, weight: FontWeights.Medium));
        var chev = UI.Icon("", 10, Theme.TextTertiary);
        chev.Margin = new Thickness(14, 0, 0, 0);
        pill.Children.Add(chev);
        var box = new Border { Child = pill, Padding = new Thickness(10, 4, 8, 4), CornerRadius = new CornerRadius(Theme.Radius(6)), Background = UI.Raised, Cursor = Cursors.Hand };
        box.MouseLeftButtonUp += (_, _) => UI.Menu(box, new (string, HyneAsm.Core.Language?)[] { (Loc.T("Automatisch", "Automatic"), null), ("Deutsch", HyneAsm.Core.Language.De), ("English", HyneAsm.Core.Language.En) }
            .Select(o => new UI.MenuItem(o.Item1, () => { c.Language = o.Item2; model.ConfigChanged(); }, Checked: c.Language == o.Item2)).ToList(), atMouse: false);
        row.Children.Add(box);
        return row;
    }
}
