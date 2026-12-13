import Foundation

public enum MIDIBytes {
    public static func u16(_ value: UInt16) -> Data {
        Data([UInt8(value >> 8), UInt8(value & 0xff)])
    }
    public static func u32(_ value: UInt32) -> Data {
        Data([UInt8(value >> 24), UInt8((value >> 16) & 0xff), UInt8((value >> 8) & 0xff), UInt8(value & 0xff)])
    }
    public static func vlq(_ value: Int) -> [UInt8] {
        var v = max(0, value)
        var bytes = [UInt8(v & 0x7f)]
        v >>= 7
        while v > 0 {
            bytes.append(UInt8((v & 0x7f) | 0x80))
            v >>= 7
        }
        return Array(bytes.reversed())
    }
    public static func readU16(_ data: Data, at offset: Int) -> UInt16? {
        guard offset >= data.startIndex, offset <= data.endIndex, data.endIndex - offset >= 2 else { return nil }
        return UInt16(data[offset]) << 8 | UInt16(data[offset + 1])
    }
    public static func readU32(_ data: Data, at offset: Int) -> UInt32? {
        guard offset >= data.startIndex, offset <= data.endIndex, data.endIndex - offset >= 4 else { return nil }
        return UInt32(data[offset]) << 24 | UInt32(data[offset + 1]) << 16 | UInt32(data[offset + 2]) << 8 | UInt32(data[offset + 3])
    }
}
