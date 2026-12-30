namespace HyneAsm.Core;

public enum ClickVerdict
{
    PassThrough, OpenPanel,
    /// <summary>The same physical press reported again; belongs to the press before it.</summary>
    Duplicate,
}

/// <summary>Counts presses of the mouse button that opens the panel: <c>Presses</c> in a row, each within the interval of the
/// one before and close to it, open it; the press after that starts over.
/// Worn mouse buttons and some mouse tools report one press twice. Nobody lets go and presses again that fast, so a press
/// right after the last press or release doesn't count.</summary>
public sealed class DoubleRightClickDetector
{
    public TimeSpan Interval { get; }
    public int Presses { get; }
    public double MaxDistance { get; }
    public static readonly TimeSpan SamePress = TimeSpan.FromSeconds(0.03);

    int count;
    DateTime? lastDownAt, lastEventAt;
    double lastX, lastY;

    public DoubleRightClickDetector(TimeSpan interval, int presses = 2, double maxDistance = 20)
    {
        Interval = interval;
        Presses = presses;
        MaxDistance = maxDistance;
    }

    public ClickVerdict RightMouseDown(DateTime time, double x = 0, double y = 0)
    {
        var before = lastEventAt;
        lastEventAt = time;
        if (before is { } last && time >= last && time - last < SamePress) return ClickVerdict.Duplicate;
        var continues = lastDownAt is { } down && time >= down && time - down <= Interval &&
            Math.Abs(x - lastX) <= MaxDistance && Math.Abs(y - lastY) <= MaxDistance;
        count = continues ? count + 1 : 1;
        if (count >= Presses)
        {
            Reset();
            return ClickVerdict.OpenPanel;
        }
        lastDownAt = time;
        (lastX, lastY) = (x, y);
        return ClickVerdict.PassThrough;
    }

    public void RightMouseUp(DateTime time) => lastEventAt = time;

    /// <summary>Something else happened in between (another button): the next press is a first one.</summary>
    public void Reset()
    {
        count = 0;
        lastDownAt = null;
    }
}
