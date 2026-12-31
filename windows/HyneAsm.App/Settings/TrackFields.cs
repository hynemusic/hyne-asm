using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>The part of the chain editor that makes the chain a track template: kind of track, colour, sends.</summary>
sealed class TrackFields : StackPanel
{
    sealed class Send { public string Name = ""; public double Level = 0.5; }

    TrackKind kind;
    int? color;
    List<Send> sends;

    public TrackFields(TrackTemplate track)
    {
        (kind, color, sends) = (track.Kind, track.Color, Editable(track));
        Fill();
    }

    static List<Send> Editable(TrackTemplate t) => t.Sends.Select(s => new Send { Name = s.Name, Level = s.Level }).ToList();

    /// <summary>Without sends that have no name.</summary>
    public TrackTemplate Track
    {
        get => new(kind, color, kind == TrackKind.Return ? null
            : sends.Where(s => s.Name.Trim().Length > 0).Select(s => new TrackSend(s.Name.Trim(), s.Level)).ToList());
        set { (kind, color, sends) = (value.Kind, value.Color, Editable(value)); Fill(); }
    }

    void Fill()
    {
        Children.Clear();
        Children.Add(UI.Segmented(Enum.GetValues<TrackKind>().Select(k => (k.Label(), k)), kind, k => { kind = k; Fill(); }));

        var colors = new StackPanel { Orientation = Orientation.Horizontal };
        // A colour read from Live that isn't in the row comes first.
        IEnumerable<int?> shown = TrackTemplate.Colors.Select(c => (int?)c);
        if (color is { } own && !TrackTemplate.Colors.Contains(own)) shown = shown.Prepend(own);
        foreach (var c in shown.Prepend(null)) colors.Children.Add(Swatch(c));
        Children.Add(Line(Loc.T("Spurfarbe", "Track color"), colors));

        if (kind == TrackKind.Return) return;
        Children.Add(Line("Sends", UI.SmallButton(Loc.T("Send hinzufügen", "Add Send"), () => { sends.Add(new Send()); Fill(); }, "\uE710")));
        foreach (var s in sends) Children.Add(SendRow(s));
        if (sends.Count > 0)
            Children.Add(UI.Caption(Loc.T("Gesucht wird die Return-Spur mit diesem Namen. Fehlt sie im Set, bleibt der Send zu.",
                "Looks for the return track with this name. If a set doesn't have it, the send stays closed.")));
    }

    static FrameworkElement Line(string label, UIElement trailing)
    {
        var line = new DockPanel { Margin = new Thickness(0, 12, 0, 4), LastChildFill = true };
        DockPanel.SetDock(trailing, Dock.Right);
        line.Children.Add(trailing);
        line.Children.Add(UI.Text(label, 14, Theme.TextSecondary));
        return line;
    }

    UIElement Swatch(int? value)
    {
        var dot = new Grid { Width = 16, Height = 16 };
        dot.Children.Add(value is { } c
            ? new Ellipse { Fill = Theme.B(Color.FromRgb((byte)(c >> 16), (byte)(c >> 8), (byte)c)) }
            : new Ellipse { Stroke = Theme.TextTertiary, StrokeThickness = 1, Fill = Brushes.Transparent });
        if (value == null) dot.Children.Add(new Line { X1 = 3, Y1 = 13, X2 = 13, Y2 = 3, Stroke = Theme.TextTertiary, StrokeThickness = 1 });
        var ring = new Border
        {
            Child = dot, Padding = new Thickness(2), BorderThickness = new Thickness(2), CornerRadius = new CornerRadius(12), Background = Brushes.Transparent,
            BorderBrush = value == color ? Theme.Accent : Brushes.Transparent, Cursor = Cursors.Hand,
            ToolTip = value == null ? Loc.T("Farbe, die Live wählt", "The color Live picks") : null,
        };
        AutomationProperties.SetName(ring, value is { } v ? $"#{v:X6}" : Loc.T("Farbe, die Live wählt", "The color Live picks"));
        ring.MouseLeftButtonUp += (_, e) => { e.Handled = true; color = value; Fill(); };
        return ring;
    }

    UIElement SendRow(Send send)
    {
        var line = new DockPanel { Margin = new Thickness(0, 3, 0, 3), LastChildFill = true };
        var remove = UI.IconButton("\uE711", () => { sends.Remove(send); Fill(); }, Loc.T("Entfernen", "Remove"));
        var percent = UI.Text("", 12.5, Theme.TextTertiary);
        percent.Width = 44;
        percent.TextAlignment = TextAlignment.Right;
        var level = new Slider { Minimum = 0, Maximum = 1, Value = send.Level, Width = 130, SmallChange = 0.01, LargeChange = 0.1, IsMoveToPointEnabled = true, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(10, 0, 0, 0) };
        void Show() => percent.Text = $"{Math.Round(send.Level * 100)} %";
        level.ValueChanged += (_, _) => { send.Level = level.Value; Show(); };
        Show();
        foreach (var part in new FrameworkElement[] { remove, percent, level }) { DockPanel.SetDock(part, Dock.Right); line.Children.Add(part); }
        var name = UI.TextBox(send.Name, Loc.T("Name der Return-Spur, z. B. Reverb", "Name of the return track, e.g. Reverb"));
        name.TextChanged += (_, _) => send.Name = name.Text;
        line.Children.Add(name);
        return line;
    }
}
