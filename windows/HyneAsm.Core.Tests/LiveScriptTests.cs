namespace HyneAsm.Core.Tests;

[Collection(LocCollection.Name)]
public class LiveScriptTests
{
    static Dictionary<string, byte[]> Files(byte content) => new() { ["__init__.py"] = new[] { content }, ["server.py"] = new byte[] { 9 } };

    [Fact]
    public void Installs_updates_and_reports_its_state()
    {
        var library = Path.Combine(Path.GetTempPath(), Guid.NewGuid().ToString());
        try
        {
            var legacy = Path.Combine(library, "Remote Scripts", "HMLauncherBridge");
            var other = Path.Combine(library, "Remote Scripts", "Someone");
            Directory.CreateDirectory(legacy);
            Directory.CreateDirectory(other);
            Assert.Equal(ScriptState.Missing, LiveScript.State(Files(1), library));
            LiveScript.Install(Files(1), library);
            Assert.Equal(ScriptState.Installed, LiveScript.State(Files(1), library));
            Assert.False(Directory.Exists(legacy));
            Assert.True(Directory.Exists(other));
            Directory.CreateDirectory(Path.Combine(LiveScript.Folder(library), "__pycache__"));   // written by Live
            Assert.Equal(ScriptState.Installed, LiveScript.State(Files(1), library));
            Assert.Equal(ScriptState.Outdated, LiveScript.State(Files(2), library));
            LiveScript.Install(Files(2), library);
            Assert.Equal(ScriptState.Installed, LiveScript.State(Files(2), library));

            var copy = LiveScript.Export(Files(1), library);
            File.WriteAllText(Path.Combine(copy, "old.py"), "");
            Assert.Equal(copy, LiveScript.Export(Files(2), library));
            Assert.Equal(new[] { "__init__.py", "server.py" }, Directory.GetFiles(copy).Select(Path.GetFileName).Order());
        }
        finally { if (Directory.Exists(library)) Directory.Delete(library, recursive: true); }
    }

    /// <summary>A library on a drive that isn't connected: say so instead of installing where Live doesn't look.</summary>
    [Fact]
    public void A_missing_library_is_an_error()
    {
        var gone = Path.Combine(Path.GetTempPath(), Guid.NewGuid().ToString(), "User Library");
        var error = Assert.Throws<DirectoryNotFoundException>(() => LiveScript.Install(Files(1), gone));
        Assert.Contains(gone, error.Message);
        Assert.False(Directory.Exists(gone));
    }
}
