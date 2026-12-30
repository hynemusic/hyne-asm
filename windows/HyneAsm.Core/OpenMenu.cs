using System.Text.Json.Serialization;
using HyneAsm.Core.Json;

namespace HyneAsm.Core;

/// <summary>The mouse click in Live that opens the panel.</summary>
public enum MenuClick { DoubleRight, TripleRight, AltRight, Middle, Button4, Button5, Off }

public static class MenuClickExtensions
{
    /// <summary>1 = right, 2 = middle, 3 and 4 = the side buttons (macOS numbering); null = no click opens it.</summary>
    public static int? Button(this MenuClick c) => c switch
    {
        MenuClick.DoubleRight or MenuClick.TripleRight or MenuClick.AltRight => 1,
        MenuClick.Middle => 2, MenuClick.Button4 => 3, MenuClick.Button5 => 4, _ => null,
    };

    public static int Presses(this MenuClick c) => c switch { MenuClick.DoubleRight => 2, MenuClick.TripleRight => 3, _ => 1 };

    /// <summary>Whether a press of <paramref name="button"/> with these keys held counts.</summary>
    public static bool Matches(this MenuClick c, int button, ModifierSet modifiers) => button == c.Button() && c switch
    {
        MenuClick.DoubleRight or MenuClick.TripleRight => true,
        MenuClick.AltRight => modifiers == ModifierSet.Alt,
        _ => modifiers == default,
    };

    public static string Label(this MenuClick c) => c switch
    {
        MenuClick.DoubleRight => Loc.T("Doppelter Rechtsklick", "Double right-click"),
        MenuClick.TripleRight => Loc.T("Dreifacher Rechtsklick", "Triple right-click"),
        MenuClick.AltRight => Loc.T("Alt + Rechtsklick", "Alt + right-click"),
        MenuClick.Middle => Loc.T("Mittlere Maustaste", "Middle mouse button"),
        MenuClick.Button4 => Loc.T("Seitentaste 4 (Zurück)", "Side button 4 (Back)"),
        MenuClick.Button5 => Loc.T("Seitentaste 5 (Vor)", "Side button 5 (Forward)"),
        _ => Loc.T("Aus", "Off"),
    };
}

/// <summary>How the panel opens in Live. Stored as an optional block in the config, so files without it keep their exact form.</summary>
public sealed record OpenMenuSettings : IJsonOnDeserialized
{
    public MenuClick Click { get; set; } = MenuClick.DoubleRight;
    /// <summary>Opens (or closes) the panel at the pointer; empty = off (the default).</summary>
    public List<KeyCombo> Keys { get; set; } = new();

    /// <summary>A fresh copy of the defaults on every call.</summary>
    public static OpenMenuSettings Default => new();

    void IJsonOnDeserialized.OnDeserialized()
    {
        Keys ??= new();
        SwiftJson.RejectNullElements(nameof(OpenMenuSettings), Keys);
    }

    /// <summary>"Double right-click", "Middle mouse button / Alt+Space"; null when nothing opens it.</summary>
    public string? Summary(Func<KeyCombo, string> describe)
    {
        var ways = (Click == MenuClick.Off ? Enumerable.Empty<string>() : new[] { Click.Label() }).Concat(Keys.Select(describe)).ToList();
        return ways.Count == 0 ? null : string.Join(" / ", ways);
    }

    public bool Equals(OpenMenuSettings? o) => o is not null && Click == o.Click && ValueEquality.Lists(Keys, o.Keys);

    public override int GetHashCode() => HashCode.Combine(Click, ValueEquality.Hash(Keys));
}

public sealed partial record LauncherConfig
{
    /// <summary>"Open the menu"; checked before every other shortcut.</summary>
    public bool IsOpenMenuShortcut(ushort keyCode, ModifierSet modifiers) => OpenMenuSettings.Keys.Contains(new KeyCombo(keyCode, modifiers));
}
