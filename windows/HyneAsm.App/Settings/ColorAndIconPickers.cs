using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>Easy colour picking (like the Mac's SimpleColorPicker): a saturation/brightness field, a hue bar, the eyedropper
/// (click it, then click anywhere on the screen), a HEX field and the recent colours. Every change is reported to
/// <c>onChange</c> right away (live preview); Cancel / Esc reports the start colour again. Returns the colour on Done.</summary>
static class ColorWheel
{
    const double FieldW = 248, FieldH = 200;

    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr hwnd);
    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern int ReleaseDC(IntPtr hwnd, IntPtr dc);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")] static extern uint GetPixel(IntPtr dc, int x, int y);

    static Color ScreenPixel()
    {
        Native.GetCursorPos(out var p);
        var dc = GetDC(IntPtr.Zero);
        try { var v = GetPixel(dc, p.X, p.Y); return Color.FromRgb((byte)(v & 0xFF), (byte)((v >> 8) & 0xFF), (byte)((v >> 16) & 0xFF)); }
        finally { ReleaseDC(IntPtr.Zero, dc); }
    }

    public static string? Pick(Window owner, string title, string? initial, Action<string>? onChange = null, IReadOnlyList<string>? recent = null)
    {
        var start = Theme.Hex(initial) ?? Color.FromRgb(0xFF, 0x8C, 0x1A);
        var (h, s, v) = ToHsv(start);
        string? result = null;
        var updating = false;

        // Saturation/brightness field: the hue, white from the left, black from the bottom.
        var hueFill = new Border { Width = FieldW, Height = FieldH };
        var field = new Grid { Width = FieldW, Height = FieldH, Cursor = Cursors.Cross, ClipToBounds = true };
        field.Children.Add(hueFill);
        field.Children.Add(new Border { Background = new LinearGradientBrush(Colors.White, Color.FromArgb(0, 255, 255, 255), 0) });
        field.Children.Add(new Border { Background = new LinearGradientBrush(Color.FromArgb(0, 0, 0, 0), Colors.Black, 90) });
        var fieldKnob = new Ellipse { Width = 16, Height = 16, Stroke = Brushes.White, StrokeThickness = 2, IsHitTestVisible = false,
            HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top,
            Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 4, ShadowDepth = 0, Opacity = 0.7 } };
        field.Children.Add(fieldKnob);
        var fieldFrame = new Border { CornerRadius = new CornerRadius(8), Child = field, ClipToBounds = true, Margin = new Thickness(0, 14, 0, 0) };
        fieldFrame.Clip = new RectangleGeometry(new System.Windows.Rect(0, 0, FieldW, FieldH), 8, 8);

        // Hue bar.
        var stops = new GradientStopCollection();
        for (var i = 0; i <= 6; i++) stops.Add(new GradientStop(FromHsv(i == 6 ? 359.9 : i * 60, 1, 1), i / 6.0));
        const double barW = FieldW - 42;
        var bar = new Grid { Width = barW, Height = 16, Cursor = Cursors.Hand, Background = Brushes.Transparent };
        bar.Children.Add(new Border { CornerRadius = new CornerRadius(8), Background = new LinearGradientBrush(stops, 0) });
        var hueKnob = new Ellipse { Width = 16, Height = 16, Stroke = Brushes.White, StrokeThickness = 2.5, IsHitTestVisible = false,
            HorizontalAlignment = HorizontalAlignment.Left,
            Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 3, ShadowDepth = 0, Opacity = 0.6 } };
        bar.Children.Add(hueKnob);

        var dropper = new Border
        {
            Width = 30, Height = 30, CornerRadius = new CornerRadius(15), BorderBrush = Theme.Stroke, BorderThickness = new Thickness(1), Cursor = Cursors.Hand,
            Background = Brushes.Transparent, Margin = new Thickness(0, 0, 12, 0), ToolTip = Loc.T("Farbe vom Bildschirm nehmen", "Pick a colour from the screen"),
            Child = new TextBlock { Text = "\uEF3C", FontFamily = Theme.Icons, FontSize = 13, Foreground = Theme.TextPrimary, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center },
        };

        var swatch = new Border { Width = 28, Height = 22, CornerRadius = new CornerRadius(5), BorderBrush = Theme.Stroke, BorderThickness = new Thickness(1) };
        var hex = UI.TextBox(Theme.ToHex(start));
        hex.Width = 170;
        hex.FontFamily = new FontFamily("Consolas");
        var recentPanel = new WrapPanel { Margin = new Thickness(0, 6, 0, 0), MaxWidth = FieldW };

        Color Current() => FromHsv(h, s, v);

        void Draw(bool updateHex = true)
        {
            hueFill.Background = Theme.B(FromHsv(h, 1, 1));
            fieldKnob.Fill = Theme.B(Current());
            fieldKnob.Margin = new Thickness(s * FieldW - 8, (1 - v) * FieldH - 8, 0, 0);
            hueKnob.Fill = Theme.B(FromHsv(h, 1, 1));
            hueKnob.Margin = new Thickness(h / 360 * (barW - 16), 0, 0, 0);
            swatch.Background = Theme.B(Current());
            if (updateHex) { updating = true; hex.Text = Theme.ToHex(Current()); updating = false; }
            var currentHex = Theme.ToHex(Current());
            foreach (var child in recentPanel.Children.OfType<Border>())
            {
                var mine = string.Equals(child.Tag as string, currentHex, StringComparison.OrdinalIgnoreCase);
                child.BorderBrush = mine ? Theme.Accent : Theme.Stroke;
                child.BorderThickness = new Thickness(mine ? 2 : 1);
            }
        }

        void Changed(bool updateHex = true) { Draw(updateHex); onChange?.Invoke(Theme.ToHex(Current())); }

        void SetColor(Color c, bool updateHex = true)
        {
            var (nh, ns, nv) = ToHsv(c);
            if (ns > 0.001) h = nh;   // greys have no hue: keep the bar where it is
            (s, v) = (ns, nv);
            Changed(updateHex);
        }

        void FieldAt(Point p)
        {
            s = Math.Clamp(p.X / FieldW, 0, 1);
            v = 1 - Math.Clamp(p.Y / FieldH, 0, 1);
            Changed();
        }
        field.MouseLeftButtonDown += (_, e) => { field.CaptureMouse(); FieldAt(e.GetPosition(field)); };
        field.MouseMove += (_, e) => { if (field.IsMouseCaptured) FieldAt(e.GetPosition(field)); };
        field.MouseLeftButtonUp += (_, _) => field.ReleaseMouseCapture();

        void BarAt(Point p) { h = Math.Clamp((p.X - 8) / (barW - 16), 0, 0.9999) * 360; Changed(); }
        bar.MouseLeftButtonDown += (_, e) => { bar.CaptureMouse(); BarAt(e.GetPosition(bar)); };
        bar.MouseMove += (_, e) => { if (bar.IsMouseCaptured) BarAt(e.GetPosition(bar)); };
        bar.MouseLeftButtonUp += (_, _) => bar.ReleaseMouseCapture();

        hex.TextChanged += (_, _) =>
        {
            if (updating) return;
            var t = hex.Text.Trim();
            if (Theme.Hex(t.StartsWith('#') ? t : "#" + t) is { } c) SetColor(c, updateHex: false);
        };

        // Eyedropper: the mouse stays captured by the dialog, so moving and clicking anywhere on the screen reads that pixel.
        var sampling = false;
        dropper.MouseLeftButtonUp += (_, e) =>
        {
            e.Handled = true;
            sampling = true;
            dropper.Background = UI.AccentTint(0.3);
            Mouse.Capture(dropper, CaptureMode.Element);
        };
        dropper.MouseMove += (_, _) => { if (sampling) swatch.Background = Theme.B(ScreenPixel()); };
        dropper.PreviewMouseLeftButtonDown += (_, e) =>
        {
            if (!sampling) return;
            e.Handled = true;
            sampling = false;
            dropper.Background = Brushes.Transparent;
            Mouse.Capture(null);
            SetColor(ScreenPixel());
        };
        dropper.LostMouseCapture += (_, _) => { if (sampling) { sampling = false; dropper.Background = Brushes.Transparent; Draw(false); } };

        var panel = new StackPanel { Width = FieldW };
        panel.Children.Add(UI.Text(title, 16, weight: FontWeights.Bold));
        panel.Children.Add(fieldFrame);
        var barLine = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 12, 0, 0) };
        barLine.Children.Add(dropper);
        bar.VerticalAlignment = VerticalAlignment.Center;
        barLine.Children.Add(bar);
        panel.Children.Add(barLine);
        var hexLine = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 12, 0, 0) };
        hexLine.Children.Add(swatch);
        var hexLabel = UI.Text("HEX", 12, Theme.TextTertiary);
        hexLabel.Margin = new Thickness(10, 0, 8, 0);
        hexLabel.VerticalAlignment = VerticalAlignment.Center;
        hexLine.Children.Add(hexLabel);
        hexLine.Children.Add(hex);
        panel.Children.Add(hexLine);
        if (recent is { Count: > 0 })
        {
            var label = UI.Text(Loc.T("Zuletzt", "Recent"), 12, Theme.TextTertiary);
            label.Margin = new Thickness(0, 14, 0, 0);
            panel.Children.Add(label);
            foreach (var r in recent)
            {
                if (Theme.Hex(r) is not { } rc) continue;
                var dot = new Border
                {
                    Width = 22, Height = 22, CornerRadius = new CornerRadius(11), Margin = new Thickness(0, 0, 7, 7), Background = Theme.B(rc),
                    BorderBrush = Theme.Stroke, BorderThickness = new Thickness(1), Cursor = Cursors.Hand, ToolTip = r, Tag = r,
                };
                dot.MouseLeftButtonUp += (_, _) => SetColor(rc);
                recentPanel.Children.Add(dot);
            }
            panel.Children.Add(recentPanel);
        }
        Window? w = null;
        panel.Children.Add(UI.Buttons(
            UI.Button(Loc.T("Abbrechen", "Cancel"), () => { onChange?.Invoke(Theme.ToHex(start)); w!.Close(); }),
            UI.Primary(Loc.T("Fertig", "Done"), () => { result = Theme.ToHex(Current()); w!.Close(); })));
        w = UI.Dialog(owner, panel);
        w.KeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape) { onChange?.Invoke(Theme.ToHex(start)); w.Close(); }
            if (e.Key == Key.Enter) { result = Theme.ToHex(Current()); w.Close(); }
        };
        Draw();
        w.ShowDialog();
        return result;
    }

    static Color FromHsv(double h, double s, double v)
    {
        h = (h % 360 + 360) % 360;
        var c = v * s;
        var x = c * (1 - Math.Abs(h / 60 % 2 - 1));
        var m = v - c;
        var (r, g, b) = h switch
        {
            < 60 => (c, x, 0.0), < 120 => (x, c, 0.0), < 180 => (0.0, c, x),
            < 240 => (0.0, x, c), < 300 => (x, 0.0, c), _ => (c, 0.0, x),
        };
        return Color.FromRgb((byte)Math.Round((r + m) * 255), (byte)Math.Round((g + m) * 255), (byte)Math.Round((b + m) * 255));
    }

    static (double H, double S, double V) ToHsv(Color c)
    {
        double r = c.R / 255.0, g = c.G / 255.0, b = c.B / 255.0;
        double max = Math.Max(r, Math.Max(g, b)), min = Math.Min(r, Math.Min(g, b)), d = max - min;
        var h = d == 0 ? 0 : max == r ? 60 * (((g - b) / d) % 6) : max == g ? 60 * ((b - r) / d + 2) : 60 * ((r - g) / d + 4);
        return ((h + 360) % 360, max == 0 ? 0 : d / max, max);
    }
}

/// <summary>The colour submenu of entries, folders and categories: the ready-made labels, the user's own colours and
/// "Custom colour …" (colour wheel; the colour is then kept under the user's colours).</summary>
static class ColorChoices
{
    public static List<UI.MenuItem> Items(AppModel model, Window owner, string? current, Action<string?> pick, string noneTitle)
    {
        var items = new List<UI.MenuItem> { new(noneTitle, () => pick(null), Checked: current == null) };
        items.AddRange(ColorPalette.All.Select(c => new UI.MenuItem(c.Label, () => pick(c.Id), Checked: current == c.Id, Swatch: Theme.LabelColor(c.Id))));
        if (model.Config.CustomColors.Count > 0)
        {
            items.Add(UI.Separator);
            items.AddRange(model.Config.CustomColors.Select(hex => new UI.MenuItem(hex, () => pick(hex),
                Checked: string.Equals(current, hex, StringComparison.OrdinalIgnoreCase), Swatch: Theme.Hex(hex))));
        }
        items.Add(UI.Separator);
        items.Add(new(Loc.T("Eigene Farbe …", "Custom colour …"), () =>
        {
            var start = ColorPalette.Color(current) is { } d ? ColorHex.Format((d.Red, d.Green, d.Blue)) : null;
            if (ColorWheel.Pick(owner, Loc.T("Eigene Farbe", "Custom colour"), start, recent: model.Config.CustomColors) is { } hex)
            {
                model.Config.AddCustomColor(hex);
                pick(hex);
            }
        }, Glyph: ""));
        return items;
    }
}

/// <summary>The icon grid (like the Mac's): search, the user's own icons on top, the built-in ones below. "Add icons …"
/// imports image files, a folder or a .zip icon pack; files can also be dropped onto the grid. Right-click removes an own icon.</summary>
static class IconPickerPopup
{
    public static void Show(FrameworkElement at, string current, Action<string> onPick)
    {
        var popup = new Popup { PlacementTarget = at, Placement = PlacementMode.MousePoint, StaysOpen = false, AllowsTransparency = true };
        var (searchView, searchBox) = UI.SearchField("", Loc.T("Icon suchen", "Search icons"));
        searchView.Width = 330;
        var body = new StackPanel();
        void Pick(string id) { popup.IsOpen = false; onPick(id); }

        void Fill()
        {
            body.Children.Clear();
            var q = searchBox.Text.Trim();
            bool Match(string label, string id) => q.Length == 0 || label.Contains(q, StringComparison.CurrentCultureIgnoreCase) || id.Contains(q, StringComparison.OrdinalIgnoreCase);
            var own = UserIcons.IDs.Where(id => Match(UserIcons.Label(id), id)).ToList();
            var builtIn = IconCatalog.AllIDs.Where(id => Match(IconGlyphs.Label(id), id)).ToList();
            if (own.Count > 0)
            {
                body.Children.Add(Section(Loc.T("Eigene Icons", "Your icons")));
                body.Children.Add(Grid(own, UserIcons.Label, removable: true));
            }
            if (UserIcons.IDs.Count > 0 || q.Length > 0) body.Children.Add(Section(Loc.T("Mitgeliefert", "Built in")));
            body.Children.Add(Grid(builtIn, IconGlyphs.Label, removable: false));
            if (own.Count == 0 && builtIn.Count == 0) body.Children.Add(UI.Caption(Loc.T("Kein Icon gefunden", "No icon found")));
        }

        FrameworkElement Section(string title)
        {
            var t = UI.Text(title.ToUpperInvariant(), 11, Theme.TextTertiary, FontWeights.SemiBold);
            t.Margin = new Thickness(8, 10, 0, 4);
            return t;
        }

        FrameworkElement Grid(IReadOnlyList<string> ids, Func<string, string> label, bool removable)
        {
            var grid = new UniformGrid { Columns = 6 };
            foreach (var id in ids)
            {
                var selected = id == current;
                var stack = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
                var glyph = Theme.Icon(id, 22, Theme.TextPrimary);
                glyph.Height = 28;
                stack.Children.Add(glyph);
                var name = UI.Text(label(id), 12, Theme.TextPrimary, FontWeights.Medium);
                name.HorizontalAlignment = HorizontalAlignment.Center;
                name.TextTrimming = TextTrimming.CharacterEllipsis;
                name.Margin = new Thickness(4, 5, 4, 0);
                stack.Children.Add(name);
                var inner = new System.Windows.Controls.Grid();
                inner.Children.Add(stack);
                if (selected) inner.Children.Add(new Border { Height = 3, VerticalAlignment = VerticalAlignment.Bottom, Background = Theme.Accent });
                var tile = new Border
                {
                    Width = 104, Height = 78, Margin = new Thickness(4), CornerRadius = new CornerRadius(Theme.Radius(8)), Cursor = Cursors.Hand, Child = inner,
                    Background = selected ? UI.AccentTint(0.38) : UI.Raised, ClipToBounds = true, ToolTip = label(id),
                };
                if (!selected)
                {
                    tile.MouseEnter += (_, _) => tile.Background = UI.Hover;
                    tile.MouseLeave += (_, _) => tile.Background = UI.Raised;
                }
                var icon = id;
                tile.MouseLeftButtonUp += (_, _) => Pick(icon);
                if (removable)
                    tile.MouseRightButtonUp += (_, e) =>
                    {
                        e.Handled = true;
                        UI.Menu(tile, new[] { new UI.MenuItem(Loc.T("Icon entfernen", "Remove icon"), () => { UserIcons.Remove(icon); Fill(); }, Glyph: "") });
                    };
                grid.Children.Add(tile);
            }
            return grid;
        }

        void Import(IEnumerable<string> paths)
        {
            var added = UserIcons.Import(paths);
            if (added.Count == 1) { Pick(added[0]); return; }
            Fill();
        }

        var add = UI.SmallButton(Loc.T("Icons hinzufügen …", "Add icons …"), () =>
        {
            var dialog = new Microsoft.Win32.OpenFileDialog
            {
                Multiselect = true, Title = Loc.T("Icons oder Icon-Pack (.zip) wählen", "Choose icons or an icon pack (.zip)"),
                Filter = Loc.T("Icons und Icon-Packs", "Icons and icon packs") + "|" + string.Join(";", UserIcons.FileTypes.Append("zip").Select(e => "*." + e)),
            };
            if (dialog.ShowDialog() == true) Import(dialog.FileNames);
        }, "");
        add.ToolTip = Loc.T("PNG-Icons oder ein Icon-Pack (.zip) importieren. Ganze Ordner kannst du hierher ziehen.",
                            "Import PNG icons or an icon pack (.zip). Drop whole folders here.");
        var openFolder = UI.IconButton("", () =>
        {
            System.IO.Directory.CreateDirectory(UserIcons.Folder);
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo { FileName = UserIcons.Folder, UseShellExecute = true });
        }, Loc.T("Ordner mit deinen Icons öffnen", "Open the folder with your icons"));
        var top = new DockPanel { Margin = new Thickness(4, 2, 4, 6), LastChildFill = false };
        top.Children.Add(searchView);
        DockPanel.SetDock(openFolder, Dock.Right);
        DockPanel.SetDock(add, Dock.Right);
        openFolder.Margin = new Thickness(6, 0, 0, 0);
        top.Children.Add(openFolder);
        top.Children.Add(add);
        searchBox.TextChanged += (_, _) => Fill();
        Fill();

        var content = new DockPanel { Width = 680 };
        DockPanel.SetDock(top, Dock.Top);
        content.Children.Add(top);
        content.Children.Add(new ScrollViewer { Content = body, MaxHeight = 560, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
        var frame = new Border
        {
            Background = UI.Surface, BorderBrush = Theme.Stroke, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(Theme.Radius(14)),
            Padding = new Thickness(8), Margin = new Thickness(0, 0, 14, 14), AllowDrop = true, Child = content,
            Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 22, ShadowDepth = 5, Opacity = 0.5, Color = Colors.Black },
        };
        frame.DragOver += (_, e) => { e.Effects = e.Data.GetDataPresent(DataFormats.FileDrop) ? DragDropEffects.Copy : DragDropEffects.None; e.Handled = true; };
        frame.DragEnter += (_, _) => frame.BorderBrush = Theme.Accent;
        frame.DragLeave += (_, _) => frame.BorderBrush = Theme.Stroke;
        frame.Drop += (_, e) =>
        {
            frame.BorderBrush = Theme.Stroke;
            if (e.Data.GetData(DataFormats.FileDrop) is string[] files) Import(files);
        };
        popup.Child = frame;
        popup.Opened += (_, _) => searchBox.Focus();
        popup.IsOpen = true;
    }
}
