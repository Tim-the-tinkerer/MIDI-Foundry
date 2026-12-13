import Foundation

/// Common time/pitch viewport for the workspace-specific piano roll layers.
public struct PianoRollGeometry {
    public let pitchLo: Int
    public let pitchHi: Int
    public var pitchCount: Int { pitchHi - pitchLo + 1 }
    public let windowStart: TimeInterval
    public let window: TimeInterval
    public let rowH: CGFloat
    public let leftGutter: CGFloat = 40
    private let duration: TimeInterval

    public init(size: CGSize, pitchMin: Int, pitchMax: Int, bounds: ClosedRange<Int>,
                padding: Int, minimumSpan: Int, duration: TimeInterval, currentTime: TimeInterval,
                minimumDuration: TimeInterval, fullWindowLimit: TimeInterval,
                scrollingWindow: TimeInterval, lookBehind: Double) {
        let low = min(bounds.upperBound, max(bounds.lowerBound, min(pitchMin, pitchMax) - padding))
        let high = min(bounds.upperBound, max(low + minimumSpan, max(pitchMin, pitchMax) + padding))
        pitchLo = max(bounds.lowerBound, min(low, high - minimumSpan))
        pitchHi = high
        self.duration = max(0, duration)
        let dur = max(duration, minimumDuration)
        if dur <= fullWindowLimit {
            window = dur; windowStart = 0
        } else {
            let span = min(dur, scrollingWindow)
            window = span
            windowStart = min(max(0, currentTime - span * lookBehind), max(0, dur - span))
        }
        rowH = max(3, (size.height - 8) / CGFloat(high - pitchLo + 1))
    }

    public func x(at time: TimeInterval, width: CGFloat) -> CGFloat {
        leftGutter + CGFloat((time - windowStart) / max(0.0001, window)) * max(0, width - leftGutter)
    }

    public func time(at x: CGFloat, width: CGFloat) -> TimeInterval {
        let fraction = Double((x - leftGutter) / max(1, width - leftGutter))
        return min(max(0, windowStart + fraction * window), duration)
    }

    public func rowY(pitch: Int) -> CGFloat { 4 + CGFloat(pitchHi - pitch) * rowH }

    public func noteRect(pitch: Int, start: TimeInterval, end: TimeInterval, width: CGFloat,
                         inset: CGFloat, horizontalGap: CGFloat = 0, minimumWidth: CGFloat = 2) -> CGRect? {
        guard pitchLo...pitchHi ~= pitch, end >= windowStart, start <= windowStart + window else { return nil }
        let x0 = x(at: start, width: width), x1 = x(at: end, width: width)
        return CGRect(x: x0, y: rowY(pitch: pitch) + inset,
                      width: max(minimumWidth, x1 - x0 - horizontalGap), height: max(2, rowH - 2 * inset))
    }
}
