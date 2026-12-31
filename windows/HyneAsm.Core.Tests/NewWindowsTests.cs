using W = HyneAsm.Core.NewWindows.Window;
using I = HyneAsm.Core.NewWindows.Item;

namespace HyneAsm.Core.Tests;

/// <summary>Twin of NewWindowsTests.swift.</summary>
public class NewWindowsTests
{
    static string[] Close(W[] now, I[] inserted, params string[] before) => NewWindows.ToClose(before.ToHashSet(), now, inserted).ToArray();
    static readonly I diva = new("Diva", true);

    [Fact]
    public void New_window_of_ticked_plugin_closes()
    {
        Assert.Equal(new string[] { "1" }, Close(new[] { new W("1", "Diva/1-MIDI") }, new[] { diva }));
        Assert.Equal(new string[] { "1" }, Close(new[] { new W("1", "Diva") }, new[] { diva }));
    }

    [Fact]
    public void Window_open_before_stays_open()
    {
        Assert.Equal(new string[] { "2" }, Close(new[] { new W("1", "Diva/1-MIDI"), new W("2", "Diva/1-MIDI") }, new[] { diva }, "1"));
    }

    [Fact]
    public void Window_opened_by_hand_meanwhile_stays_open()
    {
        Assert.Equal(new string[] {  }, Close(new[] { new W("1", "Serum/2-MIDI") }, new[] { diva }));
        Assert.Equal(new string[] {  }, Close(new[] { new W("1", "Serum/Diva") }, new[] { diva }));
    }

    [Fact]
    public void No_tick_returns_nothing()
    {
        Assert.Equal(new string[] {  }, Close(new[] { new W("1", "Diva/1-MIDI") }, new[] { new I("Diva", false) }));
    }

    [Fact]
    public void Only_the_ticked_step_of_a_chain()
    {
        var chain = new[] { new I("Pro-Q 3", false), diva };
        Assert.Equal(new string[] { "2" }, Close(new[] { new W("1", "Pro-Q 3/Bass"), new W("2", "Diva/Bass") }, chain));
    }

    [Fact]
    public void Same_plugin_twice_stays_open_unless_both_ticked()
    {
        var open = new I("Diva", false);
        Assert.Equal(new string[] {  }, Close(new[] { new W("1", "Diva/Bass") }, new[] { diva, open }));
        Assert.Equal(new string[] { "1" }, Close(new[] { new W("1", "Diva/Bass") }, new[] { diva, diva }));
    }

    [Fact]
    public void Exact_name_wins_over_longer_one()
    {
        var items = new[] { new I("Pro-Q", true), new I("Pro-Q 3", false) };
        Assert.Equal(new string[] { "2" }, Close(new[] { new W("1", "Pro-Q 3/Bass"), new W("2", "Pro-Q/Bass") }, items));
    }

    [Fact]
    public void Added_words_in_the_title_still_match()
    {
        Assert.Equal(new string[] { "1" }, Close(new[] { new W("1", "diva (x64)/Bass") }, new[] { diva }));
        Assert.Equal(new string[] {  }, Close(new[] { new W("1", "Divarium/Bass") }, new[] { diva }));
    }

    [Fact]
    public void Empty_title_or_name_stays_open()
    {
        Assert.Equal(new string[] {  }, Close(new[] { new W("1", "") }, new[] { diva }));
        Assert.Equal(new string[] {  }, Close(new[] { new W("1", "Diva") }, new[] { new I("", true) }));
    }
}
