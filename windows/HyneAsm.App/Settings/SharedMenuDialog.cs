using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using HyneAsm.Core;

namespace HyneAsm.App.Settings;

/// <summary>What is in a shared menu, before anything changes.</summary>
static class SharedMenuDialog
{
    internal static readonly Brush Success = Theme.B(Color.FromRgb(0x4C, 0xCC, 0x80));
    static Window? open;

    /// <summary>False when the text isn't a link to a menu.</summary>
    public static bool Open(SettingsWindow owner, AppModel model, string text)
    {
        SharedMenu menu;
        try { menu = MenuLink.Read(text); } catch (NotAMenuLinkException) { return false; }
        open?.Close();
        Show(owner, model, menu);
        return true;
    }

    static void Show(SettingsWindow owner, AppModel model, SharedMenu menu)
    {
        var knowsPlugins = model.Catalog.Items.Count > 0;
        var index = model.Catalog.Index;
        var missing = knowsPlugins ? menu.Missing(index) : new List<string>();
        var panel = new StackPanel { Width = 480 };
        var title = UI.Text(menu.Name.Length == 0 ? Loc.T("Geteiltes Menü", "Shared Menu") : Loc.T($"Geteiltes Menü „{menu.Name}“", $"Shared Menu “{menu.Name}”"), 20, weight: FontWeights.Bold, wrap: true);
        title.MaxHeight = 60;
        panel.Children.Add(title);
        panel.Children.Add(!knowsPlugins ? UI.Caption(Loc.T("Öffne Live, dann siehst du hier, welche Plugins dir fehlen.", "Open Live to see here which plugins you don't have."))
            : missing.Count == 0 ? UI.Text("✓ " + Loc.T("Du hast alles, was darin ist.", "You have everything in it."), 13, Success)
            : UI.Text(missing.Count == 1 ? Loc.T("Eins davon fehlt dir.", "You don't have one of them.") : Loc.T($"{missing.Count} davon fehlen dir.", $"You don't have {missing.Count} of them."), 13, SettingMarks.Warning));

        var list = new StackPanel();
        void Add(Entry e, int indent) => list.Children.Add(Row(e, indent, knowsPlugins && SharedMenu.IsMissing(e, index)));
        foreach (var c in menu.Categories)
        {
            var head = UI.Text((c.IsFavorites ? "★ " : "") + c.Name, 14, weight: FontWeights.SemiBold);
            head.Margin = new Thickness(0, list.Children.Count > 0 ? 12 : 0, 0, 3);
            list.Children.Add(head);
            foreach (var e in c.Entries)
            {
                Add(e, 0);
                foreach (var child in e.Children ?? new()) Add(child, 1);
            }
        }
        panel.Children.Add(new Border
        {
            Margin = new Thickness(0, 14, 0, 12), Height = 320, CornerRadius = new CornerRadius(Theme.Radius(12)), Background = UI.Raised,
            BorderBrush = Theme.Stroke, BorderThickness = new Thickness(1), Padding = new Thickness(14, 10, 8, 10), Child = UI.Scroll(list),
        });
        panel.Children.Add(UI.Caption(Loc.T("Fehlende Plugins bleiben ausgegraut im Menü und gehen, sobald du sie installierst. Dein jetziges Menü wird vorher gesichert.",
            "Missing plugins stay in the menu greyed out and work once you install them. Your current menu is saved first.")));

        Window? w = null;
        void Take(bool replace)
        {
            try { model.Take(menu, replace); }
            catch (Exception e) { UI.Tell(w!, "HYNE ASM", e.Message); return; }
            w!.Close();
            owner.Select(SettingsPage.Library);
        }
        var buttons = new List<UIElement> { UI.Button(Loc.T("Abbrechen", "Cancel"), () => w!.Close()) };
        // One category alone isn't a whole menu.
        if (menu.Categories.Count > 1 || menu.Categories[0].IsFavorites)
            buttons.Add(UI.Button(Loc.T("Mein Menü ersetzen …", "Replace My Menu …"), () =>
            {
                if (UI.Confirm(w!, Loc.T("Dein Menü ersetzen?", "Replace your menu?"),
                        Loc.T("Das aktive Profil bekommt dieses Menü. Dein jetziges wird unter „Gesicherte Versionen“ abgelegt.",
                              "The active profile gets this menu. Your current one is kept under “Saved versions”."), Loc.T("Ersetzen", "Replace"))) Take(true);
            }));
        buttons.Add(UI.Primary(Loc.T("Zu meinem Menü hinzufügen", "Add to My Menu"), () => Take(false)));
        panel.Children.Add(UI.Buttons(buttons.ToArray()));
        w = UI.Dialog(owner, panel);
        w.KeyDown += (_, e) => { if (e.Key == Key.Escape) w.Close(); };
        open = w;
        w.ShowDialog();
        if (open == w) open = null;
    }

    static FrameworkElement Row(Entry e, int indent, bool missing)
    {
        var margin = new Thickness(6 + indent * 18, 2, 6, 2);
        if (e.IsSeparator)
            return e.Title.Length == 0 ? new Border { Height = 1, Background = Theme.Stroke, Margin = new Thickness(margin.Left, 8, 6, 8) }
                : new Border { Child = UI.Text(e.Title, 12, Theme.TextTertiary), Margin = margin };
        var line = new DockPanel { Margin = margin, LastChildFill = true };
        var icon = Theme.Icon(e.IconID, 13, Theme.LabelColor(e.ColorID) is { } color ? Theme.B(color) : Theme.TextSecondary);
        icon.Width = 24;
        DockPanel.SetDock(icon, Dock.Left);
        line.Children.Add(icon);
        if (missing)
        {
            var note = UI.Text(Loc.T("fehlt", "missing"), 12, SettingMarks.Warning);
            DockPanel.SetDock(note, Dock.Right);
            line.Children.Add(note);
        }
        line.Children.Add(UI.Text(e.Title, 13.5, missing ? Theme.TextTertiary : Theme.TextPrimary));
        return line;
    }
}
