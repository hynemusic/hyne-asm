using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using HyneAsm.Core;

namespace HyneAsm.App;

/// <summary>Icons the user added (single files, a folder or a .zip icon pack), kept as copies in
/// "%APPDATA%\HYNE ASM\Icons" (like the Mac's UserIcons.swift). Their ids are "user:&lt;file name&gt;".
/// One-colour icons (black, white or grey on transparent) are tinted like the built-in ones; colourful ones keep their colours.</summary>
static class UserIcons
{
    /// <summary>What WPF can read (the Mac also takes SVG and PDF).</summary>
    public static readonly string[] FileTypes = { "png", "jpg", "jpeg", "bmp", "gif", "ico", "tif", "tiff" };

    public static string Folder => System.IO.Path.Combine(System.IO.Path.GetDirectoryName(ConfigStore.DefaultPath)!, "Icons");

    sealed record Loaded(BitmapSource Image, bool Template);
    static readonly Dictionary<string, Loaded?> cache = new();
    static List<string>? ids;

    /// <summary>Ids of all user icons, sorted by name.</summary>
    public static IReadOnlyList<string> IDs => ids ??= Scan();

    static List<string> Scan()
    {
        if (!Directory.Exists(Folder)) return new();
        return Directory.EnumerateFiles(Folder)
            .Where(f => FileTypes.Contains(System.IO.Path.GetExtension(f).TrimStart('.').ToLowerInvariant()))
            .Select(f => IconCatalog.UserPrefix + System.IO.Path.GetFileName(f))
            .OrderBy(x => x, StringComparer.CurrentCultureIgnoreCase).ToList();
    }

    public static void Reload() { ids = null; cache.Clear(); }

    /// <summary>Readable name for the picker: the file name without extension.</summary>
    public static string Label(string id) => System.IO.Path.GetFileNameWithoutExtension(id[IconCatalog.UserPrefix.Length..]);

    static Loaded? Load(string id)
    {
        if (cache.TryGetValue(id, out var hit)) return hit;
        Loaded? loaded = null;
        try
        {
            var path = System.IO.Path.Combine(Folder, id[IconCatalog.UserPrefix.Length..]);
            if (File.Exists(path))
            {
                var bmp = new BitmapImage();
                bmp.BeginInit();
                bmp.CacheOption = BitmapCacheOption.OnLoad;
                bmp.DecodePixelWidth = 96;
                bmp.UriSource = new Uri(path);
                bmp.EndInit();
                bmp.Freeze();
                loaded = new Loaded(bmp, IsMonochrome(bmp));
            }
        }
        catch { loaded = null; }
        cache[id] = loaded;
        return loaded;
    }

    /// <summary>The icon as an element <paramref name="size"/> high: tinted with <paramref name="brush"/> when it is a
    /// one-colour icon. null when its file is gone.</summary>
    public static FrameworkElement? Element(string id, double size, Brush brush)
    {
        if (!IconCatalog.IsUser(id) || Load(id) is not { } l) return null;
        if (!l.Template)
            return new Image { Source = l.Image, Width = size, Height = size, Stretch = Stretch.Uniform, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        return new Rectangle
        {
            Width = size, Height = size, Fill = brush, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
            OpacityMask = new ImageBrush(l.Image) { Stretch = Stretch.Uniform },
        };
    }

    /// <summary>Copies icon files in: single images, folders (also their subfolders) and .zip packs. Returns the ids added.</summary>
    public static List<string> Import(IEnumerable<string> paths)
    {
        Directory.CreateDirectory(Folder);
        var added = new List<string>();
        foreach (var p in paths) added.AddRange(ImportItem(p, 0));
        Reload();
        return added;
    }

    static IEnumerable<string> ImportItem(string path, int depth)
    {
        if (Directory.Exists(path))
        {
            if (depth >= 4) return Array.Empty<string>();
            return Directory.EnumerateFileSystemEntries(path).Where(e => !System.IO.Path.GetFileName(e).StartsWith('.'))
                .SelectMany(e => ImportItem(e, depth + 1)).ToList();
        }
        if (!File.Exists(path)) return Array.Empty<string>();
        var ext = System.IO.Path.GetExtension(path).TrimStart('.').ToLowerInvariant();
        if (ext == "zip") return ImportZip(path);
        if (!FileTypes.Contains(ext)) return Array.Empty<string>();
        var name = SafeName(System.IO.Path.GetFileName(path));
        try
        {
            File.Copy(path, System.IO.Path.Combine(Folder, name), overwrite: true);
            return new[] { IconCatalog.UserPrefix + name };
        }
        catch { return Array.Empty<string>(); }
    }

    static IEnumerable<string> ImportZip(string path)
    {
        var temp = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "hyneasm-icons-" + Guid.NewGuid().ToString("N"));
        try
        {
            // Only image entries, written by their file name: nothing in the pack can land outside the temp folder.
            Directory.CreateDirectory(temp);
            using var zip = ZipFile.OpenRead(path);
            foreach (var entry in zip.Entries)
            {
                var ext = System.IO.Path.GetExtension(entry.Name).TrimStart('.').ToLowerInvariant();
                if (entry.Name.Length == 0 || entry.Name.StartsWith('.') || !FileTypes.Contains(ext) || entry.Length > 4_000_000) continue;
                entry.ExtractToFile(System.IO.Path.Combine(temp, SafeName(entry.Name)), overwrite: true);
            }
            return ImportItem(temp, 0).ToList();
        }
        catch { return Array.Empty<string>(); }
        finally { try { Directory.Delete(temp, true); } catch { } }
    }

    public static void Remove(string id)
    {
        if (!IconCatalog.IsUser(id)) return;
        try { File.Delete(System.IO.Path.Combine(Folder, SafeName(id[IconCatalog.UserPrefix.Length..]))); } catch { }
        Reload();
    }

    static string SafeName(string name)
    {
        var cleaned = string.Concat(name.Select(ch => System.IO.Path.GetInvalidFileNameChars().Contains(ch) ? '-' : ch));
        return cleaned.StartsWith('.') ? "icon" + cleaned : cleaned;
    }

    /// <summary>True when every visible pixel is grey (line icons): such icons are tinted like the built-in ones.</summary>
    static bool IsMonochrome(BitmapSource image)
    {
        var scale = 24.0 / Math.Max(image.PixelWidth, image.PixelHeight);
        BitmapSource small = new TransformedBitmap(image, new ScaleTransform(Math.Min(1, scale), Math.Min(1, scale)));
        small = new FormatConvertedBitmap(small, PixelFormats.Bgra32, null, 0);
        var stride = small.PixelWidth * 4;
        var px = new byte[stride * small.PixelHeight];
        small.CopyPixels(px, stride, 0);
        var transparent = 0;
        for (var i = 0; i < px.Length; i += 4)
        {
            if (px[i + 3] < 40) { transparent++; continue; }
            int b = px[i], g = px[i + 1], r = px[i + 2];
            if (Math.Max(r, Math.Max(g, b)) - Math.Min(r, Math.Min(g, b)) > 30) return false;
        }
        return transparent > 0;
    }
}
