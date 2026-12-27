namespace HyneAsm.Core;

/// <summary>The typed text of the panel filter and the quick search, edited the way a text field is:
/// Ctrl/Cmd+A selects everything (the next character replaces it, Backspace clears it), a word delete drops the word
/// before the cursor, a line delete everything before it. The cursor counts Characters (text elements) from the start,
/// never UTF-16 units.</summary>
public sealed class TextInput
{
    public string Text { get; private set; } = "";
    public int Cursor { get; private set; }
    /// <summary>Select-all was pressed: the whole text is selected.</summary>
    public bool IsAllSelected { get; private set; }

    public TextInput(string text = "") { Text = text; Cursor = Core.Text.Count(text); }

    public bool IsEmpty => Text.Length == 0;

    List<string> Chars => Core.Text.Characters(Text).ToList();
    int Count => Core.Text.Count(Text);

    /// <summary>Applies an editing key. Returns false for keys that don't edit text or move in it (up, down, insert, close).</summary>
    public bool Apply(PanelKey key)
    {
        switch (key.Kind)
        {
            case PanelKeyKind.Character: Type(key.Character); break;
            case PanelKeyKind.Digit: Type(key.Digit.ToString(System.Globalization.CultureInfo.InvariantCulture)); break;
            case PanelKeyKind.Backspace: DeleteOrClear(Cursor - 1, Cursor); break;
            case PanelKeyKind.DeleteForward: DeleteOrClear(Cursor, Cursor + 1); break;
            case PanelKeyKind.DeleteWord: DeleteOrClear(WordStart(), Cursor); break;
            case PanelKeyKind.DeleteToStart: DeleteOrClear(0, Cursor); break;
            case PanelKeyKind.SelectAll:
                IsAllSelected = Text.Length > 0;
                Cursor = Count;
                return true;
            // With everything selected, left and right go to the ends of the selection.
            case PanelKeyKind.Left: Cursor = IsAllSelected ? 0 : Math.Max(Cursor - 1, 0); break;
            case PanelKeyKind.Right: Cursor = IsAllSelected ? Count : Math.Min(Cursor + 1, Count); break;
            case PanelKeyKind.WordLeft: Cursor = IsAllSelected ? 0 : WordStart(); break;
            case PanelKeyKind.WordRight: Cursor = IsAllSelected ? Count : WordEnd(); break;
            case PanelKeyKind.Home: Cursor = 0; break;
            case PanelKeyKind.End: Cursor = Count; break;
            default:
                return false;
        }
        IsAllSelected = false;
        return true;
    }

    /// <summary>Any other key (arrows, tabs) ends the selection, like clicking into a text field.</summary>
    public void Deselect() => IsAllSelected = false;

    /// <summary>A click into the text; positions outside it go to its ends.</summary>
    public void PlaceCursor(int position)
    {
        IsAllSelected = false;
        Cursor = Math.Clamp(position, 0, Count);
    }

    void Clear() { Text = ""; Cursor = 0; }

    void Type(string s)
    {
        if (IsAllSelected) Clear();
        var chars = Chars;
        var head = string.Concat(chars.Take(Cursor)) + s;
        Text = head + string.Concat(chars.Skip(Cursor));
        Cursor = Core.Text.Count(head);   // an accent can join the character before it
    }

    void DeleteOrClear(int from, int to)
    {
        if (IsAllSelected) { Clear(); return; }
        var chars = Chars;
        int a = Math.Max(from, 0), b = Math.Min(to, chars.Count);
        if (a >= b) return;
        Text = string.Concat(chars.Take(a)) + string.Concat(chars.Skip(b));
        Cursor = a;
    }

    /// <summary>Before the cursor: spaces, then the word in front of them ("pro q |" → "pro |q ").</summary>
    int WordStart()
    {
        var chars = Chars;
        var i = Cursor;
        while (i > 0 && Core.Text.IsWhitespace(chars[i - 1])) i--;
        while (i > 0 && !Core.Text.IsWhitespace(chars[i - 1])) i--;
        return i;
    }

    /// <summary>After the cursor: spaces, then to the end of the next word.</summary>
    int WordEnd()
    {
        var chars = Chars;
        var i = Cursor;
        while (i < chars.Count && Core.Text.IsWhitespace(chars[i])) i++;
        while (i < chars.Count && !Core.Text.IsWhitespace(chars[i])) i++;
        return i;
    }
}
