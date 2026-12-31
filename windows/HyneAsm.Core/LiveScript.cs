namespace HyneAsm.Core;

public enum ScriptState { Missing, Outdated, Installed }

/// <summary>The Live script ASMbridge inside a User Library ("Remote Scripts\ASMbridge"). <c>files</c> are the app's own
/// copy: file name → contents.</summary>
public static class LiveScript
{
    public const string Name = "ASMbridge";

    /// <summary>The version of the script that comes with this app.</summary>
    public const int Version = 10;
    /// <summary>Live still runs an older script than this app's: after an update until Live is restarted. Null = not known yet.</summary>
    public static bool IsOutdated(string? running) => running != null && (int.TryParse(running, out var v) ? v : 0) < Version;

    public static string ScriptsFolder(string library) => Path.Combine(library, "Remote Scripts");
    public static string Folder(string library) => Path.Combine(ScriptsFolder(library), Name);

    /// <summary>Compares the installed files with the app's own. Extra files, like Python's caches, don't matter.</summary>
    public static ScriptState State(IReadOnlyDictionary<string, byte[]> files, string library)
    {
        var target = Folder(library);
        if (!File.Exists(Path.Combine(target, "__init__.py"))) return ScriptState.Missing;
        try
        {
            foreach (var (name, data) in files)
            {
                var file = Path.Combine(target, name);
                if (!File.Exists(file) || !data.AsSpan().SequenceEqual(File.ReadAllBytes(file))) return ScriptState.Outdated;
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return ScriptState.Outdated; }
        return ScriptState.Installed;
    }

    /// <summary>Puts a fresh copy into "&lt;folder&gt;\Manual Install", for copying it into Live by hand.</summary>
    public static string Export(IReadOnlyDictionary<string, byte[]> files, string folder)
    {
        if (files.Count == 0) throw new FileNotFoundException("ASMbridge is missing from the app");
        var copy = Path.Combine(folder, "Manual Install", Name);
        if (Directory.Exists(copy)) Directory.Delete(copy, recursive: true);
        Directory.CreateDirectory(copy);
        foreach (var (name, data) in files) File.WriteAllBytes(Path.Combine(copy, name), data);
        return copy;
    }

    /// <summary>Copies the script into the library, replacing an older copy.</summary>
    public static void Install(IReadOnlyDictionary<string, byte[]> files, string library)
    {
        if (files.Count == 0) throw new FileNotFoundException("ASMbridge is missing from the app");
        // Live's default folder may not exist yet. Any other one was chosen in Live, so it has to be there.
        if (library != PresetImport.UserLibraryPath && !Directory.Exists(library))
            throw new DirectoryNotFoundException(Loc.T(
                $"Live's User Library wurde nicht gefunden: {library}\nLiegt sie auf einem externen Laufwerk? Schließ es an und versuch es noch einmal.",
                $"Live's User Library wasn't found: {library}\nIs it on an external drive? Connect it and try again."));
        var target = Folder(library);
        if (Directory.Exists(target)) Directory.Delete(target, recursive: true);
        Directory.CreateDirectory(target);
        foreach (var (name, data) in files) File.WriteAllBytes(Path.Combine(target, name), data);
        // The name before the rename: removed so Live lists only one.
        var legacy = Path.Combine(ScriptsFolder(library), "HMLauncherBridge");
        try { if (Directory.Exists(legacy)) Directory.Delete(legacy, recursive: true); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
