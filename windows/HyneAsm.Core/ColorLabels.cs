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

    /// <summary>The colour menu as the user set it up (Settings → Customize), set by the app on every config change;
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
