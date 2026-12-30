using HyneAsm.Core;
using HyneAsm.Core.Json;

namespace HyneAsm.Core.Tests;

/// <summary>Same cases as Tests/HMLauncherCoreTests/OpenMenuTests.swift.</summary>
public class OpenMenuTests
{
    [Fact]
    public void Stored_only_when_changed()
    {
        var config = LauncherConfig.MakeDefault();
        Assert.Equal(MenuClick.DoubleRight, config.OpenMenuSettings.Click);
        Assert.DoesNotContain("openMenu", SwiftJson.Serialize(config));
        var combo = new KeyCombo(49, ModifierSet.Alt);
        config.OpenMenuSettings = new OpenMenuSettings { Click = MenuClick.Off, Keys = new() { combo } };
        var json = SwiftJson.Serialize(config);
        Assert.Contains("\"off\"", json);
        var back = SwiftJson.Deserialize<LauncherConfig>(json);
        Assert.Equal(config.OpenMenu, back.OpenMenu);
        Assert.True(back.IsOpenMenuShortcut(49, ModifierSet.Alt));
        Assert.False(back.IsOpenMenuShortcut(49, ModifierSet.Ctrl));
        Assert.NotNull(back.ShortcutOwner(combo));
        config.OpenMenuSettings = OpenMenuSettings.Default;
        Assert.Null(config.OpenMenu);
    }

    [Fact]
    public void Matches()
    {
        Assert.True(MenuClick.DoubleRight.Matches(1, ModifierSet.Shift));
        Assert.False(MenuClick.Off.Matches(1, default));
        Assert.True(MenuClick.AltRight.Matches(1, ModifierSet.Alt));
        Assert.False(MenuClick.AltRight.Matches(1, default));
        Assert.True(MenuClick.Middle.Matches(2, default));
        Assert.False(MenuClick.Middle.Matches(2, ModifierSet.Alt | ModifierSet.Cmd));
        Assert.Equal(new int?[] { 3, 4 }, new[] { MenuClick.Button4.Button(), MenuClick.Button5.Button() });
    }

    [Fact]
    public void Summary()
    {
        var s = new OpenMenuSettings { Keys = new() { new KeyCombo(96, default) } };
        Assert.Equal(MenuClick.DoubleRight.Label() + " / F5", s.Summary(_ => "F5"));
        Assert.Null(new OpenMenuSettings { Click = MenuClick.Off }.Summary(_ => ""));
    }
}
