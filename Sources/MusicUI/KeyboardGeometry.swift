import MusicCore

public enum KeyboardGeometry {
    public static func whitePitches(in range: ClosedRange<Int>) -> [Int] {
        range.filter { !NoteNames.isBlackKey($0) }
    }
    public static func blackPitches(in range: ClosedRange<Int>) -> [Int] {
        range.filter { NoteNames.isBlackKey($0) }
    }
    public static func whitesBefore(_ pitch: Int, in whites: [Int]) -> Int {
        whites.filter { $0 < pitch }.count
    }
}

extension KeyboardGeometry {
    /// Clamp to the supported instrument range, expand to white-key edges.
    public static func displayRange(low: Int, high: Int, bounds: ClosedRange<Int>,
                                    padding: Int = 0, minimumSpan: Int = 0) -> ClosedRange<Int> {
        var lo = min(bounds.upperBound, max(bounds.lowerBound, min(low, high) - padding))
        var hi = min(bounds.upperBound, max(lo, max(low, high) + padding))
        hi = min(bounds.upperBound, max(hi, lo + minimumSpan))
        lo = max(bounds.lowerBound, min(lo, hi - minimumSpan))
        while lo > bounds.lowerBound && NoteNames.isBlackKey(lo) { lo -= 1 }
        while hi < bounds.upperBound && NoteNames.isBlackKey(hi) { hi += 1 }
        return lo...hi
    }
}
