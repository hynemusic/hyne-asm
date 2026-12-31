using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>One page of the settings window. <see cref="Build"/> draws it from the current config.</summary>
abstract class Page
{
    protected readonly AppModel Model;
    protected readonly SettingsWindow Window;
    protected Page(AppModel model, SettingsWindow window) { Model = model; Window = window; }
    public abstract UIElement Build();
    /// <summary>The page was opened (not just redrawn).</summary>
    public virtual void Shown() { }
    /// <summary>The settings search jumps to <paramref name="setting"/>: unfold it if it is folded away.</summary>
    public virtual void Reveal(SettingID setting) { }
    /// <summary>Saves the config; the window redraws from the model's change event.</summary>
    protected void Changed() => Model.ConfigChanged();
    /// <summary>Keys pressed while the page is shown (Delete, Ctrl+G in the Library). True = handled.</summary>
    public virtual bool Key(KeyEventArgs e) => false;

    /// <summary>"Restore Defaults" of one card. It only touches what the card shows.</summary>
    protected UIElement RestoreLink(Action reset) =>
        UI.Link(Loc.T("Standard wiederherstellen", "Restore Defaults"), () => { reset(); Changed(); }, accent: false);

    /// <summary>A shortcut row: label (with ⚠ when Live or Windows uses a combo), key caps with ×, then +.</summary>
    protected FrameworkElement Line(string title, List<KeyCombo> combos, Action<List<KeyCombo>> save, int max = 8, string? detail = null, bool conflicts = true)
    {
        void Save(List<KeyCombo> list) { save(list); Changed(); }
        var caps = new StackPanel { Orientation = Orientation.Horizontal };
        if (combos.Count == 0) { var off = UI.Text(Loc.T("aus", "off"), 13, Theme.TextTertiary); off.Margin = new Thickness(0, 0, 10, 0); caps.Children.Add(off); }
        for (var i = 0; i < combos.Count; i++)
        {
            var index = i;
            caps.Children.Add(Keys.Cap(combos[i], v => { var l = combos.ToList(); l[index] = v; Save(l); }));
            var x = UI.IconButton("\uE711", () => { var l = combos.ToList(); l.RemoveAt(index); Save(l); }, Loc.T("Entfernen", "Remove"), Theme.TextTertiary);
            x.Padding = new Thickness(7, 4, 9, 4);
            caps.Children.Add(x);
        }
        if (combos.Count < max) caps.Children.Add(Keys.Cap(null, v => Save(max == 1 ? new List<KeyCombo> { v } : combos.Append(v).ToList())));
        var label = new StackPanel { Orientation = Orientation.Horizontal };
        label.Children.Add(UI.Text(title, 14.5, weight: FontWeights.Medium));
        var warnings = conflicts ? combos.Select(Keys.ConflictText).Where(t => t != null).ToList() : new();
        if (warnings.Count > 0)
        {
            var warn = UI.Icon("\uE7BA", 13, SettingMarks.Warning);
            warn.Margin = new Thickness(10, 0, 0, 0);
            warn.ToolTip = string.Join("\n", warnings);
            label.Children.Add(warn);
        }
        var grid = new Grid { MinHeight = 60 };
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var left = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 8, 16, 8) };
        left.Children.Add(label);
        if (detail != null) left.Children.Add(UI.Caption(detail));
        grid.Children.Add(left);
        Grid.SetColumn(caps, 1);
        caps.VerticalAlignment = VerticalAlignment.Center;
        grid.Children.Add(caps);
        return grid;
    }
}

/// <summary>Marks where a setting sits on its page, so the settings search can scroll to it and light it up.</summary>
static class SettingMarks
{
    const string Prefix = "setting.";
    public static Brush Warning => Theme.B(Color.FromRgb(0xF5, 0xC0, 0x4A));

    public static T Setting<T>(this T element, SettingID id) where T : UIElement { element.Uid = Prefix + id; return element; }

    /// <summary>Scrolls to the setting under <paramref name="root"/> and lights it up for a moment.</summary>
    public static void Show(DependencyObject root, SettingID id)
    {
        if (Find(root, Prefix + id) is not FrameworkElement element) return;
        if (ScrollerOf(element) is { Content: Visual content } scroller)
            scroller.ScrollToVerticalOffset(Math.Max(0, element.TransformToAncestor(content).Transform(new Point()).Y - 90));
        if (AdornerLayer.GetAdornerLayer(element) is not { } layer) return;
        var light = new Light(element);
        layer.Add(light);
        var fade = new DoubleAnimation(1, 0, TimeSpan.FromMilliseconds(600)) { BeginTime = TimeSpan.FromMilliseconds(1600) };
        fade.Completed += (_, _) => layer.Remove(light);
        light.BeginAnimation(UIElement.OpacityProperty, fade);
    }

    static UIElement? Find(DependencyObject e, string uid)
    {
        if (e is UIElement u && u.Uid == uid) return u;
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(e); i++)
            if (Find(VisualTreeHelper.GetChild(e, i), uid) is { } found) return found;
        return null;
    }

    static ScrollViewer? ScrollerOf(DependencyObject e)
    {
        for (var p = VisualTreeHelper.GetParent(e); p != null; p = VisualTreeHelper.GetParent(p))
            if (p is ScrollViewer s) return s;
        return null;
    }

    /// <summary>The accent frame around the setting; drawn on top, so nothing on the page moves.</summary>
    sealed class Light : Adorner
    {
        public Light(UIElement element) : base(element) => IsHitTestVisible = false;
        protected override void OnRender(DrawingContext dc) => dc.DrawRoundedRectangle(UI.AccentTint(0.12), new Pen(Theme.Accent, 1.5),
            new System.Windows.Rect(-8, -2, AdornedElement.RenderSize.Width + 16, AdornedElement.RenderSize.Height + 4), 8, 8);
    }
}
