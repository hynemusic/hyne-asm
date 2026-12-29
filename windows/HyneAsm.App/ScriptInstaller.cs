using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using HyneAsm.Core;

namespace HyneAsm.App;

/// <summary>Puts the Live script ASMbridge (embedded in the exe) into the User Library Live uses.</summary>
static class ScriptInstaller
{
    /// <summary>The User Library of the Live used last, wherever the user keeps it.</summary>
    public static string UserLibrary => LibraryLocations.UserLibrary(null);

    public static string ScriptsFolder => LiveScript.ScriptsFolder(UserLibrary);
    public static string Target => LiveScript.Folder(UserLibrary);
    public static ScriptState State => LiveScript.State(Files.Value, UserLibrary);
    public static bool IsInstalled => State == ScriptState.Installed;

    static readonly Lazy<Dictionary<string, byte[]>> Files = new(() =>
    {
        const string prefix = "ASMbridge/";
        var assembly = Assembly.GetExecutingAssembly();
        return assembly.GetManifestResourceNames().Where(n => n.StartsWith(prefix, StringComparison.Ordinal)).ToDictionary(n => n[prefix.Length..], n =>
        {
            using var stream = assembly.GetManifestResourceStream(n)!;
            using var copy = new MemoryStream();
            stream.CopyTo(copy);
            return copy.ToArray();
        });
    });

    /// <summary>A copy of the script to put into Live by hand, in the app's own settings folder.</summary>
    public static string ExportCopy() => LiveScript.Export(Files.Value, Path.GetDirectoryName(ConfigStore.DefaultPath)!);

    /// <summary>Shows that copy in the Explorer.</summary>
    public static void ShowCopy() => Explorer("/select,\"" + ExportCopy() + "\"");

    /// <summary>Opens "Remote Scripts", where the copy belongs. Creates it if only that folder is missing; without a library,
    /// opens the closest one.</summary>
    public static void OpenScriptsFolder()
    {
        if (Directory.Exists(UserLibrary)) Directory.CreateDirectory(ScriptsFolder);
        OpenClosest(ScriptsFolder);
    }

    /// <summary>The folder, or the closest one that exists.</summary>
    public static void OpenClosest(string? folder)
    {
        while (folder != null && !Directory.Exists(folder)) folder = Path.GetDirectoryName(folder);
        if (folder != null) Explorer("\"" + folder + "\"");
    }

    static void Explorer(string arguments) => Process.Start(new ProcessStartInfo("explorer.exe", arguments) { UseShellExecute = true });

    public static void Install()
    {
        var library = UserLibrary;
        LiveScript.Install(Files.Value, library);
        // The first Windows test build put the script one folder too high (…\Ableton\Remote Scripts); remove that copy.
        var misplaced = Path.GetDirectoryName(library) is { } parent ? LiveScript.Folder(parent) : null;
        try { if (misplaced != null && Directory.Exists(misplaced)) Directory.Delete(misplaced, recursive: true); }
        catch (Exception) { }
    }
}
