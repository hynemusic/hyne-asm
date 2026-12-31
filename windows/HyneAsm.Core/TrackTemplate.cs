using System.Text.Json;
using System.Text.Json.Serialization;
using HyneAsm.Core.Json;

namespace HyneAsm.Core;

/// <summary>How much goes to a return track, found by its name ("Reverb"): every set has its returns in another order.</summary>
public sealed record TrackSend : IJsonOnDeserialized
{
    /// <summary>Live's value, 0…1.</summary>
    [JsonRequired] public double Level { get; init; }
    [JsonRequired] public string Name { get; init; } = "";

    public TrackSend() { }
    public TrackSend(string name, double level) { Name = name; Level = level; }

    void IJsonOnDeserialized.OnDeserialized() => SwiftJson.RejectNull(nameof(TrackSend), Name);
}

/// <summary>Group tracks can't be created through Live's script interface.</summary>
public enum TrackKind { Midi, Audio, Return }

public static class TrackKindExtensions
{
    public static string Label(this TrackKind kind) => kind switch
    {
        TrackKind.Midi => Loc.T("MIDI-Spur", "MIDI Track"),
        TrackKind.Audio => Loc.T("Audiospur", "Audio Track"),
        _ => Loc.T("Return-Spur", "Return Track"),
    };

    public static string IconID(this TrackKind kind) => kind switch { TrackKind.Midi => "midi", TrackKind.Audio => "sampler", _ => "space" };
}

/// <summary>Makes a chain entry a track template: it creates a track (named like the entry) and puts the chain on it.</summary>
[JsonConverter(typeof(Reader))]
public sealed record TrackTemplate
{
    /// <summary>The first row of Live's colour palette, for the editor (Live takes the nearest colour it has).</summary>
    public static readonly IReadOnlyList<int> Colors = new[]
    {
        0xFF94A6, 0xFFA529, 0xCC9927, 0xF7F47C, 0xBFFB00, 0x1AFF2F, 0x25FFA8, 0x5CFFE8, 0x8BC5FF, 0x5480E4, 0x92A7FF, 0xD86CE4, 0xE553A0, 0xFFFFFF,
    };

    public TrackKind Kind { get; init; }
    /// <summary>Red, green and blue as one number, like Live has it; null = the colour Live picks.</summary>
    public int? Color { get; init; }
    public IReadOnlyList<TrackSend> Sends { get; init; }

    public TrackTemplate(TrackKind kind, int? color = null, IReadOnlyList<TrackSend>? sends = null)
    {
        Kind = kind; Color = color; Sends = sends ?? Array.Empty<TrackSend>();
    }

    public bool Equals(TrackTemplate? o) => o is not null && Kind == o.Kind && Color == o.Color && Sends.SequenceEqual(o.Sends);
    public override int GetHashCode() => HashCode.Combine(Kind, Color, Sends.Count);

    /// <summary>Never fails: a damaged template must not keep the menu it sits in from loading.</summary>
    internal sealed class Reader : JsonConverter<TrackTemplate>
    {
        public override TrackTemplate Read(ref Utf8JsonReader reader, Type type, JsonSerializerOptions o)
        {
            using var doc = JsonDocument.ParseValue(ref reader);
            var c = doc.RootElement;
            if (c.ValueKind != JsonValueKind.Object) return new TrackTemplate(TrackKind.Midi);
            var sends = SwiftJson.Lenient(c, "sends", o, () => new List<TrackSend>());
            return new TrackTemplate(SwiftJson.Lenient(c, "kind", o, () => TrackKind.Midi), SwiftJson.Lenient<int?>(c, "color", o, () => null),
                sends.Contains(null!) ? null : sends);
        }

        public override void Write(Utf8JsonWriter w, TrackTemplate value, JsonSerializerOptions o)
        {
            w.WriteStartObject();
            if (value.Color is { } color) w.WriteNumber("color", color);
            w.WriteString("kind", SwiftJson.RawValue(value.Kind));
            w.WritePropertyName("sends");
            JsonSerializer.Serialize(w, value.Sends, o);
            w.WriteEndObject();
        }
    }
}

/// <summary>The track selected in Live, as the script reads it. Live names the devices, not their presets or settings.</summary>
public sealed record TrackReading : IJsonOnDeserialized
{
    /// <summary><c>DeviceName</c> (JSON "device"): Live's own name for the kind of device ("Glue Compressor"), also when the
    /// user renamed it or loaded a preset.</summary>
    public sealed record Device : IJsonOnDeserialized
    {
        [JsonRequired] public string Name { get; init; } = "";
        [JsonRequired, JsonPropertyName("device")] public string DeviceName { get; init; } = "";
        [JsonRequired] public bool Plugin { get; init; }
        void IJsonOnDeserialized.OnDeserialized() => SwiftJson.RejectNull(nameof(Device), Name, DeviceName);
    }

    [JsonRequired] public string Name { get; init; } = "";
    [JsonRequired] public TrackKind Kind { get; init; }
    public int? Color { get; init; }
    [JsonRequired] public List<TrackSend> Sends { get; init; } = new();
    [JsonRequired] public List<Device> Devices { get; init; } = new();

    void IJsonOnDeserialized.OnDeserialized()
    {
        SwiftJson.RejectNull(nameof(TrackReading), Name, Sends, Devices);
        SwiftJson.RejectNullElements(nameof(TrackReading), Sends, Devices);
    }

    [JsonIgnore] public TrackTemplate Template => new(Kind, Color, Sends);

    /// <summary>The devices found in the plugin list, in order, and the names of the others.</summary>
    public (List<PluginItem> Steps, List<string> Missing) StepsIn(IReadOnlyList<PluginItem> items)
    {
        List<PluginItem> steps = new();
        List<string> missing = new();
        foreach (var d in Devices)
            if (Find(d, items) is { } item) steps.Add(item); else missing.Add(d.Name);
        return (steps, missing);
    }

    static PluginItem? Find(Device d, IReadOnlyList<PluginItem> items)
    {
        IEnumerable<PluginItem> Named(string name, params ItemSource[] sources)
        {
            var wanted = Text.Lower(name);
            return items.Where(i => sources.Contains(i.Source) && Text.Equal(Text.Lower(i.Name), wanted));
        }
        if (d.Plugin) return Named(d.Name, ItemSource.Plugins).OrderBy(PluginVariants.Rank).FirstOrDefault();   // a stable sort
        ItemSource[] devices = { ItemSource.Instruments, ItemSource.AudioEffects, ItemSource.MidiEffects, ItemSource.MaxForLive };
        if (!Text.Equal(Text.Lower(d.Name), Text.Lower(d.DeviceName)))
        {
            // Live renames a device to the preset loaded into it.
            if ((Named(d.Name, ItemSource.UserLibrary).FirstOrDefault() ?? Named(d.Name, ItemSource.UserFolders).FirstOrDefault()
                ?? Named(d.Name, ItemSource.LivePresets).FirstOrDefault(i => i.Path.Count > 0 && Text.Equal(i.Path[0], d.DeviceName))
                ?? Named(d.Name, devices).FirstOrDefault()) is { } found) return found;
        }
        return Named(d.DeviceName, devices).FirstOrDefault();
    }
}
