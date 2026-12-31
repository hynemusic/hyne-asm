using System;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Threading;
using HyneAsm.Core;

namespace HyneAsm.App;

/// <summary>Starts the app: one instance per user; a second start (e.g. a hyneasm:// link) hands its arguments over.</summary>
static class Program
{
    const string PipeName = "HyneAsm.Commands";

    [STAThread]
    static int Main(string[] args)
    {
        using var single = new Mutex(true, @"Local\HyneAsm.SingleInstance", out var first);
        if (!first) { Forward(args); return 0; }
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        ScrollStyle.Install(app);
        var shell = Shell.Create(app.Dispatcher, args);
        if (shell == null) return 1;
        app.Run();
        shell.Dispose();
        return 0;
    }

    /// <summary>Sends the arguments to the running instance (or asks it to show the introduction).</summary>
    static void Forward(string[] args)
    {
        try
        {
            using var pipe = new NamedPipeClientStream(".", PipeName, PipeDirection.Out);
            pipe.Connect(2000);
            using var writer = new StreamWriter(pipe);
            writer.WriteLine(args.Length > 0 ? args[0] : "--show");
        }
        catch (Exception) { /* the running instance is busy or quitting */ }
    }

    public static void ListenForForwards(Action<string> onMessage, CancellationToken stop) => Task.Run(async () =>
    {
        while (!stop.IsCancellationRequested)
        {
            try
            {
                using var pipe = new NamedPipeServerStream(PipeName, PipeDirection.In, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous);
                await pipe.WaitForConnectionAsync(stop);
                using var reader = new StreamReader(pipe);
                if (await reader.ReadLineAsync(stop) is { } line) onMessage(line);
            }
            catch (OperationCanceledException) { return; }
            catch (Exception) { await Task.Delay(200, CancellationToken.None); }
        }
    });
}

/// <summary>Wires the parts together (the counterpart of the Mac AppDelegate).</summary>
sealed class Shell : IDisposable
{
    readonly Dispatcher ui;
    readonly AppModel model;
    readonly LiveMonitor monitor = new();
    readonly InputHook hook;
    readonly PanelWindow panel;
    readonly QuickSearchWindow quickSearch;
    readonly TrayIcon tray;
    readonly CancellationTokenSource stop = new();
    IntroWindow? intro;
    Settings.SettingsWindow? settings;
    StreamDeckServer streamDeck => model.StreamDeck;

    Shell(Dispatcher ui, AppModel model)
    {
        this.ui = ui;
        this.model = model;
        model.LivePid = () => monitor.LivePid;
        panel = new PanelWindow(model);
        quickSearch = new QuickSearchWindow(model) { OnChooseProjectFolder = () => ShowSettings(SettingID.ProjectFolders) };
        tray = new TrayIcon(model) { OnShowIntroduction = ShowIntro, OnOpenSettings = () => ShowSettings(), OnQuit = () => Application.Current.Shutdown(),
            OnShowUpdate = () => ShowSettings(SettingID.Updates), OnSaveTrack = SaveTrack };
        panel.OnOpenSettings = () => { panel.Hide(); ShowSettings(); };
        tray.OnStreamDeckChanged = on => streamDeck.SetEnabled(on);
        hook = new InputHook(monitor)
        {
            MenuClick = () => model.Config.OpenMenuSettings.Click,
            IsMenuKey = k => model.Config.IsOpenMenuShortcut(k.KeyCode, k.Modifiers),
            OnMenuClick = p => ui.BeginInvoke(() => { quickSearch.Hide(); panel.ShowAt(p); }),
            OnClickOutside = _ => ui.BeginInvoke(() =>
            {
                quickSearch.Hide();
                if (!Native.IsDown(Native.VK_SHIFT)) panel.Hide();   // pinned: Shift keeps the panel open
            }),
            IsOverlayVisible = () => panel.IsVisible || quickSearch.IsVisible,
            IsPointInOverlay = p => panel.Contains(p) || quickSearch.Contains(p),
            MovesTextCursor = () => quickSearch.IsVisible,
            PanelBindings = () => model.Config.PanelKeys,
            OnOverlayKey = key => ui.BeginInvoke(() => { if (quickSearch.IsVisible) quickSearch.Handle(key); else panel.Handle(key); }),
            OnShortcut = Shortcut,
            OnLeftClick = LeftClick,
            // Win+G (the Mac's Cmd+G): group the selected entries in the Library. Mac key code 5 = G, Ctrl flag = Win.
            OnOwnWindowKey = combo =>
            {
                if (settings is not { IsActive: true } s || combo.Modifiers != ModifierSet.Ctrl) return false;
                if (combo.KeyCode == 5) { ui.BeginInvoke(s.GroupSelection); return true; }   // Win+G: group
                if (combo.KeyCode == 6) { ui.BeginInvoke(s.Undo); return true; }             // Win+Z: undo
                return false;
            },
        };
        monitor.Changed += front => ui.BeginInvoke(() =>
        {
            if (!front) { panel.Hide(); quickSearch.Hide(); return; }
            if (model.Config.PluginWindowSettings.XyClick && Native.GetCursorPos(out var p)) PluginWindowOpener.Warm(p);
        });
    }

    public static Shell? Create(Dispatcher ui, string[] args)
    {
        var store = new ConfigStore(ConfigStore.DefaultPath);
        var existed = File.Exists(store.Path);
        LauncherConfig config;
        while (true)
        {
            try { config = store.Load(); break; }
            catch (ConfigUnreadableException e)
            {
                var answer = MessageBox.Show(
                    Loc.T($"Die Einstellungen können gerade nicht gelesen werden (z. B. von OneDrive oder einem Virenscanner gesperrt):\n{e.FilePath}\n\nNochmal versuchen?",
                          $"Your settings can't be read right now (e.g. locked by OneDrive or an antivirus):\n{e.FilePath}\n\nTry again?"),
                    "HYNE ASM", MessageBoxButton.OKCancel, MessageBoxImage.Warning);
                if (answer != MessageBoxResult.OK) return null;
            }
        }
        var model = new AppModel(ui, config, store, existed);
        var shell = new Shell(ui, model);
        shell.Start(args);
        return shell;
    }

    void Start(string[] args)
    {
        WindowsDefaults.RegisterLinkScheme();
        model.Start();
        hook.Start();
        streamDeck.Token = model.Config.StreamDeckToken;
        streamDeck.OnCommand = c => ui.BeginInvoke(() => Perform(c));
        streamDeck.SetEnabled(model.Config.StreamDeckEnabled);
        model.Changed += () => { streamDeck.Token = model.Config.StreamDeckToken; streamDeck.SetEnabled(model.Config.StreamDeckEnabled); };
        model.Updater.Start(() => model.Config.ChecksForUpdates);
        // Once the app is idle: lay out the panel and the quick search off screen, so the first use is instant.
        ui.BeginInvoke(DispatcherPriority.ApplicationIdle, () => { panel.Warm(); quickSearch.Warm(); });
        Program.ListenForForwards(line => ui.BeginInvoke(() => Handle(line)), stop.Token);
        if (Onboarding.ShowOnLaunch(model.ConfigExistedAtLaunch, model.Config.OnboardingDone)) ShowIntro();
        else if (!args.Contains("--background"))
            tray.Notify("HYNE ASM", Loc.T("Läuft im Infobereich.", "Running in the notification area.") +
                (model.Config.OpenMenuSettings.Summary(Settings.Keys.Describe) is { } ways ? Loc.T(" Dein Menü in Live: ", " Your menu in Live: ") + ways : ""));
        foreach (var a in args.Where(a => !a.StartsWith("--"))) Handle(a);
    }

    void Handle(string message)
    {
        if (message == "--show") { ShowSettings(); return; }
        if (RemoteCommand.TryParse(message) is { } command) Perform(command);
    }

    /// <summary>Opens the settings, or brings them to the front; with a setting, on its page.</summary>
    public void ShowSettings(SettingID? setting = null)
    {
        if (settings == null)
        {
            settings = new Settings.SettingsWindow(model);
            settings.Closed += (_, _) => settings = null;
            settings.Show();
        }
        settings.Activate();
        if (setting is { } id) settings.Go(id);
    }

    /// <summary>Tray menu: the track selected in Live as a new template.</summary>
    async void SaveTrack()
    {
        if (await model.ReadSelectedTrack() is not { } reading) return;
        ShowSettings();
        settings!.NewTemplate(reading);
    }

    void ShowIntro()
    {
        if (intro != null) { intro.Activate(); return; }
        intro = new IntroWindow(model);
        intro.Closed += (_, _) => intro = null;
        intro.Show();
        intro.Activate();
    }

    /// <summary>A key pressed in Live (Mac-format combo). Runs on the hook thread: decide quickly, work later.</summary>
    bool Shortcut(KeyCombo combo)
    {
        if (monitor.LivePid is not { } pid) return false;
        if (model.Config.IsOpenMenuShortcut(combo.KeyCode, combo.Modifiers))
        {
            ui.BeginInvoke(() =>
            {
                quickSearch.Hide();
                if (panel.IsVisible) panel.Hide(); else if (Native.GetCursorPos(out var p)) panel.ShowAt(p);
            });
            return true;
        }
        var matcher = new ShortcutMatcher(model.Config.Shortcuts);
        switch (matcher.Match(combo.KeyCode, combo.Modifiers))
        {
            case CloseShortcutAction.CloseFocused:
                return WindowCloser.CloseFocused(pid);
            case CloseShortcutAction.CloseAll:
                ui.BeginInvoke(() => WindowCloser.CloseAll(pid));
                return true;
            case CloseShortcutAction.QuickSearch:
                ui.BeginInvoke(() => { panel.Hide(); quickSearch.Toggle(); });
                return true;
            case CloseShortcutAction.NextProfile:
                ui.BeginInvoke(() =>
                {
                    panel.Hide();
                    model.Config.SwitchToNextProfile();
                    model.ConfigChanged();
                    model.Hud.Show(Loc.T("Profil: ", "Profile: ") + model.Config.ActiveProfile.Name);
                });
                return true;
        }
        if (model.Config.IsSearchProjectsShortcut(combo.KeyCode, combo.Modifiers))
        {
            ui.BeginInvoke(() => { panel.Hide(); quickSearch.Toggle(QuickSearchMode.Projects); });
            return true;
        }
        if (model.Config.IsOpenPluginWindowsShortcut(combo.KeyCode, combo.Modifiers))
        {
            OpenPluginWindows(pid);
            return true;
        }
        if (ShortcutMatcher.ItemShortcutFor(combo.KeyCode, combo.Modifiers, model.Config.ItemShortcuts) is not { } item) return false;
        ui.BeginInvoke(() => { panel.Hide(); quickSearch.Hide(); model.Insert(item); });
        return true;
    }

    void OpenPluginWindows(uint pid)
    {
        ui.BeginInvoke(() => { panel.Hide(); quickSearch.Hide(); });
        Task.Run(() =>
        {
            var outcome = PluginWindowOpener.OpenAll(pid);
            ui.BeginInvoke(() =>
            {
                if (outcome == PluginWindowOpener.Outcome.NoDeviceView)
                    model.Hud.Show(Loc.T("Geräteansicht von Live einblenden (Umschalt+Tab)", "Show Live's device view (Shift+Tab)"));
                else if (outcome == PluginWindowOpener.Outcome.NoPlugins)
                    model.Hud.Show(Loc.T("Keine Plugins auf dieser Spur", "No plugins on this track"));
            });
        });
    }

    /// <summary>Which devices are selected in Live (Live doesn't report it, so the clicks are followed).</summary>
    readonly DeviceSelectionTracker deviceSelection = new();

    /// <summary>A plain click in a plugin's X-Y field opens its window (all selected plugins' when it is one of them)
    /// and never reaches Live, so the X-Y dot stays put. Every other click passes through and updates the selection.
    /// Runs on the hook thread: one quick UI Automation lookup, the pressing happens later.</summary>
    bool LeftClick(Native.POINT point, bool shift)
    {
        if (!model.Config.PluginWindowSettings.XyClick || monitor.LivePid is not { } pid) return false;
        var hit = PluginWindowOpener.ElementAt(point);
        if (!shift && hit != null && PluginWindowPlanner.XyButton(hit.Id) is { } wrench &&
            PluginWindowPlanner.DevicePath(hit.Id) is { } device)
        {
            var devices = deviceSelection.DevicesForClickOn(device);
            Task.Run(() =>
            {
                if (devices.Count > 1) PluginWindowOpener.Toggle(devices, pid);
                else PluginWindowOpener.Toggle(hit.Element, wrench);
            });
            return true;
        }
        deviceSelection.Click(hit?.Id, shift);
        return false;
    }

    /// <summary>Runs a command from outside the app (hyneasm:// link or Stream Deck).</summary>
    void Perform(RemoteCommand command)
    {
        switch (command.Kind)
        {
            case RemoteCommandKind.Insert:
                if (RemoteTarget.Row(command.Name ?? "", model.Config, model.SearchIndex) is { } row) model.Insert(row);
                else model.Hud.Show(Loc.T($"„{command.Name}“ nicht gefunden", $"“{command.Name}” not found"));
                break;
            case RemoteCommandKind.Action when command.Action != null:
                model.Run(command.Action, "action|" + command.Action.Title.ToLowerInvariant());
                break;
            case RemoteCommandKind.QuickSearch:
                panel.Hide();
                quickSearch.Open();
                break;
            case RemoteCommandKind.Panel:
                quickSearch.Hide();
                Native.GetCursorPos(out var p);
                panel.ShowAt(p);
                break;
            case RemoteCommandKind.Profile:
                var profile = model.Config.Profiles.FirstOrDefault(x => string.Equals(x.Name, command.Name, StringComparison.CurrentCultureIgnoreCase));
                if (profile == null) { model.Hud.Show(Loc.T($"Profil „{command.Name}“ nicht gefunden", $"Profile “{command.Name}” not found")); break; }
                model.Config.SwitchProfile(profile.Id);
                model.ConfigChanged();
                model.Hud.Show(Loc.T("Profil: ", "Profile: ") + profile.Name);
                break;
            case RemoteCommandKind.NextProfile:
                model.Config.SwitchToNextProfile();
                model.ConfigChanged();
                model.Hud.Show(Loc.T("Profil: ", "Profile: ") + model.Config.ActiveProfile.Name);
                break;
            case RemoteCommandKind.ClosePluginWindows:
                if (monitor.LivePid is { } pid) WindowCloser.CloseAll(pid);
                break;
            case RemoteCommandKind.SharedMenu:
                try { MenuLink.Read(command.Name ?? ""); }
                catch (NotAMenuLinkException e) { model.Hud.Show(e.Message, 4); break; }
                ShowSettings();
                Settings.SharedMenuDialog.Open(settings!, model, command.Name!);
                break;
        }
    }

    public void Dispose()
    {
        stop.Cancel();
        hook.Dispose();
        monitor.Dispose();
        streamDeck.SetEnabled(false);
        tray.Dispose();
        model.Client.Dispose();
    }
}
