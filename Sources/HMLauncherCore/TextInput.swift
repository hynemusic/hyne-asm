import Foundation

/// The typed text of the panel filter and the quick search, edited the way a macOS text field is:
/// ⌘A selects everything (the next character replaces it, ⌫ clears it), ⌥⌫ deletes the word before the cursor,
/// ⌘⌫ deletes to the start. The cursor counts characters (as the user sees them) from the start.
public struct TextInput: Equatable, Sendable {
    public private(set) var text = ""
    public private(set) var cursor = 0
    /// ⌘A was pressed: the whole text is selected.
    public private(set) var isAllSelected = false

    public init(_ text: String = "") { self.text = text; cursor = text.count }

    public var isEmpty: Bool { text.isEmpty }

    /// Applies an editing key. Returns false for keys that don't edit text or move in it (up, down, insert, close).
    public mutating func apply(_ key: PanelKey) -> Bool {
        switch key {
        case .character(let c): type(String(c))
        case .digit(let d): type(String(d))
        case .backspace:
            if isAllSelected { clear() } else { delete(from: cursor - 1, to: cursor) }
        case .deleteForward:
            if isAllSelected { clear() } else { delete(from: cursor, to: cursor + 1) }
        case .deleteWord:
            if isAllSelected { clear() } else { delete(from: wordStart, to: cursor) }
        case .deleteToStart:
            if isAllSelected { clear() } else { delete(from: 0, to: cursor) }
        case .selectAll:
            isAllSelected = !text.isEmpty
            cursor = text.count
            return true
        // With everything selected, ← and → go to the ends of the selection.
        case .left: cursor = isAllSelected ? 0 : max(cursor - 1, 0)
        case .right: cursor = isAllSelected ? text.count : min(cursor + 1, text.count)
        case .wordLeft: cursor = isAllSelected ? 0 : wordStart
        case .wordRight: cursor = isAllSelected ? text.count : wordEnd
        case .home: cursor = 0
        case .end: cursor = text.count
        default:
            return false
        }
        isAllSelected = false
        return true
    }

    /// Any other key (arrows, tabs) ends the selection, like clicking into a text field.
    public mutating func deselect() { isAllSelected = false }

    /// A click into the text; positions outside it go to its ends.
    public mutating func placeCursor(at position: Int) {
        isAllSelected = false
        cursor = min(max(position, 0), text.count)
    }

    private mutating func clear() { text = ""; cursor = 0 }

    private mutating func type(_ s: String) {
        if isAllSelected { clear() }
        let head = String(text.prefix(cursor)) + s
        text = head + text.dropFirst(cursor)
        cursor = head.count   // an accent can join the character before it
    }

    private mutating func delete(from: Int, to: Int) {
        let a = max(from, 0), b = min(to, text.count)
        guard a < b else { return }
        text = String(text.prefix(a)) + text.dropFirst(b)
        cursor = a
    }

    /// Before the cursor: spaces, then the word in front of them ("pro q |" → "pro |q ").
    private var wordStart: Int {
        let chars = Array(text)
        var i = cursor
        while i > 0, chars[i - 1].isWhitespace { i -= 1 }
        while i > 0, !chars[i - 1].isWhitespace { i -= 1 }
        return i
    }

    /// After the cursor: spaces, then to the end of the next word.
    private var wordEnd: Int {
        let chars = Array(text)
        var i = cursor
        while i < chars.count, chars[i].isWhitespace { i += 1 }
        while i < chars.count, !chars[i].isWhitespace { i += 1 }
        return i
    }
}
