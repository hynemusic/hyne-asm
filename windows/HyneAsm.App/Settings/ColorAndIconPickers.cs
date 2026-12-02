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

/// <summary>A colour wheel (hue around, saturation outwards) with a brightness slider and a hex field, in the theme's
/// look. Every change is reported to <c>onChange</c> right away (live preview); Cancel reports the start colour again.</summary>
static class ColorWheel
{
    const int Size = 220;

    public static string? Pick(Window owner, string title, string? initial, Action<string>? onChange = null)
    {
        var start = Theme.Hex(initial) ?? Color.FromRgb(0xFF, 0x8C, 0x1A);
        var (h, s, v) = ToHsv(start);
        string? result = null;
        var wheel = new Image { Width = Size, Height = Size, Source = WheelBitmap(1), Cursor = Cursors.Cross };
        var marker = new Ellipse { Width = 14, Height = 14, Stroke = Brushes.White, StrokeThickness = 2, IsHitTestVisible = false,
            Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 4, ShadowDepth = 0, Opacity = 0.8 } };
        var canvas = new Canvas { Width = Size, Height = Size };
        canvas.Children.Add(wheel);
        canvas.Children.Add(marker);
        var slider = new Slider { Minimum = 0, Maximum = 1, Value = v, Width = Size, Margin = new Thickness(0, 12, 0, 0) };
        var swatch = new Border { Width = 46, Height = 28, CornerRadius = new CornerRadius(6), BorderBrush = Theme.Stroke, BorderThickness = new Thickness(1) };
        var hex = UI.TextBox(Theme.ToHex(start));
        hex.Width = 110;
        hex.Margin = new Thickness(10, 0, 0, 0);
        var updating = false;

        void Update(bool fromHex = false)
        {
            var c = FromHsv(h, s, v);
            Canvas.SetLeft(marker, Size / 2.0 + Math.Cos(h * Math.PI / 180) * s * Size / 2 - 7);
            Canvas.SetTop(marker, Size / 2.0 - Math.Sin(h * Math.PI / 180) * s * Size / 2 - 7);
            swatch.Background = Theme.B(c);
            updating = true;
            if (!fromHex) hex.Text = Theme.ToHex(c);
            slider.Value = v;
            updating = false;
            onChange?.Invoke(Theme.ToHex(c));
        }

        void PickAt(Point p)
        {
            double dx = p.X - Size / 2.0, dy = Size / 2.0 - p.Y;
            h = (Math.Atan2(dy, dx) * 180 / Math.PI + 360) % 360;
            s = Math.Min(1, Math.Sqrt(dx * dx + dy * dy) / (Size / 2.0));
            Update();
        }

        wheel.MouseLeftButtonDown += (_, e) => { wheel.CaptureMouse(); PickAt(e.GetPosition(wheel)); };
        wheel.MouseMove += (_, e) => { if (wheel.IsMouseCaptured) PickAt(e.GetPosition(wheel)); };
        wheel.MouseLeftButtonUp += (_, _) => wheel.ReleaseMouseCapture();
        slider.ValueChanged += (_, e) => { if (updating) return; v = e.NewValue; wheel.Source = WheelBitmap(v); Update(); };
        hex.TextChanged += (_, _) =>
        {
            if (updating || Theme.Hex(hex.Text.Trim()) is not { } c) return;
            (h, s, v) = ToHsv(c);
            wheel.Source = WheelBitmap(v);
            Update(fromHex: true);
        };

        var panel = new StackPanel();
        panel.Children.Add(UI.Text(title, 16, weight: FontWeights.Bold));
        canvas.Margin = new Thickness(0, 14, 0, 0);
        panel.Children.Add(canvas);
        panel.Children.Add(slider);
        var line = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 12, 0, 0) };
        line.Children.Add(swatch);
        line.Children.Add(hex);
        panel.Children.Add(line);
        Window? w = null;
        panel.Children.Add(UI.Buttons(
            UI.Button(Loc.T("Abbrechen", "Cancel"), () => { onChange?.Invoke(Theme.ToHex(start)); w!.Close(); }),
            UI.Primary("OK", () => { result = Theme.ToHex(FromHsv(h, s, v)); w!.Close(); })));
        w = UI.Dialog(owner, panel);
        w.KeyDown += (_, e) => { if (e.Key == Key.Escape) { onChange?.Invoke(Theme.ToHex(start)); w.Close(); } };
        wheel.Source = WheelBitmap(v);
        updating = true;
        Canvas.SetLeft(marker, Size / 2.0 + Math.Cos(h * Math.PI / 180) * s * Size / 2 - 7);
        Canvas.SetTop(marker, Size / 2.0 - Math.Sin(h * Math.PI / 180) * s * Size / 2 - 7);
        swatch.Background = Theme.B(start);
        updating = false;
        w.ShowDialog();
        return result;
    }

    static WriteableBitmap WheelBitmap(double value)
    {
        var bmp = new WriteableBitmap(Size, Size, 96, 96, PixelFormats.Bgra32, null);
        var px = new byte[Size * Size * 4];
        var r = Size / 2.0;
        for (var y = 0; y < Size; y++)
            for (var x = 0; x < Size; x++)
            {
                double dx = x + 0.5 - r, dy = r - (y + 0.5);
                var d = Math.Sqrt(dx * dx + dy * dy) / r;
                var i = (y * Size + x) * 4;
                if (d > 1) continue;
                var c = FromHsv((Math.Atan2(dy, dx) * 180 / Math.PI + 360) % 360, d, value);
                var a = d > 0.985 ? (byte)Math.Max(0, (1 - d) / 0.015 * 255) : (byte)255;
                px[i] = c.B; px[i + 1] = c.G; px[i + 2] = c.R; px[i + 3] = a;
            }
        bmp.WritePixels(new Int32Rect(0, 0, Size, Size), px, Size * 4, 0);
        return bmp;
    }

    static Color FromHsv(double h, double s, double v)
    {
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
            if (ColorWheel.Pick(owner, Loc.T("Eigene Farbe", "Custom colour"), start) is { } hex)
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
