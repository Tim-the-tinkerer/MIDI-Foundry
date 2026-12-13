import Foundation

/// Transport time only. Looping, seeking and note dispatch remain workspace policies.
public struct PlaybackClock {
    public var anchor: Date?
    public var time: TimeInterval = 0

    public init() {}

    public func position(at now: Date = Date(), rate: TimeInterval = 1) -> TimeInterval? {
        guard let anchor else { return nil }
        return time + now.timeIntervalSince(anchor) * rate
    }
}

/// Preserve the original Float gain/CC rounding and Double velocity rounding.
public struct PlaybackLevel {
    public let amplitude: Float
    private let preciseAmplitude: Double
    public init(_ volume: Double) {
        preciseAmplitude = max(0, min(1, volume))
        amplitude = Float(preciseAmplitude)
    }
    public var gain: Float { amplitude * amplitude }
    public var controller: UInt32 { UInt32((amplitude * 127).rounded()) }
    public func scaledVelocity(_ velocity: UInt8) -> UInt32 {
        if preciseAmplitude <= 0.001 { return 0 }
        return UInt32(max(1, min(127, (Double(velocity) * preciseAmplitude).rounded())))
    }
}

/// A channel message ready for MusicDeviceMIDIEvent. Callers choose channel and policy.
public struct SynthMessage: Equatable {
    public let status: UInt32
    public let data1: UInt32
    public let data2: UInt32

    public static func noteOn(_ channel: UInt8, _ pitch: UInt8, _ velocity: UInt32) -> Self {
        Self(status: 0x90 | UInt32(channel), data1: UInt32(pitch), data2: velocity)
    }
    public static func noteOff(_ channel: UInt8, _ pitch: UInt8) -> Self {
        Self(status: 0x80 | UInt32(channel), data1: UInt32(pitch), data2: 0)
    }
    public static func control(_ channel: UInt8, _ controller: UInt8, _ value: UInt32) -> Self {
        Self(status: 0xB0 | UInt32(channel), data1: UInt32(controller), data2: value)
    }
    public static func program(_ channel: UInt8, _ program: UInt8) -> Self {
        Self(status: 0xC0 | UInt32(channel), data1: UInt32(program), data2: 0)
    }
}

/// Both schedulers run at 120 Hz in common run-loop modes, but retain their callbacks.
@MainActor
public final class PlaybackTicker {
    public static let interval = 1.0 / 120.0
    private var timer: Timer?
    public init() {}
    public func start(_ timer: Timer) {
        stop()
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    public func stop() {
        timer?.invalidate()
        timer = nil
    }
}
