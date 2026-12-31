using System;
using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Threading;
using HyneAsm.Core;

namespace HyneAsm.App;

enum UpdateState { Idle, Checking, UpToDate, Downloading, Installing, Failed }

/// <summary>Looks for a newer version on GitHub and installs it with its own setup. Used on the UI thread only.</summary>
sealed class Updater
{
    public const string Releases = "https://github.com/hynemusic/hyne-asm/releases";
    public static readonly string Version = typeof(Updater).Assembly.GetName().Version?.ToString(3) ?? "";
    /// <summary>Holds the downloaded setup; emptied at the next start.</summary>
    static readonly string Folder = Path.Combine(Path.GetTempPath(), "HYNE ASM Update");

    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromHours(24) };
    static readonly HttpClient http = MakeClient();

    public UpdateState State { get; private set; }
    public AppUpdate? Update { get; private set; }
    /// <summary>0…100 while downloading.</summary>
    public int Percent { get; private set; }
    public string Problem { get; private set; } = "";
    public bool IsBusy => State is UpdateState.Checking or UpdateState.Downloading or UpdateState.Installing;
    public event Action? Changed;

    static HttpClient MakeClient()
    {
        var c = new HttpClient { Timeout = Timeout.InfiniteTimeSpan };
        c.DefaultRequestHeaders.UserAgent.ParseAdd("HYNE-ASM");
        return c;
    }

    void Set(UpdateState state) { State = state; Changed?.Invoke(); }

    /// <summary>Now and then once a day, as long as <paramref name="allowed"/> says so.</summary>
    public void Start(Func<bool> allowed)
    {
        try { if (Directory.Exists(Folder)) Directory.Delete(Folder, true); } catch (Exception) { /* the setup may still be closing */ }
#if !DEBUG
        void Look() { if (allowed() && !IsBusy) _ = Check(byHand: false); }
        timer.Tick += (_, _) => Look();
        timer.Start();
        Look();
#endif
    }

    /// <summary>A check nobody asked for stays silent when it fails.</summary>
    public async Task Check(bool byHand)
    {
        if (IsBusy) return;
        Set(UpdateState.Checking);
        try
        {
            using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(20));
            Update = Updates.Newest(await http.GetStringAsync(Updates.List, limit.Token), UpdatePlatform.Windows, Version);
            Set(Update == null ? UpdateState.UpToDate : UpdateState.Idle);
        }
        catch (Exception)
        {
            Problem = Loc.T("GitHub ist gerade nicht erreichbar. Versuch es später noch einmal.", "GitHub can't be reached right now. Try again later.");
            Set(byHand ? UpdateState.Failed : UpdateState.Idle);
        }
    }

    /// <summary>Downloads the setup, checks it, starts it silently and quits. The setup starts the new version.</summary>
    public async Task Install()
    {
        if (Update is not { } update || IsBusy) return;
        Percent = 0;
        Set(UpdateState.Downloading);
        string file;
        try { file = await Download(update); }
        catch (Exception)
        {
            Fail(Loc.T("Das Laden hat nicht geklappt. Prüf deine Internetverbindung und versuch es noch einmal.", "The download didn't work. Check your internet connection and try again."));
            return;
        }
        Set(UpdateState.Installing);
        try
        {
            // Kept open (others may only read), so what was checked is what gets started.
            using var checkedFile = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read);
            if (await Task.Run(() => Updates.Sha256(checkedFile)) != update.Sha256)
            {
                Fail(Loc.T("Die geladene Datei ist nicht in Ordnung. Es wurde nichts verändert.", "The downloaded file isn't right. Nothing was changed."));
                return;
            }
            using var setup = Process.Start(new ProcessStartInfo(file, "/SILENT /SUPPRESSMSGBOXES /NORESTART") { UseShellExecute = false });
        }
        catch (Exception)
        {
            Fail(Loc.T("Windows hat das Setup nicht gestartet. Lade die neue Version von der Download-Seite.", "Windows didn't start the setup. Get the new version from the download page."));
            return;
        }
        Application.Current.Shutdown();
    }

    void Fail(string text) { Problem = text; Set(UpdateState.Failed); }

    async Task<string> Download(AppUpdate update)
    {
        Directory.CreateDirectory(Folder);
        var file = Path.Combine(Folder, update.FileName);
        using var response = await http.GetAsync(update.Download, HttpCompletionOption.ResponseHeadersRead);
        response.EnsureSuccessStatusCode();
        await using var from = await response.Content.ReadAsStreamAsync();
        await using var to = new FileStream(file, FileMode.Create, FileAccess.Write, FileShare.None);
        var buffer = new byte[81920];
        long done = 0;
        while (true)
        {
            using var stalled = new CancellationTokenSource(TimeSpan.FromSeconds(30));
            var n = await from.ReadAsync(buffer, stalled.Token);
            if (n == 0) return file;
            await to.WriteAsync(buffer.AsMemory(0, n));
            done += n;
            var percent = (int)Math.Min(100, done * 100 / Math.Max(1, update.Size));
            if (percent == Percent) continue;
            Percent = percent;
            Changed?.Invoke();
        }
    }
}
