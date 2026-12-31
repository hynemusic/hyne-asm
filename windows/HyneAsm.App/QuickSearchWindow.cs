using System;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using HyneAsm.Core;

namespace HyneAsm.App;

/// <summary>The quick search: a field in the upper middle of the screen, results below (same look as the Mac's).
/// Like the panel it never takes focus from Live — keys arrive through the keyboard hook.</summary>
sealed class QuickSearchWindow : Overlay
{
    const double Width_ = 620, FieldHeight = 58, RowHeight = 42;
    const int Visible = 8;
    readonly AppModel model;
    QuickSearchState? state;

    /// <summary>No project folder yet: leads to the settings.</summary>
    public Action? OnChooseProjectFolder;

    public QuickSearchWindow(AppModel model)
    {
        this.model = model;
        model.Projects.Changed += () =>
        {
            if (!IsVisible || state == null) return;
            state.Update(model.Projects.Index);   // also before switching to the projects
            if (state.Mode != QuickSearchMode.Projects) return;
            Render();
            Reposition();
        };
    }

    /// <summary>Pressed again, a shortcut closes the window; the one for the other mode switches over.</summary>
    public void Toggle(QuickSearchMode mode = QuickSearchMode.Plugins)
    {
        if (IsVisible && (mode == QuickSearchMode.Plugins || state?.Mode == mode)) Hide(); else Open(mode);
    }

    public void Open(QuickSearchMode mode = QuickSearchMode.Plugins)
    {
        state = new QuickSearchState(new QuickSearch(model.Config, model.SearchIndex, model.Usage.Counts),
            model.Projects.Index, model.Config.ProjectSettings, mode);
        if (mode == QuickSearchMode.Projects) model.Projects.Refresh();
        Render();
        Native.GetCursorPos(out var p);
        ShowAt(p, centerOnScreen: true);
    }

    public void Warm()
    {
        state = new QuickSearchState(new QuickSearch(model.Config, model.SearchIndex, model.Usage.Counts));
        Render();
        Prewarm();
    }

    public void Handle(PanelKey key)
    {
        if (state == null || !IsVisible) return;
        var mode = state.Mode;
        var action = state.Handle(key);
        if (mode == QuickSearchMode.Plugins && state.Mode == QuickSearchMode.Projects) model.Projects.Refresh();
        switch (action.Kind)
        {
            case PanelActionKind.Close: Hide(); return;
            case PanelActionKind.Insert when action.Row != null: Insert(action.Row); return;
            case PanelActionKind.OpenSet when action.Set != null: OpenSet(action.Set); return;
            case PanelActionKind.ChooseProjectFolder: ChooseFolder(); return;
            default: Render(); Reposition(); return;
        }
    }

    void OpenSet(LiveSet set)
    {
        Hide();
        model.Open(set);
    }

    void ChooseFolder()
    {
        Hide();
        OnChooseProjectFolder?.Invoke();
    }

    void Insert(PanelRow row)
    {
        if (!row.IsAvailable) return;
        Hide();
        model.Insert(row);
    }

    void Render()
    {
        if (state == null) return;
        FontFamily = Theme.Display;
        var root = new StackPanel { Width = Width_ };
        root.Children.Add(Field());
        var results = state.Results;
        if (state.Mode == QuickSearchMode.Projects)
        {
            root.Children.Add(new Border { Height = 1, Background = Theme.Stroke });
            root.Children.Add(Sets());
        }
        else if (results.Count > 0)
        {
            root.Children.Add(new Border { Height = 1, Background = Theme.Stroke });
            var list = new StackPanel { Margin = new Thickness(8) };
            var start = Math.Max(0, Math.Min(state.Highlighted - Visible / 2, results.Count - Visible));
            for (var i = start; i < Math.Min(results.Count, start + Visible); i++) list.Children.Add(Row(results[i], i));
            root.Children.Add(list);
        }
        Content = Theme.Chrome(root, 16);
    }

    UIElement Sets()
    {
        var list = new StackPanel { Margin = new Thickness(8) };
        var sets = state!.SetResults;
        if (state.NeedsProjectFolder)
            list.Children.Add(Holder(Plate(Glyph("\uE8F4", true), Loc.T("Projektordner wählen …", "Choose a project folder …"),
                Loc.T("Einmal festlegen, dann findest du hier deine Sets.", "Set it once and your sets show up here."), true, null, false, true), 0, ChooseFolder));
        else if (sets.Count == 0)
            list.Children.Add(new TextBlock
            {
                Text = model.Projects.IsReading ? Loc.T("Ordner werden gelesen …", "Reading the folders …")
                    : state.Query.Length == 0 ? Loc.T("Keine Sets in deinen Projektordnern.", "No sets in your project folders.")
                    : Loc.T("Kein Set gefunden.", "No set found."),
                FontSize = 13, FontFamily = Theme.Font, Foreground = Theme.TextTertiary, TextAlignment = TextAlignment.Center, Margin = new Thickness(0, 12, 0, 13),
            });
        var start = Math.Max(0, Math.Min(state.Highlighted - Visible / 2, sets.Count - Visible));
        for (var i = start; i < Math.Min(sets.Count, start + Visible); i++)
        {
            var set = sets[i];
            var active = i == state.Highlighted;
            list.Children.Add(Holder(Plate(Glyph("\uE8D6", active), set.Name, Place(set), active, null, false, true), i, () => OpenSet(set)));
        }
        return list;
    }

    static FrameworkElement Glyph(string glyph, bool active)
    {
        var onLit = Theme.Current.OnLitPad;
        return new TextBlock { Text = glyph, FontFamily = Theme.Icons, FontSize = 15, VerticalAlignment = VerticalAlignment.Center,
            Foreground = active ? Theme.B(Color.FromArgb(190, onLit.R, onLit.G, onLit.B)) : Theme.TextTertiary };
    }

    /// <summary>"Yesterday · Summer Project"; sets with the same name show their folder instead.</summary>
    string Place(LiveSet set)
    {
        var changed = set.Changed.ToLocalTime();
        var days = (DateTime.Today - changed.Date).Days;
        var date = days == 0 ? Loc.T("Heute", "Today") : days == 1 ? Loc.T("Gestern", "Yesterday")
            : changed.ToString(Loc.T("d. MMM yyyy", "MMM d, yyyy"), CultureInfo.GetCultureInfo(Loc.T("de", "en")));
        return date + " · " + (state!.NeedsPath(set) ? ShortPath(System.IO.Path.GetDirectoryName(set.Path) ?? "") : set.Project);
    }

    /// <summary>Long paths lose their middle: the end tells the sets apart.</summary>
    static string ShortPath(string path) => path.Length <= 75 ? path : path[..20] + " … " + path[^52..];

    UIElement Field()
    {
        var typing = state!.Query.Length > 0;
        var line = new DockPanel { Height = FieldHeight, Margin = new Thickness(18, 0, 18, 0), LastChildFill = true };
        var hints = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        if (state.Hint is { } hint)
            hints.Children.Add(Hint(hint, Loc.T("Projekte", "Projects")));
        hints.Children.Add(Hint("↵", InProjects ? Loc.T("öffnen", "open") : Loc.T("einfügen", "insert")));
        hints.Children.Add(Hint("esc", Loc.T("schließen", "close")));
        DockPanel.SetDock(hints, Dock.Right);
        line.Children.Add(hints);
        var icon = new TextBlock { Text = "", FontFamily = Theme.Icons, FontSize = 18, Foreground = typing ? Theme.Accent : Theme.TextTertiary, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 12, 0) };
        DockPanel.SetDock(icon, Dock.Left);
        line.Children.Add(icon);
        if (InProjects)
        {
            var label = new Border
            {
                Background = new SolidColorBrush(Theme.Current.Accent) { Opacity = 0.16 }, CornerRadius = new CornerRadius(6), Height = 24,
                Padding = new Thickness(9, 0, 9, 0), Margin = new Thickness(0, 0, 12, 0), VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock { Text = Loc.T("Projekte", "Projects"), FontSize = 11, FontWeight = FontWeights.SemiBold, FontFamily = Theme.Font, Foreground = Theme.Accent, VerticalAlignment = VerticalAlignment.Center },
            };
            DockPanel.SetDock(label, Dock.Left);
            line.Children.Add(label);
        }
        line.Children.Add(QueryText());
        return line;
    }

    bool InProjects => state?.Mode == QuickSearchMode.Projects;

    const double QuerySize = 20;

    /// <summary>The query with the text cursor where it stands; a click puts it there. A text wider than the field slides
    /// so the cursor stays in view. Empty: the cursor before the placeholder, like a real field.</summary>
    UIElement QueryText()
    {
        var chars = Text.Characters(state!.Query).ToList();
        // Left edge of every character, and the end of the text.
        var edges = new double[chars.Count + 1];
        for (var i = 1; i <= chars.Count; i++) edges[i] = Measure(string.Concat(chars.Take(i)));
        var typing = chars.Count > 0;
        var text = new TextBlock
        {
            Text = typing ? state.Query : InProjects ? Loc.T("Live-Sets suchen …", "Search Live sets …") : Loc.T("Plugins & Presets suchen …", "Search plugins and presets …"), FontSize = QuerySize, FontFamily = FontFamily,
            Foreground = !typing ? Theme.TextTertiary : state.IsQuerySelected ? Theme.OnAccent : Theme.TextPrimary,
            Background = state.IsQuerySelected ? Theme.Accent : Brushes.Transparent,
        };
        var caret = new Border { Width = 2, Height = 24, CornerRadius = new CornerRadius(1), Background = Theme.Accent, Visibility = state.IsQuerySelected ? Visibility.Hidden : Visibility.Visible };
        var field = new Canvas { ClipToBounds = true, Background = Brushes.Transparent, Cursor = Cursors.IBeam };
        field.Children.Add(text);
        field.Children.Add(caret);
        var slide = 0.0;
        void Arrange()
        {
            var at = edges[Math.Min(state.Cursor, chars.Count)];
            slide = Math.Max(0, at + 3 - field.ActualWidth);
            text.Measure(new System.Windows.Size(double.PositiveInfinity, double.PositiveInfinity));
            Canvas.SetLeft(text, (typing ? 0 : 4) - slide);
            Canvas.SetTop(text, (field.ActualHeight - text.DesiredSize.Height) / 2);
            Canvas.SetLeft(caret, at - slide);
            Canvas.SetTop(caret, (field.ActualHeight - caret.Height) / 2);
        }
        field.SizeChanged += (_, _) => Arrange();
        field.MouseLeftButtonDown += (_, e) =>
        {
            e.Handled = true;
            var x = e.GetPosition(field).X + slide;
            state.PlaceCursor(Enumerable.Range(0, edges.Length).MinBy(i => Math.Abs(edges[i] - x)));
            Render();
        };
        return field;
    }

    double Measure(string s) => new FormattedText(s, CultureInfo.CurrentUICulture, FlowDirection.LeftToRight,
        new Typeface(FontFamily, FontStyles.Normal, FontWeights.Normal, FontStretches.Normal), QuerySize, Brushes.Black, null,
        TextOptions.GetTextFormattingMode(this), VisualTreeHelper.GetDpi(this).PixelsPerDip).WidthIncludingTrailingWhitespace;

    static UIElement Hint(string key, string text)
    {
        var hint = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(10, 0, 0, 0) };
        var cap = Theme.KeyCap(key, Theme.TextSecondary, Theme.Ink(0.07));
        cap.VerticalAlignment = VerticalAlignment.Center;
        hint.Children.Add(cap);
        hint.Children.Add(new TextBlock { Text = text, FontSize = 11, Foreground = Theme.TextTertiary, Margin = new Thickness(5, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center, FontFamily = Theme.Font });
        return hint;
    }

    /// <summary>Same rows as the panel's list: plate, icon in the label colour, short glowing stripe, lit when chosen.</summary>
    UIElement Row(QuickResult result, int index)
    {
        var r = result.Row;
        var active = index == state!.Highlighted;
        var color = Theme.LabelColor(r.ColorID);
        var onLit = Theme.Current.OnLitPad;
        var icon = Theme.Icon(r.IconID, 15, active ? Theme.B(Color.FromArgb(190, onLit.R, onLit.G, onLit.B)) : color is { } c ? Theme.B(c) : Theme.TextTertiary);
        var place = result.Place ?? PluginGrouping.PlaceLabel(new PluginItem(r.Uri, r.Name, r.Source, r.Path));
        var holder = Holder(Plate(icon, r.Title, place, active, color, r.IsNew, r.IsAvailable), index, () => Insert(r));
        holder.Opacity = r.IsAvailable ? 1 : 0.5;
        return holder;
    }

    Border Holder(Border plate, int index, Action onClick)
    {
        var holder = new Border { Height = RowHeight, Margin = new Thickness(0, 0, 0, 4), Cursor = Cursors.Hand, Background = Brushes.Transparent, Child = plate };
        holder.MouseEnter += (_, _) => { if (state!.Highlighted != index) { state.Highlight(index); Render(); } };
        holder.MouseLeftButtonUp += (_, _) => onClick();
        return holder;
    }

    static Border Plate(FrameworkElement icon, string title, string place, bool active, Color? color, bool isNew, bool isAvailable)
    {
        var onLit = Theme.Current.OnLitPad;
        var line = new DockPanel { LastChildFill = true, Margin = new Thickness(10, 0, 10, 2) };
        icon.Width = 20;
        icon.Margin = new Thickness(0, 0, 9, 0);
        DockPanel.SetDock(icon, Dock.Left);
        line.Children.Add(icon);
        var badges = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        if (isNew) badges.Children.Add(Theme.NewBadge());
        if (active)
        {
            var enter = Theme.KeyCap("↵", Theme.B(onLit), Theme.B(Color.FromArgb(38, onLit.R, onLit.G, onLit.B)));
            enter.Margin = new Thickness(4, 0, 0, 0);
            badges.Children.Add(enter);
        }
        DockPanel.SetDock(badges, Dock.Right);
        line.Children.Add(badges);
        var text = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        text.Children.Add(new TextBlock
        {
            Text = title, FontSize = 12, FontWeight = FontWeights.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis,
            Foreground = active ? Theme.B(onLit) : isAvailable ? Theme.TextPrimary : Theme.TextTertiary,
        });
        text.Children.Add(new TextBlock
        {
            Text = place, FontSize = 11, FontFamily = Theme.Font, TextTrimming = TextTrimming.CharacterEllipsis,
            Foreground = active ? Theme.B(Color.FromArgb(178, onLit.R, onLit.G, onLit.B)) : Theme.TextTertiary,
        });
        line.Children.Add(text);
        var grid = new Grid();
        grid.Children.Add(line);
        var stripe = (FrameworkElement)Theme.Stripe(active, color, 64, 3);
        stripe.VerticalAlignment = VerticalAlignment.Bottom;
        stripe.Margin = new Thickness(0, 0, 0, 4);
        grid.Children.Add(stripe);
        return Theme.Plate(grid, active, color ?? Theme.Current.Accent);
    }
}
