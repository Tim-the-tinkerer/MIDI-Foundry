import Foundation

/// Optional musical layer on channels 1 (bass), 2 (pad), and 9 (drums).
/// Channel 0 data notes and channel 15 feed are never modified.
enum PerformanceLayer {
    static let bassChannel: UInt8 = 1
    static let padChannel: UInt8 = 2
    static let drumChannel: UInt8 = 9

    static let padProgram: UInt8 = 88
    static let bassPrograms: [UInt8] = [32, 33, 42, 38]
    static let sectionBytes = 256
    static let panBytes = 32
    static let padBytes = 8

    enum ByteKind {
        case nul, newline, whitespace, digit, punct, upper, vowel, consonant, utf8Lead, utf8Cont, other
    }

    static func kind(_ byte: UInt8) -> ByteKind {
        switch byte {
        case 0: return .nul
        case 10, 13: return .newline
        case 9, 32: return .whitespace
        case 0x30...0x39: return .digit
        case 0x41...0x5A: return .upper
        case 0x61...0x7A:
            switch byte {
            case 0x61, 0x65, 0x69, 0x6F, 0x75, 0x79: return .vowel
            default: return .consonant
            }
        case 0x21...0x2F, 0x3A...0x40, 0x5B...0x60, 0x7B...0x7E: return .punct
        case 0x80...0xBF: return .utf8Cont
        case 0xC0...0xF4: return .utf8Lead
        default: return .other
        }
    }

    static func bassProgram(column: Int) -> UInt8 {
        bassPrograms[(column / sectionBytes) % bassPrograms.count]
    }

    static func pan(column: Int) -> UInt8 {
        switch (column / panBytes) % 4 {
        case 0: return 32
        case 1: return 64
        case 2: return 96
        default: return 64
        }
    }

    static func expression(payload: Data, column: Int) -> UInt8 {
        guard payload.indices.contains(column) else { return 90 }
        var ago = 0
        var i = column
        while i >= 0, ago < 48 {
            let b = payload[i]
            if b == 10 || b == 13 { break }
            ago += 1
            i -= 1
        }
        let rise = min(40, ago * 2)
        return UInt8(70 + rise)
    }

    static func bassPitch(byte: UInt8, spec: EncodeSpec) -> UInt8 {
        let degree = Int(byte >> 4) % 8
        let root = max(24, spec.root - 24)
        let palette = spec.scale.palette(root: root, count: 8)
        return palette[degree]
    }

    static func padPitches(payload: Data, column: Int, spec: EncodeSpec) -> [UInt8] {
        let start = (column / padBytes) * padBytes
        guard payload.indices.contains(start) else { return [] }
        let rootPitch = bassPitch(byte: payload[start], spec: spec)
        let stack = spec.scale.palette(root: Int(rootPitch), count: 5)
        let upper = stack.count > 4 ? stack[4] : rootPitch
        return [rootPitch, upper]
    }

    static func marker(payload: Data, column: Int) -> String? {
        guard payload.indices.contains(column) else { return nil }
        let byte = payload[column]
        let prev = column > 0 ? payload[column - 1] : 0
        if byte == 10 || byte == 13 {
            if prev == 10 || prev == 13 { return "section" }
            return "line"
        }
        if byte == 0x2E || byte == 0x21 || byte == 0x3F { return "phrase" }
        if column > 0, column % 64 == 0 { return "block" }
        if column > 0, column % sectionBytes == 0 { return "section" }
        return nil
    }

    static func accent(column: Int) -> Double {
        if column % 16 == 0 { return 1.45 }
        if column % 4 == 0 { return 1.2 }
        return 1.0
    }

    static func notes(
        payload: Data,
        column: Int,
        spec: EncodeSpec,
        ticksPerByte: Int,
        idBase: Int
    ) -> [EncodedNote] {
        guard spec.performance, payload.indices.contains(column), ticksPerByte > 0 else { return [] }
        let byte = payload[column]
        let start = column * ticksPerByte
        let end = start + ticksPerByte
        let short = start + max(1, ticksPerByte / 4)
        var notes: [EncodedNote] = []
        var nextID = idBase
        let scale = accent(column: column)

        func add(pitch: UInt8, velocity: Int, channel: UInt8, from: Int, to: Int, role: NoteRole) {
            let vel = UInt8(max(1, min(127, Int((Double(velocity) * scale).rounded()))))
            let lo = min(from, to)
            let hi = max(from, to)
            guard hi > lo else { return }
            notes.append(
                EncodedNote(
                    id: nextID,
                    pitch: pitch,
                    velocity: vel,
                    channel: channel,
                    startTick: lo,
                    endTick: hi,
                    column: column,
                    role: role
                )
            )
            nextID += 1
        }

        let kind = kind(byte)
        switch kind {
        case .nul:
            break
        case .newline:
            add(pitch: 36, velocity: 112, channel: drumChannel, from: start, to: short, role: .accent)
            let prev = column > 0 ? payload[column - 1] : 0
            if prev == 10 || prev == 13 {
                add(pitch: 49, velocity: 90, channel: drumChannel, from: start, to: start + max(1, ticksPerByte / 2), role: .accent)
            }
        case .whitespace:
            add(pitch: 42, velocity: 42, channel: drumChannel, from: start, to: short, role: .percussion)
        case .digit:
            add(pitch: 76, velocity: 70, channel: drumChannel, from: start, to: short, role: .percussion)
        case .punct:
            add(pitch: 37, velocity: 78, channel: drumChannel, from: start, to: short, role: .percussion)
        case .upper:
            add(pitch: 47, velocity: 82, channel: drumChannel, from: start, to: short, role: .percussion)
        case .vowel:
            add(pitch: 51, velocity: 64, channel: drumChannel, from: start, to: short, role: .percussion)
        case .consonant:
            add(pitch: 42, velocity: 56, channel: drumChannel, from: start, to: short, role: .percussion)
        case .utf8Lead:
            add(pitch: 46, velocity: 60, channel: drumChannel, from: start, to: short, role: .percussion)
        case .utf8Cont:
            add(pitch: 44, velocity: 28, channel: drumChannel, from: start, to: short, role: .percussion)
        case .other:
            add(pitch: 54, velocity: 50, channel: drumChannel, from: start, to: short, role: .percussion)
        }

        if column > 0, column % 64 == 0 {
            add(pitch: 41, velocity: 88, channel: drumChannel, from: start, to: short, role: .accent)
        } else if column % 16 == 0, kind != .newline {
            add(pitch: 45, velocity: 72, channel: drumChannel, from: start, to: short, role: .accent)
        }

        add(
            pitch: bassPitch(byte: byte, spec: spec),
            velocity: 78,
            channel: bassChannel,
            from: start,
            to: end,
            role: .bass
        )

        if column % padBytes == 0 {
            let songEnd = payload.count * ticksPerByte
            let padEnd = min(songEnd, start + ticksPerByte * padBytes)
            for pitch in padPitches(payload: payload, column: column, spec: spec) {
                add(pitch: pitch, velocity: 44, channel: padChannel, from: start, to: padEnd, role: .pad)
            }
        }

        return notes
    }
}
