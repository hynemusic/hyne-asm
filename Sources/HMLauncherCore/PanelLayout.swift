/// Where the panel's rows sit once separator lines break them up. Separators take no pad: a page still holds its
/// `rows` × `columns` entries, a line only adds a little height.
/// - Grid: a line runs across the page, the next pads start on a new row below it.
/// - List: a line sits in its column, between the entries above and below.
/// A line never ends a full page (or column): it moves to the next one, with the entries it heads.
public struct PanelLayout: Equatable, Sendable {
    public struct Cell: Equatable, Sendable {
        public let page: Int
        public let column: Int
        /// Entries (list) or pad rows (grid) above this one on its page.
        public let row: Int
        /// Separator lines above this one on its page.
        public let lines: Int
        public let isSeparator: Bool
        /// Counts the page's entries from 0 (keys 1–9); nil for a separator.
        public let slot: Int?
    }

    public let page: PanelPage
    /// One per row given.
    public let cells: [Cell]
    public let pageCount: Int

    public init(separators: [Bool], page: PanelPage) {
        self.page = page
        var cells: [Cell] = []
        var p = 0, column = 0, row = 0, lines = 0, slot = 0
        func add(_ separator: Bool) {
            cells.append(Cell(page: p, column: separator && !page.columnMajor ? 0 : column, row: row, lines: lines,
                              isSeparator: separator, slot: separator ? nil : slot))
        }
        func nextPage() { p += 1; column = 0; row = 0; lines = 0; slot = 0 }
        for separator in separators {
            if page.columnMajor {
                // As many lines as entries at most, so a run of lines can't grow the panel without end.
                if row == page.rows || (separator && lines == page.rows) {
                    if column + 1 == page.columns { nextPage() } else { column += 1; row = 0; lines = 0 }
                }
                add(separator)
                if separator { lines += 1 } else { row += 1; slot += 1 }
            } else {
                if separator, column > 0 { column = 0; row += 1 }
                if row == page.rows || (separator && lines == page.rows) { nextPage() }
                add(separator)
                if separator { lines += 1; continue }
                slot += 1
                column += 1
                if column == page.columns { column = 0; row += 1 }
            }
        }
        self.cells = cells
        pageCount = max(1, (cells.last?.page ?? 0) + 1)
    }

    /// The row index of a page's nth entry (0-based), for the digit keys.
    public func row(slot: Int, page: Int) -> Int? { cells.firstIndex { $0.page == page && $0.slot == slot } }

    /// Top edge of a row on its page.
    public func top(_ index: Int, itemHeight: Double, lineHeight: Double, spacing: Double) -> Double {
        let c = cells[index]
        return Double(c.row) * (itemHeight + spacing) + Double(c.lines) * (lineHeight + spacing)
    }

    /// Height of one page: its full rows (empty slots included) and the lines on it.
    public func height(ofPage p: Int, itemHeight: Double, lineHeight: Double, spacing: Double) -> Double {
        var tallest = Double(page.rows) * (itemHeight + spacing)
        for (i, c) in cells.enumerated() where c.page == p {
            if page.columnMajor {
                tallest = max(tallest, top(i, itemHeight: itemHeight, lineHeight: lineHeight, spacing: spacing) + (c.isSeparator ? lineHeight : itemHeight) + spacing)
            } else {
                tallest = max(tallest, Double(page.rows) * (itemHeight + spacing) + Double(c.lines + (c.isSeparator ? 1 : 0)) * (lineHeight + spacing))
            }
        }
        return tallest - spacing
    }

    /// Height of the tallest page.
    public func height(itemHeight: Double, lineHeight: Double, spacing: Double) -> Double {
        (0..<pageCount).map { height(ofPage: $0, itemHeight: itemHeight, lineHeight: lineHeight, spacing: spacing) }.max() ?? 0
    }
}
