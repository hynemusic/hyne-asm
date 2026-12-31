namespace HyneAsm.Core;

public sealed record ColorDef(string Id, string De, string En, double Red, double Green, double Blue)
{
    public string Label => Loc.T(De, En);
}

public static class ColorPalette
{
    /// <summary>Stored on an entry to mean "no color, even if a rule would give one".</summary>
    public const string NoneID = "none";

    public static readonly IReadOnlyList<ColorDef> All = new ColorDef[]
    {
        new("red", "Rot", "Red", 0.93, 0.33, 0.31),
        new("orange", "Orange", "Orange", 0.98, 0.58, 0.20),
        new("yellow", "Gelb", "Yellow", 0.97, 0.83, 0.25),
        new("green", "Grün", "Green", 0.40, 0.80, 0.38),
        new("teal", "Türkis", "Teal", 0.25, 0.78, 0.75),
        new("blue", "Blau", "Blue", 0.33, 0.58, 0.96),
        new("purple", "Lila", "Purple", 0.67, 0.47, 0.93),
        new("pink", "Pink", "Pink", 0.95, 0.45, 0.70),
        new("gray", "Grau", "Gray", 0.62, 0.62, 0.62),
    };

    /// <summary>The colour menu as the user set it up (Settings → Appearance), set by the app on every config change;
    /// null = the built-in labels. Read by <see cref="Color(string?)"/> while drawing.</summary>
    public static List<ColorLabel>? Active { get; set; }

    /// <summary>A colour label: the menu's own (<see cref="Active"/>, else the built-in ones), or a colour given as "#RRGGBB".</summary>
    public static ColorDef? Color(string? id) => Color(id, Active);

    public static ColorDef? Color(string? id, IReadOnlyList<ColorLabel>? labels)
    {
        if (id == null) return null;
        if (labels != null)
        {
            if (labels.FirstOrDefault(l => Text.Equal(l.Id, id)) is { } l && ColorHex.Parse(l.Hex) is { } lrgb)
                return new ColorDef(l.Id, l.Name, l.Name, lrgb.Red, lrgb.Green, lrgb.Blue);
        }
        else if (All.FirstOrDefault(c => Text.Equal(c.Id, id)) is { } def) return def;
        if (ColorHex.Parse(id) is { } rgb)
        {
            var hex = ColorHex.Format(rgb);
            return new ColorDef(hex, hex, hex, rgb.Red, rgb.Green, rgb.Blue);
        }
        return null;
    }

    /// <summary>The built-in labels as editable entries (names in the current language).</summary>
    public static List<ColorLabel> DefaultLabels => All.Select(c => new ColorLabel(c.Id, c.Label, ColorHex.Format((c.Red, c.Green, c.Blue)))).ToList();
}

/// <summary>One colour of the colour menu: its id is stored on entries and categories, so renaming or recolouring it
/// changes everything that uses it.</summary>
public sealed record ColorLabel
{
    [System.Text.Json.Serialization.JsonRequired] public string Id { get; set; } = "";
    [System.Text.Json.Serialization.JsonRequired] public string Name { get; set; } = "";
    /// <summary>"#RRGGBB"</summary>
    [System.Text.Json.Serialization.JsonRequired] public string Hex { get; set; } = "";

    public ColorLabel() { }

    public ColorLabel(string id, string name, string hex) { Id = id; Name = name; Hex = hex; }
}

/// <summary>"#RRGGBB" colours (custom labels, changed theme colours).</summary>
public static class ColorHex
{
    public static (double Red, double Green, double Blue)? Parse(string text)
    {
        var s = text.Trim(' ');
        if (!s.StartsWith('#')) return null;
        s = s[1..];
        if (s.Length != 6 || !uint.TryParse(s, System.Globalization.NumberStyles.AllowHexSpecifier, System.Globalization.CultureInfo.InvariantCulture, out var v)) return null;
        return (((v >> 16) & 0xFF) / 255.0, ((v >> 8) & 0xFF) / 255.0, (v & 0xFF) / 255.0);
    }

    public static string Format((double Red, double Green, double Blue) c)
    {
        static int Byte(double x) => (int)Math.Round(Math.Min(Math.Max(x, 0), 1) * 255, MidpointRounding.AwayFromZero);
        return $"#{Byte(c.Red):X2}{Byte(c.Green):X2}{Byte(c.Blue):X2}";
    }
}

/// <summary>Colors that apply to a whole group of plugins — also to ones added later and to search hits.</summary>
public abstract record ColorRule
{
    public sealed record LiveDevices : ColorRule;
    public sealed record Vendor(string Name) : ColorRule;

    internal string Key => this switch
    {
        LiveDevices => "live",
        Vendor v => "vendor:" + v.Name,
        _ => throw new InvalidOperationException(),
    };

    /// <summary>Rules that can apply to a plugin: Live's own devices, or the manufacturer folder of a VST3/AU.</summary>
    public static IReadOnlyList<ColorRule> ForItem(PluginItem item) => item.Source switch
    {
        ItemSource.Instruments or ItemSource.AudioEffects or ItemSource.MidiEffects => new ColorRule[] { new LiveDevices() },
        ItemSource.Plugins when PluginGrouping.FormatLabel(item) != "VST2" && item.Path.Count > 1 => new ColorRule[] { new Vendor(item.Path[1]) },
        _ => Array.Empty<ColorRule>(),
    };
}

public sealed partial record LauncherConfig
{
    /// <summary>The entry's own color, else a matching rule. <see cref="ColorPalette.NoneID"/> on the entry means no color.</summary>
    public string? ColorID(Entry entry)
    {
        if (entry.ColorID != null) return entry.ColorID == ColorPalette.NoneID ? null : entry.ColorID;
        if (entry.IsFolder) return null;
        return ColorID(new PluginItem(entry.Uri, entry.Name, entry.Source, entry.Path));
    }

    public string? ColorID(PluginItem item)
    {
        foreach (var rule in ColorRule.ForItem(item))
            if (LookupColorRule(rule.Key) is { } id) return id;
        return null;
    }

    public string? GetColorRule(ColorRule rule) => LookupColorRule(rule.Key);

    /// <summary>Swift dictionaries treat canonically equal keys as one: an existing key keeps its spelling.</summary>
    public void SetColorRule(string? colorID, ColorRule rule)
    {
        var existing = ColorRules.Keys.FirstOrDefault(k => Text.Equal(k, rule.Key));
        if (colorID == null) { if (existing != null) ColorRules.Remove(existing); }
        else ColorRules[existing ?? rule.Key] = colorID;
    }

    /// <summary>Like icons, a color belongs to the plugin: every entry of it (all categories, all formats) changes.
    /// null falls back to the rules; a folder's color only changes that folder.</summary>
    public void SetColor(string? colorID, Guid entry, Guid categoryID)
    {
        if (FindEntry(entry, categoryID) is not { } target) return;
        foreach (var category in Categories)
            foreach (var e in category.Entries)
            {
                if (e.Id == target.Id || (!target.IsFolder && !e.IsFolder && SamePlugin(e, target))) e.ColorID = colorID;
                if (target.IsFolder) continue;
                foreach (var child in e.Children ?? new())
                    if (SamePlugin(child, target)) child.ColorID = colorID;
            }
    }

    /// <summary>Swift dictionaries treat canonically equal keys as one (a vendor folder may come decomposed).</summary>
    string? LookupColorRule(string key)
    {
        if (ColorRules.TryGetValue(key, out var id)) return id;
        foreach (var (k, v) in ColorRules) if (Text.Equal(k, key)) return v;
        return null;
    }
}

public sealed partial record LauncherConfig
{
    /// <summary>The colours of the colour menu, in menu order (the built-in ones until the user changes the list).</summary>
    [System.Text.Json.Serialization.JsonIgnore]
    public List<ColorLabel> LabelList => ColorLabels?.Select(l => l with { }).ToList() ?? ColorPalette.DefaultLabels;

    /// <summary>Renames and / or recolours a label. Invalid colours are ignored, a blank name keeps the old one.</summary>
    public void UpdateColorLabel(string id, string? name = null, string? hex = null)
    {
        var list = LabelList;
        var i = list.FindIndex(l => Text.Equal(l.Id, id));
        if (i < 0) return;
        if (name != null && Text.TrimWhitespaces(name).Length > 0) list[i].Name = Text.TrimWhitespaces(name);
        if (hex != null && ColorHex.Parse(hex) is { } rgb) list[i].Hex = ColorHex.Format(rgb);
        ColorLabels = list;
    }

    /// <summary>Adds a colour at the end of the menu and returns its id ("c1", "c2" …, never one used before).</summary>
    public string? AddColorLabel(string hex, string? name = null)
    {
        if (ColorHex.Parse(hex) is not { } rgb) return null;
        var list = LabelList;
        // Never reuse a number: entries may still carry a removed colour's id.
        var highest = list.Select(l => l.Id.StartsWith('c') && int.TryParse(l.Id[1..], System.Globalization.NumberStyles.None, System.Globalization.CultureInfo.InvariantCulture, out var n) ? n : (int?)null)
            .Where(n => n != null).Select(n => n!.Value).DefaultIfEmpty(0).Max();
        var next = Math.Max(highest, LastColorNumber) + 1;
        LastColorNumber = next;
        var label = name == null ? "" : Text.TrimWhitespaces(name);
        list.Add(new ColorLabel("c" + next, label.Length == 0 ? ColorHex.Format(rgb) : label, ColorHex.Format(rgb)));
        ColorLabels = list;
        return "c" + next;
    }

    /// <summary>Takes a colour out of the menu; entries that used it lose their colour.</summary>
    public void RemoveColorLabel(string id)
    {
        var list = LabelList;
        list.RemoveAll(l => Text.Equal(l.Id, id));
        ColorLabels = list;
    }

    public void MoveColorLabel(string id, int offset)
    {
        var list = LabelList;
        var i = list.FindIndex(l => Text.Equal(l.Id, id));
        if (i < 0) return;
        var j = Math.Min(Math.Max(i + offset, 0), list.Count - 1);
        var l = list[i];
        list.RemoveAt(i);
        list.Insert(j, l);
        ColorLabels = list;
    }

    /// <summary>Back to the built-in colours and names.</summary>
    public void ResetColorLabels() => ColorLabels = null;

    public void SetCategoryIcon(Guid id, string? iconID) { if (Categories.FirstOrDefault(c => c.Id == id) is { } c) c.IconID = iconID; }

    public void SetCategoryColor(Guid id, string? colorID) { if (Categories.FirstOrDefault(c => c.Id == id) is { } c) c.ColorID = colorID; }
}

/// <summary>Ready-made colour sets for the colour menu (Settings → Appearance). Picking one recolours and renames the nine
/// built-in colours in place, so entries keep their colour slot; colours the user added stay as they are.</summary>
public sealed record ColorPreset(string Id, string De, string En, IReadOnlyList<(string De, string En, string Hex)> Colors)
{
    public string Name => Loc.T(De, En);

    public static readonly ColorPreset Standard = new("standard", "Standard", "Standard",
        ColorPalette.All.Select(c => (c.De, c.En, ColorHex.Format((c.Red, c.Green, c.Blue)))).ToList());

    public static readonly IReadOnlyList<ColorPreset> All = new[]
    {
        Standard,
        new ColorPreset("ocean", "Ozean", "Ocean", new[]
        {
            ("Tiefsee", "Deep sea", "#0B3D91"),
            ("Kobalt", "Cobalt", "#1D4ED8"),
            ("Ozean", "Ocean", "#2F80ED"),
            ("Himmel", "Sky", "#3CABF7"),
            ("Cyan", "Cyan", "#22D3EE"),
            ("Lagune", "Lagoon", "#14B8A6"),
            ("Aqua", "Aqua", "#5EEAD4"),
            ("Eis", "Ice", "#93C5FD"),
            ("Schiefer", "Slate", "#64748B"),
        }),
        new ColorPreset("sunset", "Sonnenuntergang", "Sunset", new[]
        {
            ("Wein", "Wine", "#9F1239"),
            ("Rot", "Red", "#DC2626"),
            ("Orange", "Orange", "#F97316"),
            ("Bernstein", "Amber", "#F59E0B"),
            ("Gold", "Gold", "#FACC15"),
            ("Koralle", "Coral", "#FB7185"),
            ("Rosa", "Rose", "#EC4899"),
            ("Violett", "Violet", "#A855F7"),
            ("Stein", "Stone", "#A8A29E"),
        }),
        new ColorPreset("pastel", "Pastell", "Pastel", new[]
        {
            ("Rosé", "Blush", "#F4A6A6"),
            ("Pfirsich", "Peach", "#F8C59B"),
            ("Zitrone", "Lemon", "#F6E7A1"),
            ("Minze", "Mint", "#B8E6B0"),
            ("Aqua", "Aqua", "#A8E6E0"),
            ("Himmel", "Sky", "#A9C8F5"),
            ("Lavendel", "Lavender", "#C9B6F2"),
            ("Flieder", "Lilac", "#F3B6D6"),
            ("Wolke", "Cloud", "#CFCFD4"),
        }),
    };
}

public sealed partial record LauncherConfig
{
    /// <summary>Recolours and renames the built-in colours with a ready-made set (the user's own colours stay).</summary>
    public void ApplyColorPreset(string id)
    {
        if (ColorPreset.All.FirstOrDefault(p => p.Id == id) is not { } preset) return;
        if (preset.Id == ColorPreset.Standard.Id && (ColorLabels ?? new()).All(l => ColorPalette.All.Any(d => Text.Equal(d.Id, l.Id))))
        {
            ColorLabels = null;   // only built-in colours: back to the plain default
            return;
        }
        var list = LabelList;
        for (var i = 0; i < ColorPalette.All.Count; i++)
        {
            var j = list.FindIndex(l => Text.Equal(l.Id, ColorPalette.All[i].Id));
            if (j < 0) continue;
            list[j].Name = Loc.T(preset.Colors[i].De, preset.Colors[i].En);
            list[j].Hex = preset.Colors[i].Hex;
        }
        ColorLabels = list;
    }

    /// <summary>The ready-made set the built-in colours currently match, if any.</summary>
    [System.Text.Json.Serialization.JsonIgnore]
    public string? ActiveColorPreset
    {
        get
        {
            var list = LabelList;
            return ColorPreset.All.FirstOrDefault(p => ColorPalette.All.Select((d, i) => (d, i)).All(x =>
                list.FirstOrDefault(l => Text.Equal(l.Id, x.d.Id)) is not { } l || string.Equals(l.Hex, p.Colors[x.i].Hex, StringComparison.OrdinalIgnoreCase)))?.Id;
        }
    }
}

public static class ColorPaletteFiles
{
    /// <summary>Every colour in a text (a palette file): "#RRGGBB" / "RRGGBB" words and "R G B" lines (GIMP .gpl), in
    /// order, without duplicates.</summary>
    public static List<string> Extract(string text)
    {
        var found = new List<string>();
        void Add(string hex) { if (!found.Contains(hex)) found.Add(hex); }
        foreach (var raw in text.Split('\n'))
        {
            var line = raw.TrimEnd('\r');
            var parts = line.Split(new[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length >= 3 && int.TryParse(parts[0], System.Globalization.NumberStyles.AllowLeadingSign, System.Globalization.CultureInfo.InvariantCulture, out var r)
                && int.TryParse(parts[1], System.Globalization.NumberStyles.AllowLeadingSign, System.Globalization.CultureInfo.InvariantCulture, out var g)
                && int.TryParse(parts[2], System.Globalization.NumberStyles.AllowLeadingSign, System.Globalization.CultureInfo.InvariantCulture, out var b)
                && new[] { r, g, b }.All(v => v is >= 0 and <= 255))
            {
                Add(ColorHex.Format((r / 255.0, g / 255.0, b / 255.0)));
                continue;
            }
            foreach (var w in System.Text.RegularExpressions.Regex.Split(line, "[^0-9A-Fa-f#]+"))
            {
                if (w.Length == 0) continue;
                var digits = w.StartsWith('#') ? w[1..] : w;
                if (digits.Length != 6 || digits.Contains('#') || ColorHex.Parse("#" + digits) is not { } rgb) continue;
                // A bare word like "decade" is hex too: only take it with a "#" or when it has a digit in it.
                if (!w.StartsWith('#') && !digits.Any(char.IsDigit)) continue;
                Add(ColorHex.Format(rgb));
            }
        }
        return found;
    }

    /// <summary><paramref name="count"/> colours spread evenly along the fade through <paramref name="stops"/>.</summary>
    public static List<string> Spread(IReadOnlyList<string> stops, int count)
    {
        var rgb = stops.Select(ColorHex.Parse).Where(c => c != null).Select(c => c!.Value).ToList();
        if (count <= 0 || rgb.Count == 0) return new();
        if (rgb.Count == 1) return Enumerable.Repeat(ColorHex.Format(rgb[0]), count).ToList();
        return Enumerable.Range(0, count).Select(i =>
        {
            var t = count == 1 ? 0 : (double)i / (count - 1) * (rgb.Count - 1);
            var k = Math.Min((int)t, rgb.Count - 2);
            var f = t - k;
            var (a, b) = (rgb[k], rgb[k + 1]);
            return ColorHex.Format((a.Red + (b.Red - a.Red) * f, a.Green + (b.Green - a.Green) * f, a.Blue + (b.Blue - a.Blue) * f));
        }).ToList();
    }
}

public sealed partial record LauncherConfig
{
    /// <summary>A palette of the user's own: the nine built-in colours take the given colours (nine or more: the first
    /// nine; fewer: spread along the fade through them, e.g. a start and an end colour). Own colours stay.</summary>
    public void ApplyCustomPalette(IReadOnlyList<string> colors)
    {
        var valid = colors.Select(ColorHex.Parse).Where(c => c != null).Select(c => ColorHex.Format(c!.Value)).ToList();
        if (valid.Count < 2) return;
        var n = ColorPalette.All.Count;
        var nine = valid.Count >= n ? valid.Take(n).ToList() : ColorPaletteFiles.Spread(valid, n);
        var list = LabelList;
        for (var i = 0; i < n; i++)
        {
            var j = list.FindIndex(l => Text.Equal(l.Id, ColorPalette.All[i].Id));
            if (j < 0) continue;
            list[j].Name = Loc.T($"Ton {i + 1}", $"Shade {i + 1}");
            list[j].Hex = nine[i];
        }
        ColorLabels = list;
    }
}

/// <summary>A palette the user saved: the names and colours of the nine built-in colours at that moment.</summary>
public sealed record SavedPalette
{
    [System.Text.Json.Serialization.JsonRequired] public string Id { get; set; } = "";
    [System.Text.Json.Serialization.JsonRequired] public string Name { get; set; } = "";
    /// <summary>One per built-in colour, in <see cref="ColorPalette.All"/> order.</summary>
    [System.Text.Json.Serialization.JsonRequired] public List<ColorLabel> Colors { get; set; } = new();

    public SavedPalette() { }

    public SavedPalette(string id, string name, List<ColorLabel> colors) { Id = id; Name = name; Colors = colors; }
}

public sealed partial record LauncherConfig
{
    /// <summary>Saves the nine built-in colours as they are now under <paramref name="name"/> (a palette of that name is
    /// replaced). Returns its id ("p1", "p2" …).</summary>
    public string? SavePalette(string name)
    {
        var title = Text.TrimWhitespaces(name);
        if (title.Length == 0) return null;
        var list = LabelList;
        var colors = ColorPalette.All.Select(d => list.FirstOrDefault(l => Text.Equal(l.Id, d.Id)) is { } l ? l with { }
            : new ColorLabel(d.Id, d.Label, ColorHex.Format((d.Red, d.Green, d.Blue)))).ToList();
        var i = SavedPalettes.FindIndex(p => string.Compare(p.Name, title, StringComparison.CurrentCultureIgnoreCase) == 0);
        if (i >= 0) { SavedPalettes[i].Colors = colors; return SavedPalettes[i].Id; }
        var highest = SavedPalettes.Select(p => p.Id.StartsWith('p') && int.TryParse(p.Id[1..], System.Globalization.NumberStyles.None, System.Globalization.CultureInfo.InvariantCulture, out var n) ? n : 0)
            .DefaultIfEmpty(0).Max();
        var id = "p" + (highest + 1);
        SavedPalettes.Add(new SavedPalette(id, title, colors));
        return id;
    }

    public void RemoveSavedPalette(string id) => SavedPalettes.RemoveAll(p => p.Id == id);

    /// <summary>Puts a saved palette's names and colours back on the built-in colours (own colours stay).</summary>
    public void ApplySavedPalette(string id)
    {
        if (SavedPalettes.FirstOrDefault(p => p.Id == id) is not { } palette) return;
        var list = LabelList;
        foreach (var saved in palette.Colors)
        {
            var j = list.FindIndex(l => Text.Equal(l.Id, saved.Id));
            if (j < 0) continue;
            list[j].Name = saved.Name;
            list[j].Hex = saved.Hex;
        }
        ColorLabels = list;
    }

    /// <summary>The saved palette the built-in colours currently match (names and colours), if any.</summary>
    [System.Text.Json.Serialization.JsonIgnore]
    public string? ActiveSavedPalette
    {
        get
        {
            var list = LabelList;
            return SavedPalettes.FirstOrDefault(p => p.Colors.All(saved =>
                list.FirstOrDefault(l => Text.Equal(l.Id, saved.Id)) is not { } l
                || (string.Equals(l.Hex, saved.Hex, StringComparison.OrdinalIgnoreCase) && l.Name == saved.Name)))?.Id;
        }
    }
}
