import Foundation

public struct MIDITimedEvent {
    public let tick: Int
    public let order: Int
    public let bytes: [UInt8]

    public init(tick: Int, order: Int, bytes: [UInt8]) {
        self.tick = tick
        self.order = order
        self.bytes = bytes
    }
}

/// Serializes events in absolute tick order. Running-status compression is opt-in.
/// Explicit note-off encoding and end-of-track timing remain the caller's choice.
public struct MIDITrackWriter {
    public enum StatusEncoding { case explicit, running }
    private let encoding: StatusEncoding
    private var lastTick = 0
    private var running: UInt8 = 0
    public private(set) var bytes: [UInt8] = []

    public init(encoding: StatusEncoding) { self.encoding = encoding }

    public mutating func emit(_ tick: Int, _ event: [UInt8]) {
        guard let status = event.first else { return }
        // Preserve the original Glyphone handling of out-of-order events.
        bytes.append(contentsOf: MIDIBytes.vlq(max(0, tick - lastTick)))
        lastTick = tick
        if encoding == .running, status < 0xF0, status == running, event.count >= 2 {
            bytes.append(contentsOf: event.dropFirst())
        } else {
            bytes.append(contentsOf: event)
            running = status < 0xF0 ? status : 0
        }
    }

    public mutating func noteOn(_ tick: Int, channel: UInt8, pitch: UInt8, vel: UInt8) {
        emit(tick, [0x90 | (channel & 0x0F), pitch, vel])
    }

    /// Glyphone represents note-off as a zero-velocity note-on to retain running status.
    public mutating func noteOff(_ tick: Int, channel: UInt8, pitch: UInt8) {
        noteOn(tick, channel: channel, pitch: pitch, vel: 0)
    }

    public mutating func endTrack() {
        emit(lastTick, MIDIFile.meta(0x2F, []))
    }

    public mutating func emitSorted(_ events: [MIDITimedEvent]) {
        for event in events.sorted(by: { a, b in
            a.tick != b.tick ? a.tick < b.tick : a.order < b.order
        }) {
            emit(event.tick, event.bytes)
        }
    }
}

/// Standard MIDI File framing, independent of musical or payload semantics.
public enum MIDIFile {
    public static func header(format: UInt16, trackCount: UInt16, division: UInt16) -> Data {
        var data = Data("MThd".utf8)
        data.append(MIDIBytes.u32(6))
        data.append(MIDIBytes.u16(format))
        data.append(MIDIBytes.u16(trackCount))
        data.append(MIDIBytes.u16(division))
        return data
    }

    public static func appendTrack<C: Collection>(_ track: C, to data: inout Data) where C.Element == UInt8 {
        data.append(contentsOf: "MTrk".utf8)
        data.append(MIDIBytes.u32(UInt32(track.count)))
        data.append(contentsOf: track)
    }

    public static func meta(_ type: UInt8, _ payload: [UInt8]) -> [UInt8] {
        [0xFF, type] + MIDIBytes.vlq(payload.count) + payload
    }

    public static func tempoPayload(_ microseconds: Int) -> [UInt8] {
        [UInt8((microseconds >> 16) & 0xFF), UInt8((microseconds >> 8) & 0xFF), UInt8(microseconds & 0xFF)]
    }

    public static func tempoValue(_ payload: [UInt8]) -> Int {
        guard payload.count >= 3 else { return 0 }
        return (Int(payload[0]) << 16) | (Int(payload[1]) << 8) | Int(payload[2])
    }
}
