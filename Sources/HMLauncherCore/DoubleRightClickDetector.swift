import Foundation

public enum ClickVerdict: Equatable, Sendable {
    case passThrough, openPanel
    /// The same physical press reported again; belongs to the press before it.
    case duplicate
}

/// Counts presses of the mouse button that opens the panel: `presses` in a row, each within `interval` of the one before and
/// close to it, open it; the press after that starts over.
/// Worn mouse buttons and some mouse tools report one press twice. Nobody lets go and presses again that fast, so a press
/// right after the last press or release doesn't count.
public struct DoubleRightClickDetector {
    public let interval: TimeInterval
    public let presses: Int
    public let maxDistance: Double
    public static let samePress: TimeInterval = 0.03

    private var count = 0
    private var lastDownAt: TimeInterval?
    private var lastEventAt: TimeInterval?
    private var lastPoint = (x: 0.0, y: 0.0)

    public init(interval: TimeInterval, presses: Int = 2, maxDistance: Double = 20) {
        self.interval = interval
        self.presses = presses
        self.maxDistance = maxDistance
    }

    public mutating func rightMouseDown(at time: TimeInterval, x: Double = 0, y: Double = 0) -> ClickVerdict {
        defer { lastEventAt = time }
        if let last = lastEventAt, time >= last, time - last < Self.samePress { return .duplicate }
        let continues = lastDownAt.map { time >= $0 && time - $0 <= interval } ?? false
            && abs(x - lastPoint.x) <= maxDistance && abs(y - lastPoint.y) <= maxDistance
        count = continues ? count + 1 : 1
        if count >= presses {
            reset()
            return .openPanel
        }
        lastDownAt = time
        lastPoint = (x, y)
        return .passThrough
    }

    public mutating func rightMouseUp(at time: TimeInterval) { lastEventAt = time }

    /// Something else happened in between (another button): the next press is a first one.
    public mutating func reset() {
        count = 0
        lastDownAt = nil
    }
}
