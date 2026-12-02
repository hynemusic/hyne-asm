namespace HyneAsm.Core;

/// <summary>The look of the settings window, the panel and the quick search.</summary>
public enum AppTheme { Original, Ableton, Hyne, Light, Retro }

public static class AppThemeExtensions
{
    public static string Title(this AppTheme theme) => theme switch
    {
        AppTheme.Original => "Original",
        AppTheme.Ableton => "Ableton",
        AppTheme.Hyne => "HYNE",
        AppTheme.Light => Loc.T("Hell", "Light"),
        AppTheme.Retro => "Retro PS1",
        _ => throw new ArgumentOutOfRangeException(nameof(theme)),
    };

    public static string Subtitle(this AppTheme theme) => theme switch
    {
        AppTheme.Original => Loc.T("Warmes Schwarz, leuchtende Pads in Orange", "Warm black, glowing pads in orange"),
        AppTheme.Ableton => Loc.T("Lives Grau mit Orange", "Live's grey with orange"),
        AppTheme.Hyne => Loc.T("Aus deinem Live-Theme", "From your Live theme"),
        AppTheme.Light => Loc.T("Weiß und klar", "White and clean"),
        AppTheme.Retro => Loc.T("PS1-Konsolengrau, Türkis & Blau, Logofarben", "PS1 console grey, teal & blue, logo colours"),
        _ => throw new ArgumentOutOfRangeException(nameof(theme)),
    };
}

/// <summary>Base colours of the theme the user replaced ("#RRGGBB"); null keeps the theme's own. Every other colour of the
/// palette (secondary text, strokes, pad gradients) is mixed from these, so the theme stays consistent.</summary>
public sealed record ThemeColors
{
    /// <summary>Lit pads, the open category, highlights.</summary>
    public string? Accent { get; init; }
    /// <summary>Panel and settings background.</summary>
    public string? Background { get; init; }
    /// <summary>Pads and list rows.</summary>
    public string? Pads { get; init; }
    public string? Text { get; init; }

    [System.Text.Json.Serialization.JsonIgnore]
    public bool IsEmpty => Accent == null && Background == null && Pads == null && Text == null;
}

public sealed partial record LauncherConfig
{
    /// <summary><see cref="ThemeColors"/> with nothing changed as an empty value; an empty one is stored as null.</summary>
    [System.Text.Json.Serialization.JsonIgnore]
    public ThemeColors ThemeColorSettings
    {
        get => ThemeColors ?? new ThemeColors();
        set => ThemeColors = value.IsEmpty ? null : value;
    }
}
