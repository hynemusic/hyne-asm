using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>Names, icons and the mark for "Insert Folded" and "Keep Plugin Window Closed".</summary>
static class InsertStyleText
{
    public static string Fold => Loc.T("Eingeklappt einfügen", "Insert Folded");
    public static string Closed => Loc.T("Plugin-Fenster geschlossen halten", "Keep Plugin Window Closed");
    public const string FoldGlyph = "\uE73F", ClosedGlyph = "\uE8BB";

    /// <summary>One of the two ticks as an icon button, lit when it is set.</summary>
    public static Border Toggle(StyleTick tick, bool on, System.Action click, string tipSuffix = "")
    {
        var (title, glyph) = tick == StyleTick.Fold ? (Fold, FoldGlyph) : (Closed, ClosedGlyph);
        var button = UI.IconButton(glyph, click, title + tipSuffix, on ? Theme.Accent : Theme.TextTertiary);
        if (on) button.Background = UI.AccentTint(0.16);
        button.CornerRadius = new CornerRadius(Theme.Radius(6));
        return button;
    }

    /// <summary>Shows in the settings that something is inserted folded / with its window closed; null = neither.</summary>
    public static FrameworkElement? Mark(InsertStyle style, Brush brush)
    {
        if (style.IsEmpty) return null;
        var mark = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(4, 0, 4, 0) };
        void Add(string glyph, string tip) => mark.Children.Add(new TextBlock
        {
            Text = glyph, FontFamily = Theme.Icons, FontSize = 10, Foreground = brush, Margin = new Thickness(2, 0, 2, 0), ToolTip = tip,
            VerticalAlignment = VerticalAlignment.Center,
        });
        if (style.Fold) Add(FoldGlyph, Loc.T("Wird eingeklappt eingefügt", "Inserted folded"));
        if (style.KeepClosed) Add(ClosedGlyph, Loc.T("Plugin-Fenster bleibt geschlossen", "Plugin window stays closed"));
        return mark;
    }
}
