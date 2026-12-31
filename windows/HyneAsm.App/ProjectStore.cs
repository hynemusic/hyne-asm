using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Threading;
using HyneAsm.Core;
using HyneAsm.Core.Json;

namespace HyneAsm.App;

/// <summary>The sets in the user's project folders: read in the background, the last list is kept on disk so it is there at once.</summary>
sealed class ProjectStore
{
    sealed record Stored(List<string> Folders, List<LiveSet> Sets);

    readonly Dispatcher ui;
    readonly string path = Path.Combine(Path.GetDirectoryName(ConfigStore.DefaultPath)!, "projects-cache.json");
    List<string> folders = new();
    /// <summary>Counts the readings; only the newest one may change the list.</summary>
    int reading;

    public ProjectIndex Index { get; private set; } = new();
    /// <summary>Folders that couldn't be read last time (drive not connected).</summary>
    public IReadOnlyList<string> Unreachable { get; private set; } = Array.Empty<string>();
    public bool IsReading { get; private set; }
    /// <summary>Raised on the UI thread.</summary>
    public event Action? Changed;

    public ProjectStore(Dispatcher ui) { this.ui = ui; }

    public void Use(IReadOnlyList<string> folders)
    {
        if (folders.SequenceEqual(this.folders)) return;
        this.folders = folders.ToList();
        Read();
    }

    /// <summary>Reads the folders again, unless that is happening already.</summary>
    public void Refresh() { if (!IsReading) Read(); }

    void Read()
    {
        var mine = ++reading;
        var from = folders;
        var isFirst = Index.Sets.Count == 0;
        if (from.Count == 0)
        {
            Index = new(); Unreachable = Array.Empty<string>(); IsReading = false;
            try { File.Delete(path); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
            Changed?.Invoke();
            return;
        }
        IsReading = true;
        Task.Run(() =>
        {
            if (isFirst && Last(from) is { } last) ui.BeginInvoke(() => Show(last, null, mine));
            var (sets, unreachable) = Projects.Scan(from);
            var index = new ProjectIndex(sets);
            ui.BeginInvoke(() =>
            {
                if (Show(index, unreachable, mine)) Task.Run(() => Save(from, index));
            });
        });
    }

    /// <summary><paramref name="unreachable"/> null: the list from the disk, the folders are still being read.</summary>
    bool Show(ProjectIndex index, IReadOnlyList<string>? unreachable, int mine)
    {
        if (mine != reading) return false;
        Index = index;
        if (unreachable != null) { Unreachable = unreachable; IsReading = false; }
        Changed?.Invoke();
        return true;
    }

    ProjectIndex? Last(List<string> from)
    {
        try
        {
            if (!File.Exists(path)) return null;
            var stored = SwiftJson.Deserialize<Stored>(File.ReadAllText(path));
            return stored.Folders.SequenceEqual(from) ? new ProjectIndex(stored.Sets) : null;
        }
        catch (Exception) { return null; }   // damaged or from another version: the folders are read anyway
    }

    void Save(List<string> from, ProjectIndex index)
    {
        try { File.WriteAllText(path, SwiftJson.Serialize(new Stored(from, index.Sets.ToList()), pretty: false)); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
