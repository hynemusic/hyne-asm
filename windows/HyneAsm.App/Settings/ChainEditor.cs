using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Effects;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>The chain creator (like the Mac's sheet): a name, the steps in order (reorder, remove), and
/// "Add Step …" with a search over Live's plugins, devices and presets. One key then inserts them all. With a track
/// template it also has the track's fields and creates a track for the plugins.</summary>
sealed class ChainEditor : Window
{
    readonly AppModel model;
    ChainDraft draft;
    /// <summary>Null: a plain chain.</summary>
    readonly TrackFields? track;
    readonly StackPanel missingNote = new();
    bool reading;
    IReadOnlyList<PluginItem> steps => draft.Steps;
    readonly TextBox name;
    readonly StackPanel stepList = new();
    readonly StackPanel picker = new() { Visibility = Visibility.Collapsed };
    readonly StackPanel results = new();
    readonly TextBox search;
    readonly Border save;
    bool saved;

    public static void Create(Window owner, AppModel model, Guid category, List<PluginItem> preset)
    {
        var editor = new ChainEditor(model, Loc.T("Neue Kette", "New Chain"), "", new ChainDraft(preset)) { Owner = owner };
        editor.ShowDialog();
        if (!editor.saved) return;
        model.Config.AddChain(editor.name.Text.Trim(), editor.steps, category, styles: editor.draft.Styles);
        model.ConfigChanged();
    }

    /// <summary>A new track template, filled from <paramref name="reading"/> when a track was read in Live.</summary>
    public static void CreateTrack(Window owner, AppModel model, Guid category, TrackReading? reading = null)
    {
        var editor = new ChainEditor(model, Loc.T("Neue Spur-Vorlage", "New Track Template"), "", new ChainDraft(), new TrackTemplate(TrackKind.Midi)) { Owner = owner };
        if (reading != null) editor.Take(reading);
        editor.ShowDialog();
        if (!editor.saved) return;
        model.Config.AddChain(editor.name.Text.Trim(), editor.steps, category, styles: editor.draft.Styles, track: editor.track!.Track);
        model.ConfigChanged();
    }

    public static void Edit(Window owner, AppModel model, Guid category, Entry chain)
    {
        var editor = new ChainEditor(model, chain.Track != null ? Loc.T("Spur-Vorlage bearbeiten", "Edit Track Template") : Loc.T("Kette bearbeiten", "Edit Chain"),
            chain.Title, new ChainDraft(chain.Chain, chain.ChainStyles), chain.Track) { Owner = owner };
        editor.ShowDialog();
        if (!editor.saved) return;
        model.Config.UpdateChain(chain.Id, category, editor.name.Text.Trim(), editor.steps, editor.draft.Styles, editor.track?.Track);
        model.ConfigChanged();
    }

    ChainEditor(AppModel model, string title, string initialName, ChainDraft draft, TrackTemplate? template = null)
    {
        this.model = model;
        this.draft = draft;
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        ResizeMode = ResizeMode.NoResize;
        SizeToContent = SizeToContent.WidthAndHeight;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        ShowInTaskbar = false;
        FontFamily = Theme.Font;

        var root = new StackPanel { Width = 520 };
        root.Children.Add(UI.Text(title, 22, weight: FontWeights.Bold));
        var sub = UI.Text(template == null ? Loc.T("Eine Taste fügt diese Einträge der Reihe nach ein.", "One key inserts these items in order.")
            : Loc.T("Ein Klick legt eine Spur mit diesem Namen, dieser Farbe und diesen Plugins an.", "One click creates a track with this name, color and these plugins."), 14, Theme.TextSecondary, wrap: true);
        sub.Margin = new Thickness(0, 4, 0, 16);
        root.Children.Add(sub);
        name = UI.TextBox(initialName, template == null ? Loc.T("Name, z. B. „Vocal Basic“", "Name, e.g. “Vocal Basic”") : Loc.T("Name der Spur, z. B. „Vocal“", "Name of the track, e.g. “Vocal”"));
        name.TextChanged += (_, _) => UpdateSave();
        if (template == null) root.Children.Add(name);
        else
        {
            var line = new DockPanel { LastChildFill = true, Margin = new Thickness(0, 0, 0, 14) };
            var read = UI.SmallButton(Loc.T("Ausgewählte Spur lesen", "Read Selected Track"), ReadTrack);
            read.ToolTip = Loc.T("Übernimmt Name, Farbe, Sends und Plugins der Spur, die in Live ausgewählt ist.", "Takes name, color, sends and plugins of the track selected in Live.");
            read.VerticalAlignment = VerticalAlignment.Center;
            DockPanel.SetDock(read, Dock.Right);
            line.Children.Add(read);
            line.Children.Add(name);
            root.Children.Add(line);
            track = new TrackFields(template);
            root.Children.Add(track);
            root.Children.Add(missingNote);
        }
        var list = new Border
        {
            Margin = new Thickness(0, 16, 0, 14), MinHeight = template == null ? 160 : 70, CornerRadius = new CornerRadius(Theme.Radius(12)), Background = UI.Raised,
            BorderBrush = Theme.Stroke, BorderThickness = new Thickness(1), Padding = new Thickness(10),
            Child = new ScrollViewer { Content = stepList, MaxHeight = template == null ? 300 : 200, VerticalScrollBarVisibility = ScrollBarVisibility.Auto },
        };
        root.Children.Add(list);

        var add = UI.SmallButton(template == null ? Loc.T("Schritt hinzufügen …", "Add Step …") : Loc.T("Plugin hinzufügen …", "Add Plugin …"), TogglePicker, "");
        add.Margin = new Thickness(0);
        add.HorizontalAlignment = HorizontalAlignment.Left;
        root.Children.Add(add);
        (var field, search) = UI.SearchField("", Loc.T("Plugins, Geräte, Presets suchen", "Search plugins, devices, presets"));
        field.Margin = new Thickness(0, 10, 0, 6);
        search.TextChanged += (_, _) => FillResults();
        search.KeyDown += (_, e) => { if (e.Key == Key.Enter && results.Children.Count > 0 && results.Children[0] is FrameworkElement first && first.Tag is PluginItem item) Add(item); };
        picker.Children.Add(field);
        picker.Children.Add(new ScrollViewer { Content = results, MaxHeight = 240, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
        root.Children.Add(picker);
        if (template != null)
        {
            var note = UI.Caption(Loc.T("Live verrät nur die Namen der Geräte, nicht ihre Einstellungen. Für einen fertigen Sound sicher das Rack in Live und nimm es hier als Plugin.",
                "Live only tells the names of the devices, not their settings. For a finished sound, save the rack in Live and add it here as a plugin."));
            note.Margin = new Thickness(0, 12, 0, 0);
            root.Children.Add(note);
        }

        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 18, 0, 0) };
        buttons.Children.Add(UI.Button(Loc.T("Abbrechen", "Cancel"), Close));
        save = UI.Primary(Loc.T("Sichern", "Save"), () => { if (CanSave) { saved = true; Close(); } });
        buttons.Children.Add(save);
        root.Children.Add(buttons);

        Content = new Border
        {
            Background = UI.Canvas, BorderBrush = Theme.Stroke, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(Theme.Radius(16)),
            Padding = new Thickness(30, 26, 30, 26), Child = root, Margin = new Thickness(16),
            Effect = new DropShadowEffect { BlurRadius = 26, ShadowDepth = 6, Opacity = 0.5, Color = Colors.Black },
        };
        KeyDown += (_, e) => { if (e.Key == Key.Escape) Close(); };
        Loaded += (_, _) => { name.Focus(); if (track == null && steps.Count == 0) TogglePicker(); };
        FillSteps();
    }

    bool CanSave => name.Text.Trim().Length > 0 && (track != null || steps.Count > 0);

    async void ReadTrack()
    {
        if (reading) return;
        reading = true;
        if (await model.ReadSelectedTrack() is { } r) Take(r);
        reading = false;
    }

    void Take(TrackReading r)
    {
        var (found, missing) = r.StepsIn(model.Catalog.Items);
        name.Text = r.Name;
        track!.Track = r.Template;
        draft = new ChainDraft(found);
        missingNote.Children.Clear();
        if (missing.Count > 0)
            missingNote.Children.Add(UI.Text(Loc.T("Nicht in deiner Plugin-Liste gefunden: ", "Not found in your plugin list: ") + string.Join(", ", missing), 12.5, SettingMarks.Warning, wrap: true));
        FillSteps();
    }

    void UpdateSave() => save.Opacity = CanSave ? 1 : 0.45;

    void TogglePicker()
    {
        picker.Visibility = picker.Visibility == Visibility.Visible ? Visibility.Collapsed : Visibility.Visible;
        if (picker.Visibility == Visibility.Visible) { search.Focus(); FillResults(); }
    }

    void FillSteps()
    {
        stepList.Children.Clear();
        if (steps.Count == 0)
        {
            var empty = UI.Text(track == null ? Loc.T("Noch keine Schritte", "No steps yet") : Loc.T("Keine Plugins: nur eine leere Spur", "No plugins: just an empty track"), 15, Theme.TextTertiary);
            empty.HorizontalAlignment = HorizontalAlignment.Center;
            empty.Margin = track == null ? new Thickness(0, 50, 0, 50) : new Thickness(0, 14, 0, 14);
            stepList.Children.Add(empty);
        }
        for (var i = 0; i < steps.Count; i++)
        {
            var index = i;
            var item = steps[i];
            var buttons = new StackPanel { Orientation = Orientation.Horizontal };
            buttons.Children.Add(Tick(index, StyleTick.Fold));
            buttons.Children.Add(Tick(index, StyleTick.KeepClosed));
            var up = UI.IconButton("", () => { draft.Move(index, -1); FillSteps(); }, Loc.T("Früher", "Earlier"));
            up.Opacity = index > 0 ? 1 : 0.3;
            buttons.Children.Add(up);
            var down = UI.IconButton("", () => { draft.Move(index, 1); FillSteps(); }, Loc.T("Später", "Later"));
            down.Opacity = index < steps.Count - 1 ? 1 : 0.3;
            buttons.Children.Add(down);
            buttons.Children.Add(UI.IconButton("", () => { draft.Remove(index); FillSteps(); }, Loc.T("Entfernen", "Remove")));
            var lead = new StackPanel { Orientation = Orientation.Horizontal };
            var n = UI.Text((i + 1).ToString(), 12.5, Theme.Accent, FontWeights.Bold);
            n.Width = 20;
            lead.Children.Add(n);
            lead.Children.Add(Theme.Icon(IconGuesser.Guess(item), 15, Theme.TextSecondary));
            stepList.Children.Add(UI.Row(item.Name, PluginGrouping.FormatLabel(item), buttons, lead, 46));
        }
        UpdateSave();
    }

    /// <summary>One of a step's two ticks; locked where the plugin itself already has it.</summary>
    Border Tick(int index, StyleTick tick)
    {
        bool Has(InsertStyle s) => tick == StyleTick.Fold ? s.Fold : s.KeepClosed;
        var style = draft.Styles[index];
        var locked = Has(model.Config.InsertStyleOf(steps[index].Uri, model.SearchIndex));
        var button = InsertStyleText.Toggle(tick, locked || Has(style), () =>
        {
            if (locked) return;
            draft.SetStyle(index, tick == StyleTick.Fold ? style with { Fold = !style.Fold } : style with { KeepClosed = !style.KeepClosed });
            FillSteps();
        }, locked ? Loc.T(" (schon beim Plugin gesetzt)", " (already set for the plugin)") : "");
        if (locked) button.Opacity = 0.55;
        // Live's own devices have no window; the button keeps its place, so the steps line up.
        if (tick == StyleTick.KeepClosed && steps[index].Source != ItemSource.Plugins) button.Visibility = Visibility.Hidden;
        return button;
    }

    void FillResults()
    {
        results.Children.Clear();
        var q = search.Text.Trim();
        var items = model.Catalog.Items;
        IEnumerable<PluginItem> hits = q.Length == 0
            ? model.Usage.Counts.OrderByDescending(p => p.Value).Select(p => items.FirstOrDefault(i => model.SearchIndex.UsageKey.TryGetValue(i.Uri, out var k) && k == p.Key)).OfType<PluginItem>()
            : items.Select(i => (Item: i, Score: SearchMatcher.Score(i.Name, q))).Where(x => x.Score != null)
                .OrderBy(x => x.Item.Source == ItemSource.LivePresets).ThenByDescending(x => x.Score).Select(x => x.Item);
        foreach (var item in hits.Take(12))
        {
            var row = UI.Row(item.Name, item.Source == ItemSource.LivePresets ? PluginGrouping.PlaceLabel(item) : PluginGrouping.FormatLabel(item), null, Theme.Icon(IconGuesser.Guess(item), 15, Theme.TextTertiary), 40);
            var b = new Border { Child = row, Padding = new Thickness(10, 0, 10, 0), CornerRadius = new CornerRadius(Theme.Radius(7)), Background = Brushes.Transparent, Cursor = Cursors.Hand, Tag = item };
            b.MouseEnter += (_, _) => b.Background = UI.Hover;
            b.MouseLeave += (_, _) => b.Background = Brushes.Transparent;
            b.MouseLeftButtonUp += (_, _) => Add(item);
            results.Children.Add(b);
        }
        if (items.Count == 0) results.Children.Add(UI.Caption(Loc.T("Keine Plugin-Liste – ist Live mit ASMbridge verbunden?", "No plugin list – is Live connected with ASMbridge?")));
    }

    void Add(PluginItem item)
    {
        draft.Append(item);
        if (name.Text.Trim().Length == 0 && steps.Count == 1) name.Text = item.Name;
        FillSteps();
        search.SelectAll();
        search.Focus();
    }
}
