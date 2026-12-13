import Foundation

/// Bounded byte reads with caller-selected recovery behavior.
public struct MIDIByteCursor {
    public let data: Data
    public var offset: Int = 0
    /// Exclusive end of the region reads may consume. Track parsing pins this to the chunk.
    public var end: Int

    public init(data: Data) {
        self.data = data
        self.offset = data.startIndex
        self.end = data.endIndex
    }

    public var remaining: Int { data.endIndex - offset }

    public mutating func u8() -> UInt8? {
        guard offset >= data.startIndex, offset < data.endIndex, offset < end else { return nil }
        let value = data[offset]
        offset += 1
        return value
    }

    public func peek() -> UInt8 {
        guard offset >= data.startIndex, offset < data.endIndex, offset < end else { return 0 }
        return data[offset]
    }

    public mutating func u16() -> UInt16 {
        let hi = UInt16(u8() ?? 0)
        let lo = UInt16(u8() ?? 0)
        return (hi << 8) | lo
    }

    public mutating func u32() -> UInt32 {
        let a = UInt32(u8() ?? 0)
        let b = UInt32(u8() ?? 0)
        let c = UInt32(u8() ?? 0)
        let d = UInt32(u8() ?? 0)
        return (a << 24) | (b << 16) | (c << 8) | d
    }

    public mutating func ascii(_ n: Int) -> String {
        let bytes = bytes(n)
        return String(bytes: bytes, encoding: .ascii) ?? ""
    }

    public mutating func bytes(_ n: Int) -> [UInt8] {
        guard n > 0 else { return [] }
        let limit = min(end, data.endIndex)
        guard offset >= data.startIndex, offset <= limit else { return [] }
        let stop = offset + min(n, limit - offset)
        guard stop >= offset else { return [] }
        let slice = Array(data[offset..<stop])
        offset = stop
        return slice
    }

    public mutating func skip(_ n: Int) {
        let limit = min(end, data.endIndex)
        guard offset >= data.startIndex, offset <= limit else { return }
        offset += min(max(0, n), limit - offset)
    }

    /// The two existing decoders intentionally accept different malformed VLQs.
    public enum VLQPolicy {
        case glyphoneRecovery // Four bytes; return the accumulated value even if unterminated.
        case melograph // Up to five bytes; require a terminating byte.
    }

    public mutating func vlq(_ policy: VLQPolicy) -> Int? {
        guard offset >= data.startIndex, offset < data.endIndex, offset < end else { return nil }
        var value = 0
        for _ in 0..<(policy == .glyphoneRecovery ? 4 : 5) {
            guard let b = u8() else { return nil }
            value = (value << 7) | Int(b & 0x7F)
            if b & 0x80 == 0 { return value }
        }
        return policy == .glyphoneRecovery ? value : nil
    }

    public func find(_ ascii: String) -> Int? {
        guard let needle = ascii.data(using: .ascii), !needle.isEmpty else { return nil }
        guard offset >= data.startIndex, offset < data.endIndex else { return nil }
        return data.range(of: needle, in: offset..<data.endIndex)?.lowerBound
    }
}
