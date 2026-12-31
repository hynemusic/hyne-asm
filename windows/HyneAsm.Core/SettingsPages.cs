namespace HyneAsm.Core;

/// <summary>The pages of the settings window, in the order of the sidebar.</summary>
public enum SettingsPage { Library, Profiles, Appearance, Open, Insert, Search, Stats, Connection }

/// <summary>The headings in the sidebar.</summary>
public enum SettingsGroup { Menu, Live, App }

public static class SettingsPages
{
    public static string Title(this SettingsPage page) => page switch
    {
        SettingsPage.Library => Loc.T("Bibliothek", "Library"),
        SettingsPage.Profiles => Loc.T("Profile", "Profiles"),
        SettingsPage.Appearance => Loc.T("Aussehen", "Appearance"),
        SettingsPage.Open => Loc.T("Öffnen & Tasten", "Open & Shortcuts"),
        SettingsPage.Insert => Loc.T("Einfügen & Fenster", "Insert & Windows"),
        SettingsPage.Search => Loc.T("Suche & Projekte", "Search & Projects"),
        SettingsPage.Stats => Loc.T("Statistik", "Stats"),
        _ => Loc.T("Verbindung", "Connection"),
    };

    public static SettingsGroup Group(this SettingsPage page) => page switch
    {
        SettingsPage.Library or SettingsPage.Profiles or SettingsPage.Appearance => SettingsGroup.Menu,
        SettingsPage.Open or SettingsPage.Insert or SettingsPage.Search => SettingsGroup.Live,
        _ => SettingsGroup.App,
    };

    public static string Title(this SettingsGroup group) => group switch
    {
        SettingsGroup.Menu => Loc.T("Dein Menü", "Your Menu"),
        SettingsGroup.Live => Loc.T("In Live", "In Live"),
        _ => Loc.T("App", "App"),
    };

    public static IEnumerable<SettingsPage> Pages(this SettingsGroup group) => Enum.GetValues<SettingsPage>().Where(p => p.Group() == group);
}
