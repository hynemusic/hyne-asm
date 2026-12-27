namespace HyneAsm.Core;

/// <summary>Where the panel's rows sit once separator lines break them up. Separators take no pad: a page still holds its
/// rows × columns entries, a line only adds a little height.
/// <para>Grid: a line runs across the page, the next pads start on a new row below it.</para>
/// <para>List: a line sits in its column, between the entries above and below.</para>
/// A line never ends a full page (or column): it moves to the next one, with the entries it heads.</summary>
public sealed class PanelLayout
{
    /// <summary><paramref name="Row"/>: entries (list) or pad rows (grid) above this one on its page.
    /// <paramref name="Lines"/>: separator lines above it on its page. <paramref name="Slot"/>: counts the page's entries
    /// from 0 (keys 1–9); null for a separator.</summary>
    public readonly record struct Cell(int Page, int Column, int Row, int Lines, bool IsSeparator, int? Slot);

    public PanelPage Page { get; }
    /// <summary>One per row given.</summary>
    public IReadOnlyList<Cell> Cells { get; }
    public int PageCount { get; }

    public PanelLayout(IEnumerable<bool> separators, PanelPage page)
    {
        Page = page;
        var cells = new List<Cell>();
        int p = 0, column = 0, row = 0, lines = 0, slot = 0;
        void Add(bool separator) =>
            cells.Add(new Cell(p, separator && !page.ColumnMajor ? 0 : column, row, lines, separator, separator ? null : slot));
        void NextPage() { p++; column = 0; row = 0; lines = 0; slot = 0; }
        foreach (var separator in separators)
        {
            if (page.ColumnMajor)
            {
                // As many lines as entries at most, so a run of lines can't grow the panel without end.
                if (row == page.Rows || (separator && lines == page.Rows))
                {
                    if (column + 1 == page.Columns) NextPage();
                    else { column++; row = 0; lines = 0; }
                }
                Add(separator);
                if (separator) lines++;
                else { row++; slot++; }
            }
            else
            {
                if (separator && column > 0) { column = 0; row++; }
                if (row == page.Rows || (separator && lines == page.Rows)) NextPage();
                Add(separator);
                if (separator) { lines++; continue; }
                slot++;
                column++;
                if (column == page.Columns) { column = 0; row++; }
            }
        }
        Cells = cells;
        PageCount = cells.Count == 0 ? 1 : cells[^1].Page + 1;
    }

    /// <summary>The row index of a page's nth entry (0-based), for the digit keys.</summary>
    public int? RowOfSlot(int slot, int page)
    {
        for (var i = 0; i < Cells.Count; i++) if (Cells[i].Page == page && Cells[i].Slot == slot) return i;
        return null;
    }

    /// <summary>Top edge of a row on its page.</summary>
    public double Top(int index, double itemHeight, double lineHeight, double spacing) =>
        Cells[index].Row * (itemHeight + spacing) + Cells[index].Lines * (lineHeight + spacing);

    /// <summary>Height of one page: its full rows (empty slots included) and the lines on it.</summary>
    public double Height(int page, double itemHeight, double lineHeight, double spacing)
    {
        var tallest = Page.Rows * (itemHeight + spacing);
        for (var i = 0; i < Cells.Count; i++)
        {
            var c = Cells[i];
            if (c.Page != page) continue;
            tallest = Math.Max(tallest, Page.ColumnMajor
                ? Top(i, itemHeight, lineHeight, spacing) + (c.IsSeparator ? lineHeight : itemHeight) + spacing
                : Page.Rows * (itemHeight + spacing) + (c.Lines + (c.IsSeparator ? 1 : 0)) * (lineHeight + spacing));
        }
        return tallest - spacing;
    }

    /// <summary>Height of the tallest page.</summary>
    public double Height(double itemHeight, double lineHeight, double spacing) =>
        Enumerable.Range(0, PageCount).Max(p => Height(p, itemHeight, lineHeight, spacing));
}
