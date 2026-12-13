import MusicCore
import Foundation

// MARK: - Public spec

enum Scheme: String, CaseIterable, Identifiable {
    case auto
    case cluster
    case stream
    case dyad

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .cluster: return "Cluster"
        case .stream: return "Stream"
        case .dyad: return "Dyad"
        }
    }

    var blurb: String {
        switch self {
        case .auto:
            return "Pick Cluster, Stream, or Dyad by estimated MIDI note events on the wire payload."
        case .cluster: return "Eight simultaneous pitches, one per bit — a punched-tape chord."
        case .stream: return "Two sequential scale notes per byte (high nibble, then low)."
        case .dyad: return "Two stacked notes per byte: high nibble below, low nibble above."
        }
    }

    var notesPerByte: Int {
        switch self {
        case .auto, .cluster, .dyad: return 1
        case .stream: return 2
        }
    }

    static var mappingCases: [Scheme] { [.cluster, .stream, .dyad] }
}

enum NoteUnit: String, CaseIterable, Identifiable {
    case hundredTwentyEighth
    case sixtyFourth
    case thirtySecond
    case sixteenthTriplet
    case sixteenth
    case eighthTriplet
    case dottedSixteenth
    case eighth
    case dottedEighth
    case quarter
    case dottedQuarter
    case half
    case whole

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hundredTwentyEighth: return "128th"
        case .sixtyFourth: return "64th"
        case .thirtySecond: return "32nd"
        case .sixteenthTriplet: return "16th triplet"
        case .sixteenth: return "16th"
        case .eighthTriplet: return "8th triplet"
        case .dottedSixteenth: return "Dotted 16th"
        case .eighth: return "8th"
        case .dottedEighth: return "Dotted 8th"
        case .quarter: return "Quarter"
        case .dottedQuarter: return "Dotted quarter"
        case .half: return "Half"
        case .whole: return "Whole"
        }
    }

    /// Length as a fraction of one quarter note. Each value divides 480 ticks.
    private var quarterFraction: (num: Int, den: Int) {
        switch self {
        case .hundredTwentyEighth: return (1, 32)
        case .sixtyFourth: return (1, 16)
        case .thirtySecond: return (1, 8)
        case .sixteenthTriplet: return (1, 6)
        case .sixteenth: return (1, 4)
        case .eighthTriplet: return (1, 3)
        case .dottedSixteenth: return (3, 8)
        case .eighth: return (1, 2)
        case .dottedEighth: return (3, 4)
        case .quarter: return (1, 1)
        case .dottedQuarter: return (3, 2)
        case .half: return (2, 1)
        case .whole: return (4, 1)
        }
    }

    func ticks(tpq: Int) -> Int {
        let fraction = quarterFraction
        return max(1, tpq * fraction.num / fraction.den)
    }

    static func matching(ticks: Int, tpq: Int) -> NoteUnit {
        allCases.min(by: { abs($0.ticks(tpq: tpq) - ticks) < abs($1.ticks(tpq: tpq) - ticks) }) ?? .sixteenth
    }

    static var acceptedNames: String {
        allCases.map { $0.title.lowercased() }.joined(separator: ", ")
    }

    /// CLI and header aliases. Accepts the enum name, the Length menu title, a
    /// fraction (`1/32`), or the tick count at 480 TPQ (`15` … `1920`).
    static func parse(_ raw: String) -> NoteUnit? {
        let key = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
        switch key {
        case "hundredtwentyeighth", "128th", "128", "1/128", "15":
            return .hundredTwentyEighth
        case "sixtyfourth", "64th", "64", "1/64", "30":
            return .sixtyFourth
        case "thirtysecond", "32nd", "32", "1/32", "60":
            return .thirtySecond
        case "sixteenthtriplet", "16thtriplet", "16tht", "16t", "triplet16", "1/16t", "80":
            return .sixteenthTriplet
        case "sixteenth", "16th", "16", "1/16", "120":
            return .sixteenth
        case "eighthtriplet", "8thtriplet", "8tht", "8t", "triplet8", "1/8t", "160":
            return .eighthTriplet
        case "dottedsixteenth", "dotted16th", "dotted16", "d16", "16.", "180":
            return .dottedSixteenth
        case "eighth", "8th", "8", "1/8", "240":
            return .eighth
        case "dottedeighth", "dotted8th", "dotted8", "d8", "8.", "360":
            return .dottedEighth
        case "quarter", "4th", "4", "1/4", "480":
            return .quarter
        case "dottedquarter", "dotted4th", "dotted4", "dq", "4.", "720":
            return .dottedQuarter
        case "half", "halfnote", "2", "1/2", "960":
            return .half
        case "whole", "wholenote", "1", "1/1", "1920":
            return .whole
        default:
            return nil
        }
    }
}

enum PayloadKind: String {
    case text
    case file
    case archive
}

struct EncodeSpec: Equatable {
    var scheme: Scheme = .auto
    var scale: PitchScale = .pentatonic
    var root: Int = 48
    var tempoBPM: Double = 108
    var program: UInt8 = 0
    var unit: NoteUnit = .sixteenth
    var kind: PayloadKind = .text
    var originalName: String? = nil
    /// Cluster feed pulse on channel 15. Written only when true; omitted from the MIDI when false.
    var feedAudible: Bool = false
    /// Original source size when the payload is a prefix. Nil means the payload is complete.
    var sourceByteCount: Int? = nil
    /// Extra bass, pad, drums, pan, and phrase markers on non-data channels.
    var performance: Bool = false
    /// Compress the original bytes before they become notes. `.auto` is resolved at encode time.
    var compression: CompressionKind = .auto
    /// Uncompressed size when `compression` is not `.none`.
    var uncompressedCount: Int? = nil
    /// One MIDI file; when `.chunks`, each wire slice is its own data track.
    var trackLayout: TrackLayout = .single
    /// Wire bytes per data track when `trackLayout == .chunks`.
    var chunkBytes: Int = 256
    /// Volume set id (CRC-32 hex of the complete original). Nil when this MIDI is a single file.
    var fileID: String? = nil
    /// 1-based volume index when this MIDI is one of several files.
    var volumeIndex: Int? = nil
    /// Total volumes in the set.
    var volumeCount: Int? = nil
    /// Byte offset of this volume into the complete original.
    var volumeOffset: Int? = nil
    /// Complete original size when this MIDI is a volume.
    var totalSize: Int? = nil
    /// CRC-32 of the complete original.
    var fullCRC: UInt32? = nil

    var isVolumePart: Bool { (volumeCount ?? 1) > 1 }

    static let ticksPerQuarter = 480

    func dataPartCount(wireBytes: Int) -> Int {
        let chunk = max(64, chunkBytes)
        guard trackLayout == .chunks, wireBytes > 0 else { return 1 }
        return max(1, (wireBytes + chunk - 1) / chunk)
    }

    /// Exact column length when it is not one of the named Length values.
    /// The header stores this count, and decode uses it instead of snapping.
    var rawUnitTicks: Int? = nil

    var unitTicks: Int {
        if let rawUnitTicks, rawUnitTicks > 0 { return rawUnitTicks }
        return unit.ticks(tpq: Self.ticksPerQuarter)
    }

    var lengthLabel: String {
        if let raw = rawUnitTicks, raw > 0, raw != unit.ticks(tpq: Self.ticksPerQuarter) {
            return raw == 1 ? "1 tick" : "\(raw) ticks"
        }
        return unit.title
    }

    /// Named lengths stay on the menu. Any other positive count is kept exactly.
    mutating func setUnitTicks(_ ticks: Int) {
        let ticks = max(1, ticks)
        let named = NoteUnit.matching(ticks: ticks, tpq: Self.ticksPerQuarter)
        unit = named
        if named.ticks(tpq: Self.ticksPerQuarter) == ticks {
            rawUnitTicks = nil
        } else {
            rawUnitTicks = ticks
        }
    }

    var paletteCount: Int {
        switch scheme {
        case .auto, .cluster: return 8
        case .stream: return 16
        case .dyad: return 32
        }
    }

    var palette: [UInt8] {
        scale.palette(root: root, count: paletteCount)
    }
}

enum TrackLayout: String, CaseIterable, Identifiable {
    case single
    case chunks

    var id: String { rawValue }

    var title: String {
        switch self {
        case .single: return "Single"
        case .chunks: return "Multipart"
        }
    }

    var help: String {
        switch self {
        case .single:
            return "One data track in the MIDI file (plus conductor and optional performance)."
        case .chunks:
            return "One Standard MIDI file whose payload is split across tracks: each chunk of wire bytes is a separate track on the shared timeline. Decode still reads all tracks as one payload."
        }
    }
}

enum ChunkBytes: Int, CaseIterable, Identifiable {
    case b64 = 64
    case b256 = 256
    case b512 = 512
    case b1024 = 1024
    case b4096 = 4096

    var id: Int { rawValue }

    var title: String {
        if rawValue >= 1024 { return "\(rawValue / 1024) KiB" }
        return "\(rawValue) B"
    }
}

enum NoteRole: String {
    case data
    case feed
    case percussion
    case accent
    case bass
    case pad
}

struct EncodedNote: Identifiable, Equatable {
    let id: Int
    let pitch: UInt8
    let velocity: UInt8
    let channel: UInt8
    let startTick: Int
    let endTick: Int
    let column: Int
    let role: NoteRole

    var durationTicks: Int { max(0, endTick - startTick) }

    func startSeconds(tempoBPM: Double, tpq: Int) -> TimeInterval {
        Self.seconds(tick: startTick, tempoBPM: tempoBPM, tpq: tpq)
    }

    func endSeconds(tempoBPM: Double, tpq: Int) -> TimeInterval {
        Self.seconds(tick: endTick, tempoBPM: tempoBPM, tpq: tpq)
    }

    static func seconds(tick: Int, tempoBPM: Double, tpq: Int) -> TimeInterval {
        let bpm = max(1, tempoBPM)
        let usPerQuarter = 60_000_000.0 / bpm
        return Double(tick) * usPerQuarter / Double(max(1, tpq)) / 1_000_000.0
    }
}

struct EncodedSong: Equatable {
    var spec: EncodeSpec
    /// Bytes on the MIDI notes (compressed wire payload when compression is on).
    var payload: Data
    /// Original uncompressed bytes. Same as `payload` when compression is off.
    var originalPayload: Data
    var ticksPerQuarter: Int
    var crc: UInt32
    var headerLine: String

    var isCompressed: Bool {
        spec.compression != .none && spec.compression != .auto
    }

    var dataPartCount: Int { spec.dataPartCount(wireBytes: payload.count) }

    var isTruncated: Bool {
        if let source = spec.sourceByteCount { return source > originalPayload.count }
        return false
    }

    var ticksPerByte: Int { spec.unitTicks * spec.scheme.notesPerByte }

    var durationTicks: Int { payload.count * ticksPerByte }

    var durationSeconds: TimeInterval {
        EncodedNote.seconds(tick: durationTicks, tempoBPM: spec.tempoBPM, tpq: ticksPerQuarter)
    }

    var dataNoteCount: Int

    var columnCount: Int { payload.count }

    var pitchMin: UInt8 {
        let palette = spec.palette
        var lo = palette.min() ?? 48
        if spec.scheme == .cluster, let first = palette.first {
            lo = min(lo, UInt8(max(0, Int(first) - 12)))
        }
        if spec.performance {
            lo = min(lo, 28)
        }
        return lo
    }

    var pitchMax: UInt8 {
        var hi = spec.palette.max() ?? 72
        if spec.performance {
            hi = max(hi, 76)
        }
        return hi
    }

    func tick(at time: TimeInterval) -> Int {
        let t = time * Double(max(1, ticksPerQuarter)) * max(1, spec.tempoBPM) / 60.0
        return max(0, Int(t))
    }

    func playheadSlot(at time: TimeInterval) -> Int? {
        guard payload.count > 0 else { return nil }
        let unit = spec.unitTicks
        guard unit > 0 else { return nil }
        let slot = tick(at: time) / unit
        let maxSlot = payload.count * spec.scheme.notesPerByte
        if slot < 0 { return 0 }
        if slot >= maxSlot { return maxSlot - 1 }
        return slot
    }

    /// Payload byte sounding at `time`, or nil when the playhead is idle at the start.
    func playheadColumn(at time: TimeInterval) -> Int? {
        let count = payload.count
        guard count > 0 else { return nil }
        let ticksPerByte = spec.unitTicks * spec.scheme.notesPerByte
        guard ticksPerByte > 0 else { return nil }
        let tick = time * Double(max(1, ticksPerQuarter)) * max(1, spec.tempoBPM) / 60.0
        if tick < 0 { return 0 }
        let col = Int(tick / Double(ticksPerByte))
        if col < 0 { return 0 }
        if col >= count { return count - 1 }
        return col
    }

    /// Cluster data notes merged into runs, matching MIDI export (hold bits that stay set).
    /// Runs stop at multipart chunk boundaries, same as separate data tracks.
    func clusterHeldNotes(from col0: Int, to col1: Int, idBase: Int = 0) -> [EncodedNote] {
        guard spec.scheme == .cluster, !payload.isEmpty else { return [] }
        let unit = spec.unitTicks
        let palette = spec.scale.palette(root: spec.root, count: 8)
        let lo = max(0, min(col0, col1))
        let hi = min(payload.count - 1, max(col0, col1))
        guard lo <= hi else { return [] }
        let chunk = spec.trackLayout == .chunks ? max(64, spec.chunkBytes) : payload.count
        var notes: [EncodedNote] = []
        var nextID = idBase
        for bit in 0..<8 {
            let mask = UInt8(1 << bit)
            var col = lo
            if payload[col] & mask != 0 {
                let partOrigin = (col / chunk) * chunk
                while col > partOrigin, payload[col - 1] & mask != 0 {
                    col -= 1
                }
            }
            while col <= hi {
                if payload[col] & mask == 0 {
                    col += 1
                    continue
                }
                let partEnd = min(payload.count, (col / chunk + 1) * chunk)
                let runStart = col
                while col < partEnd, payload[col] & mask != 0 {
                    col += 1
                }
                let runEnd = col
                if runEnd - 1 >= lo, runStart <= hi {
                    notes.append(
                        EncodedNote(
                            id: nextID,
                            pitch: palette[bit],
                            velocity: 100,
                            channel: 0,
                            startTick: runStart * unit,
                            endTick: runEnd * unit,
                            column: runStart,
                            role: .data
                        )
                    )
                    nextID += 1
                }
            }
        }
        return notes
    }

    /// Stream data notes merged into runs, matching MIDI export.
    /// A pitch that stays the same across a nibble boundary is held.
    /// Runs stop at multipart chunk boundaries, same as separate data tracks.
    func streamHeldNotes(from col0: Int, to col1: Int, idBase: Int = 0) -> [EncodedNote] {
        guard spec.scheme == .stream, !payload.isEmpty else { return [] }
        let unit = max(1, spec.unitTicks)
        let palette = spec.scale.palette(root: spec.root, count: 16)
        let lo = max(0, min(col0, col1))
        let hi = min(payload.count - 1, max(col0, col1))
        guard lo <= hi else { return [] }
        let chunk = spec.trackLayout == .chunks ? max(64, spec.chunkBytes) : payload.count

        func pitch(at slot: Int) -> UInt8 {
            let byte = payload[slot / 2]
            if slot % 2 == 0 { return palette[Int(byte >> 4)] }
            return palette[Int(byte & 0x0F)]
        }

        let firstSlot = lo * 2
        let lastSlot = hi * 2 + 1
        var slot = firstSlot
        var notes: [EncodedNote] = []
        var nextID = idBase
        while slot <= lastSlot {
            let origin = ((slot / 2) / chunk) * chunk * 2
            let partEnd = min(payload.count, ((slot / 2) / chunk + 1) * chunk) * 2
            let pitchNow = pitch(at: slot)
            var start = slot
            while start > origin, pitch(at: start - 1) == pitchNow {
                start -= 1
            }
            var end = slot + 1
            while end < partEnd, pitch(at: end) == pitchNow {
                end += 1
            }
            notes.append(
                EncodedNote(
                    id: nextID,
                    pitch: pitchNow,
                    velocity: start % 2 == 0 ? 104 : 96,
                    channel: 0,
                    startTick: start * unit,
                    endTick: end * unit,
                    column: start / 2,
                    role: .data
                )
            )
            nextID += 1
            slot = max(end, slot + 1)
        }
        return notes
    }

    /// Dyad voices merged into runs, matching MIDI export.
    /// Each voice holds while its pitch stays the same, and stops at a chunk boundary.
    func dyadHeldNotes(from col0: Int, to col1: Int, idBase: Int = 0) -> [EncodedNote] {
        guard spec.scheme == .dyad, !payload.isEmpty else { return [] }
        let unit = max(1, spec.unitTicks)
        let palette = spec.scale.palette(root: spec.root, count: 32)
        let lo = max(0, min(col0, col1))
        let hi = min(payload.count - 1, max(col0, col1))
        guard lo <= hi else { return [] }
        let chunk = spec.trackLayout == .chunks ? max(64, spec.chunkBytes) : payload.count

        func pitch(at col: Int, voice: Int) -> UInt8 {
            let byte = payload[col]
            if voice == 0 { return palette[Int(byte >> 4)] }
            return palette[16 + Int(byte & 0x0F)]
        }

        var notes: [EncodedNote] = []
        var nextID = idBase
        for voice in 0..<2 {
            var col = lo
            let origin = (col / chunk) * chunk
            while col > origin, pitch(at: col - 1, voice: voice) == pitch(at: col, voice: voice) {
                col -= 1
            }
            while col <= hi {
                let partEnd = min(payload.count, (col / chunk + 1) * chunk)
                let runPitch = pitch(at: col, voice: voice)
                let runStart = col
                while col < partEnd, pitch(at: col, voice: voice) == runPitch {
                    col += 1
                }
                let runEnd = col
                if runEnd - 1 >= lo, runStart <= hi {
                    notes.append(
                        EncodedNote(
                            id: nextID,
                            pitch: runPitch,
                            velocity: 100,
                            channel: 0,
                            startTick: runStart * unit,
                            endTick: runEnd * unit,
                            column: runStart,
                            role: .data
                        )
                    )
                    nextID += 1
                }
            }
        }
        return notes
    }

    /// Performance bass held while the pitch stays the same, matching the performance track.
    func bassHeldNotes(from col0: Int, to col1: Int, idBase: Int = 0) -> [EncodedNote] {
        guard spec.performance, !payload.isEmpty, ticksPerByte > 0 else { return [] }
        let lo = max(0, min(col0, col1))
        let hi = min(payload.count - 1, max(col0, col1))
        guard lo <= hi else { return [] }
        let tpb = ticksPerByte

        func pitch(at col: Int) -> UInt8 {
            PerformanceLayer.bassPitch(byte: payload[col], spec: spec)
        }

        var col = lo
        while col > 0, pitch(at: col - 1) == pitch(at: col) {
            col -= 1
        }
        var notes: [EncodedNote] = []
        var nextID = idBase
        while col <= hi {
            let runPitch = pitch(at: col)
            let runStart = col
            while col < payload.count, pitch(at: col) == runPitch {
                col += 1
            }
            let runEnd = col
            if runEnd - 1 >= lo, runStart <= hi {
                let velocity = Int((78.0 * PerformanceLayer.accent(column: runStart)).rounded())
                notes.append(
                    EncodedNote(
                        id: nextID,
                        pitch: runPitch,
                        velocity: UInt8(max(1, min(127, velocity))),
                        channel: PerformanceLayer.bassChannel,
                        startTick: runStart * tpb,
                        endTick: runEnd * tpb,
                        column: runStart,
                        role: .bass
                    )
                )
                nextID += 1
            }
        }
        return notes
    }

    func notes(inColumn col: Int, idBase: Int = 0) -> [EncodedNote] {
        guard payload.indices.contains(col) else { return [] }
        let byte = payload[col]
        let unit = spec.unitTicks
        var notes: [EncodedNote] = []
        var nextID = idBase

        func add(pitch: UInt8, velocity: UInt8, channel: UInt8, start: Int, end: Int, role: NoteRole) {
            let lo = min(start, end)
            let hi = max(start, end)
            guard hi > lo else { return }
            notes.append(
                EncodedNote(
                    id: nextID,
                    pitch: pitch,
                    velocity: max(1, min(127, velocity)),
                    channel: min(15, channel),
                    startTick: lo,
                    endTick: hi,
                    column: col,
                    role: role
                )
            )
            nextID += 1
        }

        switch spec.scheme {
        case .auto, .cluster:
            notes.append(contentsOf: clusterHeldNotes(from: col, to: col, idBase: nextID))
            nextID += 16
            if spec.feedAudible {
                let palette = spec.scale.palette(root: spec.root, count: 8)
                let feedPitch = UInt8(max(0, Int(palette[0]) - 12))
                add(
                    pitch: feedPitch,
                    velocity: 32,
                    channel: 15,
                    start: col * unit,
                    end: col * unit + max(1, unit / 4),
                    role: .feed
                )
            }

        case .stream:
            let palette = spec.scale.palette(root: spec.root, count: 16)
            let hi = Int(byte >> 4)
            let lo = Int(byte & 0x0F)
            let t0 = col * 2 * unit
            let t1 = t0 + unit
            let t2 = t1 + unit
            add(pitch: palette[hi], velocity: 104, channel: 0, start: t0, end: t1, role: .data)
            add(pitch: palette[lo], velocity: 96, channel: 0, start: t1, end: t2, role: .data)

        case .dyad:
            let palette = spec.scale.palette(root: spec.root, count: 32)
            let hi = Int(byte >> 4)
            let lo = Int(byte & 0x0F)
            let start = col * unit
            let end = start + unit
            add(pitch: palette[hi], velocity: 100, channel: 0, start: start, end: end, role: .data)
            add(pitch: palette[16 + lo], velocity: 100, channel: 0, start: start, end: end, role: .data)
        }

        if spec.performance {
            notes.append(contentsOf: PerformanceLayer.notes(
                payload: payload,
                column: col,
                spec: spec,
                ticksPerByte: ticksPerByte,
                idBase: nextID
            ))
        }

        return notes
    }

    func soundingNotes(at time: TimeInterval) -> [EncodedNote] {
        guard let col = playheadColumn(at: time) else { return [] }
        let now = tick(at: time)
        func overlapping(_ list: [EncodedNote]) -> [EncodedNote] {
            list.filter { $0.startTick <= now && now < $0.endTick }
        }
        let data: [EncodedNote]
        switch spec.scheme {
        case .auto, .cluster:
            data = clusterHeldNotes(from: col, to: col, idBase: col * 32)
        case .stream:
            data = streamHeldNotes(from: col, to: col, idBase: col * 32)
        case .dyad:
            data = dyadHeldNotes(from: col, to: col, idBase: col * 32)
        }
        var sounding = overlapping(data)
        let extras = notes(inColumn: col, idBase: col * 32).filter { $0.role != .data && $0.role != .bass }
        sounding.append(contentsOf: overlapping(extras))
        sounding.append(contentsOf: overlapping(bassHeldNotes(from: col, to: col, idBase: col * 32 + 24)))
        if spec.performance {
            let padCol = (col / PerformanceLayer.padBytes) * PerformanceLayer.padBytes
            if padCol != col, payload.indices.contains(padCol) {
                let pads = notes(inColumn: padCol, idBase: padCol * 32).filter { $0.role == .pad }
                sounding.append(contentsOf: overlapping(pads))
            }
        }
        return sounding
    }

    func notes(overlappingFrom start: TimeInterval, to end: TimeInterval) -> [EncodedNote] {
        guard payload.count > 0, ticksPerByte > 0 else { return [] }
        let t0 = tick(at: start)
        let t1 = tick(at: end)
        let col0 = max(0, t0 / ticksPerByte)
        let col1 = min(payload.count - 1, t1 / ticksPerByte)
        guard col0 <= col1 else { return [] }
        let draw0 = spec.performance ? max(0, col0 - PerformanceLayer.padBytes) : col0
        var out: [EncodedNote] = []
        switch spec.scheme {
        case .auto, .cluster:
            out.append(contentsOf: clusterHeldNotes(from: col0, to: col1, idBase: 0))
        case .stream:
            out.append(contentsOf: streamHeldNotes(from: col0, to: col1, idBase: 0))
        case .dyad:
            out.append(contentsOf: dyadHeldNotes(from: col0, to: col1, idBase: 0))
        }
        if spec.feedAudible || spec.performance {
            for col in draw0...col1 {
                let extra = notes(inColumn: col, idBase: (col + 1) * 32).filter {
                    $0.role != .data && $0.role != .bass
                }
                if col < col0 {
                    out.append(contentsOf: extra.filter { $0.role == .pad })
                } else {
                    out.append(contentsOf: extra)
                }
            }
            out.append(contentsOf: bassHeldNotes(from: col0, to: col1, idBase: 80_000))
        }
        return out
    }

    func materializedNotes() -> [EncodedNote] {
        guard !payload.isEmpty else { return [] }
        var out: [EncodedNote]
        switch spec.scheme {
        case .auto, .cluster:
            out = clusterHeldNotes(from: 0, to: payload.count - 1, idBase: 0)
        case .stream:
            out = streamHeldNotes(from: 0, to: payload.count - 1, idBase: 0)
        case .dyad:
            out = dyadHeldNotes(from: 0, to: payload.count - 1, idBase: 0)
        }
        if spec.feedAudible || spec.performance {
            for col in 0..<payload.count {
                out.append(contentsOf: notes(inColumn: col, idBase: out.count).filter {
                    $0.role != .data && $0.role != .bass
                })
            }
            out.append(contentsOf: bassHeldNotes(from: 0, to: payload.count - 1, idBase: out.count))
        }
        return out
    }

    /// Same wire bytes, new mapping / tempo / instrument. Does not recompress.
    func rebaked(spec newSpec: EncodeSpec) -> EncodedSong {
        var stored = newSpec
        stored.compression = spec.compression
        stored.uncompressedCount = spec.uncompressedCount
        stored.sourceByteCount = spec.sourceByteCount
        stored.fileID = self.spec.fileID
        stored.volumeIndex = self.spec.volumeIndex
        stored.volumeCount = self.spec.volumeCount
        stored.volumeOffset = self.spec.volumeOffset
        stored.totalSize = self.spec.totalSize
        stored.fullCRC = self.spec.fullCRC
        if stored.originalName == nil {
            stored.originalName = spec.originalName
        }
        if stored.kind == .text, spec.kind != .text {
            stored.kind = spec.kind
        }
        if stored.scheme == .auto {
            stored.scheme = EncodeEngine.smallestScheme(for: payload, spec: stored)
        }
        let header = EncodeEngine.headerLine(
            spec: stored,
            bytes: payload.count,
            crc: crc,
            originalCount: originalPayload.count
        )
        var copy = self
        copy.spec = stored
        copy.headerLine = header
        if stored.scheme != spec.scheme {
            copy.dataNoteCount = EncodeEngine.countDataNotes(payload: payload, scheme: stored.scheme)
        }
        return copy
    }
}

struct DecodeResult {
    var spec: EncodeSpec
    var payload: Data
    var notes: [EncodedNote]
    var ticksPerQuarter: Int
    var declaredCRC: UInt32
    var actualCRC: UInt32
    var headerLine: String
    var warning: String?

    var crcOK: Bool { declaredCRC == actualCRC }

    var text: String? {
        String(data: payload, encoding: .utf8)
    }

    var song: EncodedSong {
        EncodeEngine.encode(payload: payload, spec: spec)
    }
}

enum GlyphoneError: Error, LocalizedError {
    case notMIDI
    case truncated
    case unsupportedDivision
    case notGlyphone
    case crcMismatch
    case empty
    case decompressionFailed(String)
    case missingVolumes(missing: [Int], total: Int, fileID: String)

    var errorDescription: String? {
        switch self {
        case .notMIDI: return "This is not a Standard MIDI file."
        case .truncated: return "The MIDI file is incomplete."
        case .unsupportedDivision: return "SMPTE time division is not supported."
        case .notGlyphone: return "This MIDI file was not encoded by Glyphone."
        case .crcMismatch: return "Decoded payload failed the CRC check."
        case .empty: return "Nothing to encode."
        case .decompressionFailed(let detail): return "Couldn’t decompress the MIDI payload (\(detail))."
        case .missingVolumes(let missing, let total, let fileID):
            let list = missing.map { String($0) }.joined(separator: ", ")
            return "Missing Glyphone volume\(missing.count == 1 ? "" : "s") \(list) of \(total) (fileid \(fileID))."
        }
    }
}

// MARK: - CRC-32 (ISO 3309 / PNG / ZIP)

enum CRC32 {
    private static let table: [UInt32] = {
        (0..<256).map { i in
            var crc = UInt32(i)
            for _ in 0..<8 {
                crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
            return crc
        }
    }()

    static func hash(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { raw in
            for byte in raw {
                let idx = Int((crc ^ UInt32(byte)) & 0xFF)
                crc = table[idx] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFF_FFFF
    }

    static func hex(_ value: UInt32) -> String {
        String(format: "%08x", value)
    }
}

// MARK: - Note names

typealias NoteName = NoteNames

// MARK: - Engine

enum EncodeEngine {
    static let magic = "GLYPHONE/1"
    static let payloadLimitSingle = 512_000
    static let payloadLimitMultipart = 1_024_000
    static let payloadLimit = payloadLimitSingle

    static func payloadLimit(for spec: EncodeSpec) -> Int {
        spec.trackLayout == .chunks ? payloadLimitMultipart : payloadLimitSingle
    }

    /// Compress first; apply the track-layout ceiling to the **wire** payload.
    /// Prefix the original only if the compressed form still exceeds the limit.
    struct PayloadPlan: Equatable {
        var original: Data
        var wire: Data
        var compression: CompressionKind
        var sourceByteCount: Int?
        var fullOriginalCount: Int
        var fullWireCount: Int

        var isTruncated: Bool { sourceByteCount != nil }
    }

    static func countDataNotes(payload: Data, scheme: Scheme) -> Int {
        switch scheme {
        case .cluster:
            var n = 0
            payload.withUnsafeBytes { raw in
                for byte in raw { n += Int(byte.nonzeroBitCount) }
            }
            return n
        case .stream, .dyad:
            return payload.count * 2
        case .auto:
            return countDataNotes(payload: payload, scheme: .cluster)
        }
    }

    /// MIDI note-on + note-off count the writer would emit for this wire payload.
    static func estimateNoteEvents(_ data: Data, scheme: Scheme, spec: EncodeSpec) -> Int {
        let resolved = scheme == .auto ? .cluster : scheme
        guard !data.isEmpty else { return 0 }
        switch resolved {
        case .cluster:
            let chunk = spec.trackLayout == .chunks ? max(64, spec.chunkBytes) : data.count
            var events = Int(data[data.startIndex].nonzeroBitCount)
            var prev = data[data.startIndex]
            var i = 1
            while i < data.count {
                let byte = data[data.startIndex + i]
                if i % chunk == 0 {
                    events += Int(prev.nonzeroBitCount)
                    events += Int(byte.nonzeroBitCount)
                } else {
                    events += Int((prev ^ byte).nonzeroBitCount)
                }
                prev = byte
                i += 1
            }
            events += Int(prev.nonzeroBitCount)
            if spec.feedAudible { events += 2 * data.count }
            return events
        case .stream:
            let pal = spec.scale.palette(root: spec.root, count: 16)
            let chunk = spec.trackLayout == .chunks ? max(64, spec.chunkBytes) : data.count
            var events = 0
            var prevLo: UInt8?
            for (index, byte) in data.enumerated() {
                // Each data track starts cold, so a hold cannot cross a chunk boundary.
                if index > 0, index % chunk == 0 {
                    events += 1
                    prevLo = nil
                }
                let hi = pal[Int(byte >> 4)]
                let lo = pal[Int(byte & 0x0F)]
                if let prev = prevLo {
                    if prev != hi { events += 2 }
                } else {
                    events += 1
                }
                if hi != lo { events += 2 }
                prevLo = lo
            }
            events += 1
            return events
        case .dyad:
            let pal = spec.scale.palette(root: spec.root, count: 32)
            let chunk = spec.trackLayout == .chunks ? max(64, spec.chunkBytes) : data.count
            var events = 0
            var prev: (UInt8, UInt8)?
            for (index, byte) in data.enumerated() {
                if index > 0, index % chunk == 0 {
                    events += 2
                    prev = nil
                }
                let low = pal[Int(byte >> 4)]
                let high = pal[16 + Int(byte & 0x0F)]
                if let last = prev {
                    if last.0 != low { events += 2 }
                    if last.1 != high { events += 2 }
                } else {
                    events += 2
                }
                prev = (low, high)
            }
            events += 2
            return events
        case .auto:
            return estimateNoteEvents(data, scheme: .cluster, spec: spec)
        }
    }

    static func smallestScheme(for data: Data, spec: EncodeSpec) -> Scheme {
        var best: Scheme = .cluster
        var bestCount = Int.max
        for scheme in Scheme.mappingCases {
            let n = estimateNoteEvents(data, scheme: scheme, spec: spec)
            if n < bestCount {
                bestCount = n
                best = scheme
            }
        }
        return best
    }

    /// True when scheme/scale/tempo/etc. can change without recompressing.
    static func canReuseWire(of song: EncodedSong, pickerCompression: CompressionKind, spec: EncodeSpec) -> Bool {
        if pickerCompression != spec.compression { return false }
        if payloadLimit(for: spec) != payloadLimit(for: song.spec) { return false }
        if song.payload.count > payloadLimit(for: spec) { return false }
        switch spec.compression {
        case .auto:
            break
        case .none:
            if song.spec.compression != .none { return false }
        default:
            if spec.compression != song.spec.compression { return false }
        }
        return true
    }

    static func needsVoiceReset(from old: EncodeSpec, to new: EncodeSpec) -> Bool {
        old.scheme != new.scheme
            || old.scale != new.scale
            || old.root != new.root
            || old.unit != new.unit
            || old.rawUnitTicks != new.rawUnitTicks
            || old.program != new.program
            || old.performance != new.performance
            || old.feedAudible != new.feedAudible
    }

    static func plan(_ original: Data, spec: EncodeSpec, skipSlowCompression: Bool = false, limit: Int? = nil) -> PayloadPlan {
        let limit = max(1, limit ?? payloadLimit(for: spec))
        let (fullWire, fullKind) = PayloadCompression.apply(
            original,
            preferred: spec.compression,
            skipSlow: skipSlowCompression
        )
        if fullWire.count <= limit {
            return PayloadPlan(
                original: original,
                wire: fullWire,
                compression: fullKind,
                sourceByteCount: nil,
                fullOriginalCount: original.count,
                fullWireCount: fullWire.count
            )
        }
        let prefix = Data(original.prefix(limit))
        let (preWire, preKind) = PayloadCompression.apply(
            prefix,
            preferred: spec.compression,
            skipSlow: skipSlowCompression
        )
        return PayloadPlan(
            original: prefix,
            wire: preWire,
            compression: preKind,
            sourceByteCount: original.count > prefix.count ? original.count : nil,
            fullOriginalCount: original.count,
            fullWireCount: fullWire.count
        )
    }

    static func encode(text: String, spec: EncodeSpec) -> EncodedSong {
        var copy = spec
        copy.kind = .text
        copy.originalName = nil
        return encode(payload: Data(text.utf8), spec: copy)
    }

    static func encode(payload: Data, spec: EncodeSpec, skipSlowCompression: Bool = false) -> EncodedSong {
        encode(plan: plan(payload, spec: spec, skipSlowCompression: skipSlowCompression), spec: spec)
    }

    static func encode(plan planned: PayloadPlan, spec: EncodeSpec) -> EncodedSong {
        var stored = spec
        stored.compression = planned.compression
        stored.uncompressedCount = planned.compression == .none ? nil : planned.original.count
        if stored.scheme == .auto {
            stored.scheme = smallestScheme(for: planned.wire, spec: stored)
        }
        if let n = planned.sourceByteCount {
            stored.sourceByteCount = n
        } else if let existing = spec.sourceByteCount, existing > planned.original.count {
            stored.sourceByteCount = existing
        } else {
            stored.sourceByteCount = nil
        }
        let crc = CRC32.hash(planned.original)
        let header = headerLine(
            spec: stored,
            bytes: planned.wire.count,
            crc: crc,
            originalCount: planned.original.count
        )
        return EncodedSong(
            spec: stored,
            payload: planned.wire,
            originalPayload: planned.original,
            ticksPerQuarter: EncodeSpec.ticksPerQuarter,
            crc: crc,
            headerLine: header,
            dataNoteCount: countDataNotes(payload: planned.wire, scheme: stored.scheme)
        )
    }

    static func decode(notes: [EncodedNote], spec: EncodeSpec, byteCount: Int, tpq: Int) -> Data {
        guard byteCount > 0 else { return Data() }
        var bytes = [UInt8](repeating: 0, count: byteCount)
        let unit = max(1, spec.unitTicks)
        var buckets: [Int: [EncodedNote]] = [:]
        buckets.reserveCapacity(notes.count)
        for note in notes where note.channel == 0 {
            let slot = note.startTick / unit
            buckets[slot, default: []].append(note)
        }

        func sounding(at tick: Int) -> [EncodedNote] {
            let slot = tick / unit
            var candidates = buckets[slot] ?? []
            if slot > 0, let prev = buckets[slot - 1] {
                candidates.append(contentsOf: prev)
            }
            return candidates.filter { $0.startTick <= tick && tick < $0.endTick }
        }

        switch spec.scheme {
        case .auto, .cluster:
            let palette = spec.scale.palette(root: spec.root, count: 8)
            var pitchToBit: [UInt8: Int] = [:]
            for (bit, pitch) in palette.enumerated() {
                pitchToBit[pitch] = bit
            }
            // Paint every column whose midpoint is covered so held bits
            // (written once and left on) still decode.
            for note in notes where note.channel == 0 {
                guard let bit = pitchToBit[note.pitch] else { continue }
                var i = max(0, (note.startTick - unit / 2) / unit)
                while i < byteCount {
                    let mid = i * unit + unit / 2
                    if mid >= note.endTick { break }
                    if mid >= note.startTick {
                        bytes[i] |= 1 << bit
                    }
                    i += 1
                }
            }

        case .stream:
            let palette = spec.scale.palette(root: spec.root, count: 16)
            var pitchToNib: [UInt8: Int] = [:]
            for (nib, pitch) in palette.enumerated() {
                pitchToNib[pitch] = nib
            }
            let slots = byteCount * 2
            var nibs = [UInt8](repeating: 0, count: slots)
            for note in notes where note.channel == 0 {
                guard let v = pitchToNib[note.pitch] else { continue }
                var slot = max(0, (note.startTick - unit / 2) / unit)
                while slot < slots {
                    let mid = slot * unit + unit / 2
                    if mid >= note.endTick { break }
                    if mid >= note.startTick { nibs[slot] = UInt8(v) }
                    slot += 1
                }
            }
            for i in 0..<byteCount {
                bytes[i] = (nibs[i * 2] << 4) | nibs[i * 2 + 1]
            }

        case .dyad:
            let palette = spec.scale.palette(root: spec.root, count: 32)
            var lowMap: [UInt8: Int] = [:]
            var highMap: [UInt8: Int] = [:]
            for i in 0..<16 {
                lowMap[palette[i]] = i
                highMap[palette[16 + i]] = i
            }
            for note in notes where note.channel == 0 {
                var i = max(0, (note.startTick - unit / 2) / unit)
                while i < byteCount {
                    let mid = i * unit + unit / 2
                    if mid >= note.endTick { break }
                    if mid >= note.startTick {
                        if let v = lowMap[note.pitch] { bytes[i] = (bytes[i] & 0x0F) | UInt8(v << 4) }
                        if let v = highMap[note.pitch] { bytes[i] = (bytes[i] & 0xF0) | UInt8(v) }
                    }
                    i += 1
                }
            }
        }

        return Data(bytes)
    }

    static func headerLine(spec: EncodeSpec, bytes: Int, crc: UInt32, originalCount: Int) -> String {
        var parts: [String] = [
            magic,
            "scheme=\(spec.scheme.rawValue)",
            "scale=\(spec.scale.rawValue)",
            "root=\(spec.root)",
            "unit=\(spec.unitTicks)",
            "program=\(spec.program)",
            "bytes=\(bytes)",
            "crc=\(CRC32.hex(crc))",
            "kind=\(spec.kind.rawValue)",
        ]
        if let name = spec.originalName, !name.isEmpty {
            parts.append("name=\(encodeName(name))")
        }
        if spec.scheme == .cluster {
            parts.append("feed=\(spec.feedAudible ? "audible" : "mute")")
        }
        parts.append("perf=\(spec.performance ? "1" : "off")")
        if spec.compression != .none, spec.compression != .auto {
            parts.append("comp=\(spec.compression.rawValue)")
            parts.append("raw=\(originalCount)")
        }
        if spec.trackLayout == .chunks {
            let chunk = max(64, spec.chunkBytes)
            parts.append("multi=\(chunk)")
            parts.append("parts=\(spec.dataPartCount(wireBytes: bytes))")
        }
        if let source = spec.sourceByteCount, source > originalCount {
            parts.append("truncated=1")
            parts.append("source=\(source)")
        }
        if let vols = spec.volumeCount, vols > 1, let part = spec.volumeIndex {
            if let id = spec.fileID, !id.isEmpty {
                parts.append("fileid=\(id)")
            }
            parts.append("part=\(part)")
            parts.append("vols=\(vols)")
            if let offset = spec.volumeOffset {
                parts.append("offset=\(offset)")
            }
            if let total = spec.totalSize {
                parts.append("totalsize=\(total)")
            }
            parts.append("partcrc=\(CRC32.hex(crc))")
            if let full = spec.fullCRC {
                parts.append("fullcrc=\(CRC32.hex(full))")
            }
        }
        return parts.joined(separator: ";")
    }

    static func parseHeader(_ line: String) -> (spec: EncodeSpec, bytes: Int, crc: UInt32)? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(magic) else { return nil }
        var fields: [String: String] = [:]
        for part in trimmed.split(separator: ";") {
            let item = String(part)
            if item == magic { continue }
            guard let eq = item.firstIndex(of: "=") else { continue }
            let key = String(item[..<eq])
            let value = String(item[item.index(after: eq)...])
            fields[key] = value
        }

        var spec = EncodeSpec()
        if let raw = fields["scheme"], let scheme = Scheme(rawValue: raw), scheme != .auto {
            spec.scheme = scheme
        } else {
            return nil
        }
        if let raw = fields["scale"], let scale = PitchScale(rawValue: raw) {
            spec.scale = scale
        }
        if let raw = fields["root"], let root = Int(raw) {
            spec.root = max(0, min(127, root))
        }
        if let raw = fields["program"], let program = Int(raw) {
            spec.program = UInt8(max(0, min(127, program)))
        }
        if let raw = fields["kind"], let kind = PayloadKind(rawValue: raw) {
            spec.kind = kind
        }
        if let raw = fields["name"] {
            spec.originalName = decodeName(raw)
        }
        if let raw = fields["feed"] {
            spec.feedAudible = raw != "mute"
        } else {
            // Cluster files written before `feed=` existed kept the pulse.
            // Stream and dyad never wrote one, so a missing field stays off.
            spec.feedAudible = spec.scheme == .cluster
        }
        if let raw = fields["perf"] {
            spec.performance = raw != "off" && raw != "0"
        } else {
            spec.performance = false
        }
        if let raw = fields["source"], let n = Int(raw), n >= 0 {
            spec.sourceByteCount = n
        }
        if let raw = fields["comp"] {
            spec.compression = CompressionKind.parse(raw)
        } else {
            spec.compression = .none
        }
        if let raw = fields["raw"], let n = Int(raw), n >= 0 {
            spec.uncompressedCount = n
        }
        if let raw = fields["multi"], let n = Int(raw), n > 0 {
            spec.trackLayout = .chunks
            spec.chunkBytes = max(64, min(n, 65_536))
        } else {
            spec.trackLayout = .single
        }
        if let raw = fields["fileid"], !raw.isEmpty {
            spec.fileID = raw
        }
        if let raw = fields["part"], let n = Int(raw), n > 0 {
            spec.volumeIndex = n
        }
        if let raw = fields["vols"] ?? fields["nparts"], let n = Int(raw), n > 0 {
            spec.volumeCount = n
        } else if spec.fileID != nil, spec.trackLayout != .chunks, let raw = fields["parts"], let n = Int(raw), n > 0 {
            spec.volumeCount = n
        }
        if let raw = fields["offset"], let n = Int(raw), n >= 0 {
            spec.volumeOffset = n
        }
        if let raw = fields["totalsize"], let n = Int(raw), n >= 0 {
            spec.totalSize = n
        }
        if let raw = fields["fullcrc"], let n = UInt32(raw, radix: 16) {
            spec.fullCRC = n
        }
        if let raw = fields["unit"], let unitTicks = Int(raw), unitTicks > 0 {
            spec.setUnitTicks(unitTicks)
        }
        guard let bytesRaw = fields["bytes"], let bytes = Int(bytesRaw), bytes >= 0 else { return nil }
        guard let crcRaw = fields["crc"], let crc = UInt32(crcRaw, radix: 16) else { return nil }
        return (spec, bytes, crc)
    }

    static func encodeName(_ name: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: ".-_")
        return name.addingPercentEncoding(withAllowedCharacters: allowed) ?? name
    }

    static func decodeName(_ raw: String) -> String {
        raw.removingPercentEncoding ?? raw
    }

    // MARK: - Self-test

    static func runSelfTest() -> String {
        var failures: [String] = []

        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            if !ok {
                failures.append(detail.isEmpty ? name : "\(name): \(detail)")
            }
        }

        for scale in PitchScale.allCases {
            for count in [8, 16, 32] {
                for root in [0, 12, 36, 48, 60, 72, 100, 120, 127] {
                    let palette = scale.palette(root: root, count: count)
                    check(
                        "palette size \(scale.rawValue) root=\(root) n=\(count)",
                        palette.count == count,
                        "got \(palette.count)"
                    )
                    check(
                        "palette unique \(scale.rawValue) root=\(root) n=\(count)",
                        Set(palette).count == palette.count
                    )
                }
            }
        }

        let samples: [Data] = [
            Data(),
            Data("Hello, Glyphone!".utf8),
            Data("The quick brown fox jumps over the lazy dog.".utf8),
            Data("こんにちは 𝄞 café — naïve".utf8),
            Data((0...255).map { UInt8($0) }),
            Data(repeating: 0, count: 64),
            Data(repeating: 0xFF, count: 64),
            Data("A".utf8),
        ]

        for scheme in Scheme.mappingCases {
            for scale in PitchScale.allCases {
                var spec = EncodeSpec()
                spec.scheme = scheme
                spec.scale = scale
                spec.root = 48
                spec.program = 11
                spec.unit = .sixteenth
                spec.tempoBPM = 96
                spec.kind = .text
                spec.compression = .none

                for sample in samples {
                    let song = encode(payload: sample, spec: spec)
                    let rebuilt = decode(notes: song.materializedNotes(), spec: spec, byteCount: sample.count, tpq: song.ticksPerQuarter)
                    check(
                        "roundtrip \(scheme.rawValue)/\(scale.rawValue) n=\(sample.count)",
                        rebuilt == sample
                    )

                    let midi = MIDICodec.write(song: song)
                    do {
                        let decoded = try MIDICodec.read(data: midi)
                        check(
                            "midi \(scheme.rawValue)/\(scale.rawValue) n=\(sample.count)",
                            decoded.payload == sample,
                            "payload mismatch"
                        )
                        check(
                            "crc \(scheme.rawValue)/\(scale.rawValue) n=\(sample.count)",
                            decoded.crcOK
                        )
                        check(
                            "scheme preserved",
                            decoded.spec.scheme == scheme
                        )
                        check(
                            "scale preserved",
                            decoded.spec.scale == scale
                        )
                    } catch {
                        check("midi parse \(scheme.rawValue)/\(scale.rawValue)", false, "\(error)")
                    }
                }
            }
        }

        var fileSpec = EncodeSpec()
        fileSpec.scheme = .stream
        fileSpec.kind = .file
        fileSpec.originalName = "résumé photo.png"
        let filePayload = Data("PNG-FAKE".utf8)
        let fileSong = encode(payload: filePayload, spec: fileSpec)
        do {
            let decoded = try MIDICodec.read(data: MIDICodec.write(song: fileSong))
            check("file name", decoded.spec.originalName == "résumé photo.png")
            check("file kind", decoded.spec.kind == .file)
            check("file payload", decoded.payload == filePayload)
        } catch {
            check("file roundtrip", false, "\(error)")
        }

        var fat = EncodeSpec()
        fat.compression = .none
        fat.performance = true
        fat.feedAudible = true
        var slim = fat
        slim.compression = .auto
        slim.performance = false
        slim.feedAudible = false
        let repeatedA = Data(repeating: 0x41, count: 2_000)
        let fatMIDI = MIDICodec.write(song: encode(payload: repeatedA, spec: fat))
        let slimMIDI = MIDICodec.write(song: encode(payload: repeatedA, spec: slim))
        check("compact midi smaller", slimMIDI.count * 4 < fatMIDI.count)
        do {
            let back = try MIDICodec.read(data: slimMIDI)
            check("compact midi roundtrip", back.payload == repeatedA)
        } catch {
            check("compact midi", false, "\(error)")
        }

        var nameSpec = EncodeSpec()
        nameSpec.compression = .lzma
        nameSpec.performance = false
        let lzmaName = ExportName.midi(text: "Wit Wisdom", fileName: nil, spec: nameSpec, truncated: false)
        check("export name lzma", lzmaName.contains("lzma") && !lzmaName.contains("zlib"))
        var liveAuto = EncodeSpec()
        liveAuto.compression = .auto
        liveAuto.performance = false
        let corpus = Data((0..<8_000).map { UInt8(($0 * 13 + 32) % 180) })
        let skipped = encode(payload: corpus, spec: liveAuto, skipSlowCompression: true)
        let fullAuto = encode(payload: corpus, spec: liveAuto, skipSlowCompression: false)
        let written = MIDICodec.write(song: fullAuto)
        do {
            let decoded = try MIDICodec.read(data: written)
            check("header matches export codec", decoded.spec.compression == fullAuto.spec.compression)
        } catch {
            check("header matches export codec", false, "\(error)")
        }
        check(
            "export name matches bytes",
            ExportName.midi(text: "Wit Wisdom", fileName: nil, spec: fullAuto.spec, truncated: false)
                .contains(fullAuto.spec.compression.rawValue)
                || fullAuto.spec.compression == .none
        )
        _ = skipped

        check("crc32 ieee", CRC32.hash(Data("123456789".utf8)) == 0xCBF4_3926)
        check("not midi", (try? MIDICodec.read(data: Data("nope".utf8))) == nil)
        check("note C4", NoteName.parse("C4") == 60)
        check("note A#3", NoteName.parse("A#3") == 58)
        check("header parse", EncodeEngine.parseHeader(fileSong.headerLine) != nil)

        let follow = encode(text: "ABCD", spec: EncodeSpec())
        check("playhead start", follow.playheadColumn(at: 0) == 0)
        check("playhead end", follow.playheadColumn(at: max(0, follow.durationSeconds - 0.0001)) == 3)
        let midCol2 = EncodedNote.seconds(
            tick: follow.spec.unitTicks * 2 + follow.spec.unitTicks / 2,
            tempoBPM: follow.spec.tempoBPM,
            tpq: follow.ticksPerQuarter
        )
        check("playhead mid", follow.playheadColumn(at: midCol2) == 2)
        check(
            "playhead text",
            PlayheadMap.offset(
                displayed: "ABCD",
                original: Data("ABCD".utf8),
                compressed: false,
                column: 2,
                time: 0,
                duration: 1
            ) == 2
        )
        check(
            "playhead compressed",
            PlayheadMap.offset(
                displayed: "ABCDEFGH",
                original: Data("ABCDEFGH".utf8),
                compressed: true,
                column: 0,
                time: 0.5,
                duration: 1
            ) == 4
        )
        check(
            "playhead hex",
            PlayheadMap.offset(
                displayed: "48 69 21",
                original: Data([0x48, 0x69, 0x21]),
                compressed: false,
                column: 1,
                time: 0,
                duration: 1
            ) == 3
        )

        check(
            "export hello",
            ExportName.midi(text: "Hello, MIDI.", fileName: nil, spec: EncodeSpec(), truncated: false)
                == "Hello-MIDI-auto-pentatonic-C3-16th-acoustic-grand-piano.mid"
        )
        check(
            "export markdown",
            ExportName.stemFromText("# Glyphone\n\nA native macOS app") == "Glyphone"
        )
        check(
            "export file prefix",
            ExportName.midi(text: "", fileName: "résumé photo.png", spec: EncodeSpec(), truncated: true)
                .hasPrefix("résumé-photo-prefix-auto-")
        )
        var silent = EncodeSpec()
        silent.scheme = .cluster
        silent.feedAudible = false
        silent.performance = false
        check(
            "export silent",
            ExportName.midi(text: "A", fileName: nil, spec: silent, truncated: false)
                .contains("silentfeed")
                && !ExportName.midi(text: "A", fileName: nil, spec: silent, truncated: false).contains("perf")
        )

        var muteSpec = EncodeSpec()
        muteSpec.scheme = .cluster
        muteSpec.feedAudible = false
        let muteSong = encode(payload: Data([0x00, 0xFF]), spec: muteSpec)
        var holdSpec = EncodeSpec()
        holdSpec.scheme = .cluster
        holdSpec.compression = .none
        holdSpec.performance = false
        holdSpec.feedAudible = false
        let held = Data(repeating: 0x61, count: 400)
        let mixed = Data((0..<400).map { UInt8($0 & 0xFF) })
        let heldMIDI = MIDICodec.write(song: encode(payload: held, spec: holdSpec))
        let mixedMIDI = MIDICodec.write(song: encode(payload: mixed, spec: holdSpec))
        check("cluster hold smaller", heldMIDI.count < mixedMIDI.count)
        do {
            let decoded = try MIDICodec.read(data: heldMIDI)
            check("cluster hold roundtrip", decoded.payload == held)
        } catch {
            check("cluster hold midi", false, "\(error)")
        }
        let liveHold = encode(payload: held, spec: holdSpec)
        let drawn = liveHold.notes(overlappingFrom: 0, to: liveHold.durationSeconds).filter { $0.role == .data }
        check("cluster live hold count", drawn.count == 3)
        check(
            "cluster live hold length",
            drawn.allSatisfy { $0.endTick - $0.startTick == 400 * holdSpec.unitTicks }
        )
        var autoSpec = EncodeSpec()
        autoSpec.scheme = .auto
        autoSpec.compression = .none
        autoSpec.performance = false
        autoSpec.feedAudible = false
        let sticky = Data(repeating: 0x01, count: 400)
        let autoHeld = encode(payload: sticky, spec: autoSpec)
        check("auto prefers cluster on held bits", autoHeld.spec.scheme == .cluster)
        check(
            "cluster estimate lowest",
            estimateNoteEvents(sticky, scheme: .cluster, spec: autoSpec)
                < estimateNoteEvents(sticky, scheme: .stream, spec: autoSpec)
                && estimateNoteEvents(sticky, scheme: .cluster, spec: autoSpec)
                < estimateNoteEvents(sticky, scheme: .dyad, spec: autoSpec)
        )

        check("mute header", muteSong.headerLine.contains("feed=mute"))
        do {
            let decoded = try MIDICodec.read(data: MIDICodec.write(song: muteSong))
            check("mute payload", decoded.payload == Data([0x00, 0xFF]))
            check("mute flag", decoded.spec.feedAudible == false)
        } catch {
            check("mute midi", false, "\(error)")
        }

        var prefixSpec = EncodeSpec()
        prefixSpec.sourceByteCount = 1_000_000
        let prefixSong = encode(payload: Data("hello".utf8), spec: prefixSpec)
        check("truncated flag", prefixSong.isTruncated)
        check("truncated header", prefixSong.headerLine.contains("truncated=1") && prefixSong.headerLine.contains("source=1000000"))
        do {
            let decoded = try MIDICodec.read(data: MIDICodec.write(song: prefixSong))
            check("truncated decode", decoded.spec.sourceByteCount == 1_000_000)
            check("truncated bytes", decoded.payload.count == 5)
        } catch {
            check("truncated midi", false, "\(error)")
        }

        let dense = Data(repeating: 0xFF, count: 2_048)
        var denseSpec = EncodeSpec()
        denseSpec.scheme = .cluster
        denseSpec.compression = .none
        let denseSong = encode(payload: dense, spec: denseSpec)
        check("dense note count", denseSong.dataNoteCount == 2_048 * 8)

        var zipSpec = EncodeSpec()
        zipSpec.compression = .auto
        zipSpec.performance = false
        let repeated = Data(repeating: 0x41, count: 2_000)
        let zipped = encode(payload: repeated, spec: zipSpec)
        check("compress shrank", zipped.payload.count < repeated.count, "wire=\(zipped.payload.count)")
        check("compress not auto", zipped.spec.compression != .auto && zipped.spec.compression != .none)
        check("compress crc original", zipped.crc == CRC32.hash(repeated))
        do {
            let decoded = try MIDICodec.read(data: MIDICodec.write(song: zipped))
            check("compress roundtrip", decoded.payload == repeated)
            check("compress codec stored", decoded.spec.compression == zipped.spec.compression)
            check("compress crc ok", decoded.crcOK)
        } catch {
            check("compress midi", false, "\(error)")
        }
        var offSpec = EncodeSpec()
        offSpec.compression = .none
        offSpec.performance = false
        let rawSong = encode(payload: repeated, spec: offSpec)
        check("compress off raw", rawSong.payload == repeated)
        do {
            let decoded = try MIDICodec.read(data: MIDICodec.write(song: rawSong))
            check("compress off roundtrip", decoded.payload == repeated)
            check("compress off none", decoded.spec.compression == .none)
        } catch {
            check("compress off midi", false, "\(error)")
        }

        var multiSpec = EncodeSpec()
        multiSpec.performance = false
        multiSpec.compression = .none
        multiSpec.trackLayout = .chunks
        multiSpec.chunkBytes = 256
        let multiPayload = Data((0..<1_000).map { UInt8($0 & 0xFF) })
        let multiSong = encode(payload: multiPayload, spec: multiSpec)
        check("limit single", payloadLimit(for: EncodeSpec()) == payloadLimitSingle)
        var multiLimitSpec = EncodeSpec()
        multiLimitSpec.trackLayout = .chunks
        check("limit multi", payloadLimit(for: multiLimitSpec) == payloadLimitMultipart)

        var wireSpec = EncodeSpec()
        wireSpec.compression = .auto
        wireSpec.performance = false
        wireSpec.trackLayout = .chunks
        let bulky = Data(repeating: 0x41, count: 1_200_000)
        let fitted = encode(payload: bulky, spec: wireSpec)
        check("wire ceiling keeps full original", fitted.originalPayload.count == bulky.count)
        check("wire ceiling under multipart", fitted.payload.count <= payloadLimitMultipart)
        check("wire ceiling not truncated", !fitted.isTruncated)
        var rawBig = EncodeSpec()
        rawBig.compression = .none
        rawBig.performance = false
        rawBig.trackLayout = .chunks
        let cut = encode(payload: bulky, spec: rawBig)
        check("incompressible prefixes", cut.originalPayload.count == payloadLimitMultipart && cut.isTruncated)
        var rawSingle = EncodeSpec()
        rawSingle.compression = .none
        rawSingle.performance = false
        let cutSingle = encode(payload: bulky, spec: rawSingle)
        check("incompressible single prefixes", cutSingle.originalPayload.count == payloadLimitSingle && cutSingle.isTruncated)

        let packed = FolderArchive.Packed(
            rootName: "demo",
            entries: [
                .init(relativePath: "readme.txt", data: Data("hello".utf8)),
                .init(relativePath: "src/a.bin", data: Data([0, 1, 2, 3])),
            ]
        )
        let blob = FolderArchive.pack(packed)
        do {
            let unpacked = try FolderArchive.unpack(blob)
            check("archive files", unpacked.entries.count == 2 && unpacked.rootName == "demo")
            check("archive bytes", unpacked.entries[0].data == Data("hello".utf8))
            check("archive path", unpacked.entries[1].relativePath == "src/a.bin")
            let preview = FolderArchive.contentsText(unpacked)
            check("archive preview data", preview.contains("hello") && preview.contains("00 01 02 03"))
            check("archive preview not names", !preview.contains("readme.txt") && !preview.hasPrefix("Archive:"))
        } catch {
            check("archive pack", false, "\(error)")
        }
        check("archive unsafe", FolderArchive.isSafeRelativePath("../etc/passwd") == false)

        var salvageSpec = EncodeSpec()
        salvageSpec.scheme = .dyad
        salvageSpec.scale = .pentatonic
        salvageSpec.root = 48
        salvageSpec.performance = false
        salvageSpec.compression = .none
        salvageSpec.kind = .archive
        let salvageBlob = FolderArchive.pack(packed)
        let salvageSong = encode(payload: salvageBlob, spec: salvageSpec)
        var stripped = MIDICodec.write(song: salvageSong)
        if let range = stripped.range(of: Data(EncodeEngine.magic.utf8)) {
            stripped.replaceSubrange(range, with: Data(repeating: 0x58, count: EncodeEngine.magic.utf8.count))
        }
        do {
            let report = try MIDISalvage.salvage(data: stripped)
            check("salvage inferred", report.inferred)
            check("salvage scheme", report.result.spec.scheme == .dyad)
            let round = try FolderArchive.unpack(report.result.payload)
            check("salvage archive", round.entries.count == 2 && round.entries[0].data == Data("hello".utf8))
        } catch {
            check("salvage headerless", false, "\(error)")
        }
        let salvageCut = Data(stripped.prefix(max(64, stripped.count * 4 / 5)))
        do {
            let report = try MIDISalvage.salvage(data: salvageCut)
            check("salvage truncated nonempty", !report.result.payload.isEmpty)
        } catch {
            check("salvage truncated", false, "\(error)")
        }
        var archSpec = EncodeSpec()
        archSpec.kind = .archive
        archSpec.performance = false
        let archSong = encode(payload: blob, spec: archSpec)
        do {
            let decoded = try MIDICodec.read(data: MIDICodec.write(song: archSong))
            check("archive midi kind", decoded.spec.kind == .archive)
            let round = try FolderArchive.unpack(decoded.payload)
            check("archive midi files", round.entries.count == 2)
        } catch {
            check("archive midi", false, "\(error)")
        }
        do {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("glyphone-archive-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tmp) }
            try FileManager.default.createDirectory(
                at: tmp.appendingPathComponent("src", isDirectory: true),
                withIntermediateDirectories: true
            )
            try Data("hello".utf8).write(to: tmp.appendingPathComponent("readme.txt"))
            try Data([0, 1, 2, 3]).write(to: tmp.appendingPathComponent("src/a.bin"))
            try Data("junk".utf8).write(to: tmp.appendingPathComponent(".DS_Store"))
            let collected = try FolderArchive.collect(from: tmp)
            check("collect files", collected.entries.count == 2)
            check("collect skip junk", collected.entries.allSatisfy { $0.relativePath != ".DS_Store" })
            check("collect nested", collected.entries.contains { $0.relativePath == "src/a.bin" })
            let out = FileManager.default.temporaryDirectory
                .appendingPathComponent("glyphone-extract-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: out) }
            try FolderArchive.extract(collected, to: out)
            let restored = try Data(contentsOf: out
                .appendingPathComponent(collected.rootName)
                .appendingPathComponent("readme.txt"))
            check("extract bytes", restored == Data("hello".utf8))
            let a = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("a.txt")
            let b = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("b.txt")
            try Data("one".utf8).write(to: a)
            try Data("two".utf8).write(to: b)
            defer {
                try? FileManager.default.removeItem(at: a)
                try? FileManager.default.removeItem(at: b)
            }
            let multi = try FolderArchive.collect(fromURLs: [a, b])
            check("multi drop root", multi.rootName == "drop" && multi.entries.count == 2)
        } catch {
            check("archive folder", false, "\(error)")
        }
        check("multi parts", multiSong.dataPartCount == 4)
        check("multi header", multiSong.headerLine.contains("multi=256") && multiSong.headerLine.contains("parts=4"))
        do {
            let midi = MIDICodec.write(song: multiSong)
            check("multi ntrks", midi.count > 12 && midi[10] == 0 && midi[11] == 5, "ntrks=\(Int(midi[10]) << 8 | Int(midi[11]))")
            let decoded = try MIDICodec.read(data: midi)
            check("multi roundtrip", decoded.payload == multiPayload)
            check("multi layout", decoded.spec.trackLayout == .chunks && decoded.spec.chunkBytes == 256)
        } catch {
            check("multi midi", false, "\(error)")
        }
        do {
            let decoded = try MIDICodec.read(data: MIDICodec.write(song: denseSong))
            check("dense roundtrip", decoded.payload == dense)
        } catch {
            check("dense midi", false, "\(error)")
        }

        var withPerf = EncodeSpec()
        withPerf.performance = true
        var noPerf = EncodeSpec()
        noPerf.performance = false
        let text = Data("Line one.\nLine two!\n\nNext section.".utf8)
        do {
            let on = try MIDICodec.read(data: MIDICodec.write(song: encode(payload: text, spec: withPerf)))
            let off = try MIDICodec.read(data: MIDICodec.write(song: encode(payload: text, spec: noPerf)))
            check("perf payload", on.payload == text && off.payload == text)
            check("perf header on", on.spec.performance)
            check("perf header off", !off.spec.performance)
            let onMIDI = MIDICodec.write(song: encode(payload: text, spec: withPerf))
            check("perf three tracks", onMIDI.count > 20 && onMIDI[10] == 0 && onMIDI[11] == 3)
            let offMIDI = MIDICodec.write(song: encode(payload: text, spec: noPerf))
            check("perf two tracks", offMIDI[10] == 0 && offMIDI[11] == 2)
        } catch {
            check("perf roundtrip", false, "\(error)")
        }

        var volSpec = EncodeSpec()
        volSpec.compression = .none
        volSpec.performance = false
        volSpec.feedAudible = false
        volSpec.fileID = "deadbeef"
        volSpec.volumeIndex = 2
        volSpec.volumeCount = 6
        volSpec.volumeOffset = 100
        volSpec.totalSize = 300
        volSpec.fullCRC = 0xABCD_1234
        let volSong = encode(payload: Data(repeating: 1, count: 50), spec: volSpec)
        check("volume header fileid", volSong.headerLine.contains("fileid=deadbeef"))
        check("volume header part", volSong.headerLine.contains("part=2") && volSong.headerLine.contains("vols=6"))
        check("volume header offset", volSong.headerLine.contains("offset=100") && volSong.headerLine.contains("totalsize=300"))
        check("volume header crcs", volSong.headerLine.contains("partcrc=") && volSong.headerLine.contains("fullcrc=abcd1234"))
        check("volume header not parts=", !volSong.headerLine.contains(";parts=") && !volSong.headerLine.hasSuffix("parts=6"))
        do {
            let decoded = try MIDICodec.read(data: MIDICodec.write(song: volSong))
            check("volume decode index", decoded.spec.volumeIndex == 2 && decoded.spec.volumeCount == 6)
            check("volume decode fileid", decoded.spec.fileID == "deadbeef")
            check("volume decode offset", decoded.spec.volumeOffset == 100 && decoded.spec.totalSize == 300)
            check("volume decode is part", decoded.spec.isVolumePart)
        } catch {
            check("volume midi", false, "\(error)")
        }
        let aliasHeader = "GLYPHONE/1;scheme=cluster;scale=pentatonic;root=48;unit=120;program=0;bytes=50;crc=00000000;kind=file;fileid=cafebabe;part=1;parts=3;offset=0;totalsize=150"
        if let parsed = parseHeader(aliasHeader) {
            check("volume parts alias", parsed.spec.volumeCount == 3 && parsed.spec.fileID == "cafebabe")
        } else {
            check("volume parts alias parse", false)
        }
        check("volume filename", GlyphoneVolume.fileName(stem: "Archive", index: 2, total: 6) == "Archive.glyph-002.mid")
        check("volume filename wide", GlyphoneVolume.fileName(stem: "A", index: 12, total: 1000) == "A.glyph-0012.mid")
        check(
            "volume export stem",
            GlyphoneVolume.exportStem(from: URL(fileURLWithPath: "/tmp/Archive.glyph-001.mid")) == "Archive"
                && GlyphoneVolume.exportStem(from: URL(fileURLWithPath: "/tmp/Archive.mid")) == "Archive"
        )
        let rawVol = Data((0..<300).map { UInt8($0 & 0xFF) })
        var splitSpec = EncodeSpec()
        splitSpec.compression = .none
        splitSpec.performance = false
        splitSpec.feedAudible = false
        splitSpec.scheme = .stream
        let split = GlyphoneVolume.encode(rawVol, spec: splitSpec, volumeSize: 100)
        check("volume split count", split.count == 3)
        check("volume split headers", split.enumerated().allSatisfy { index, song in
            song.spec.volumeIndex == index + 1
                && song.spec.volumeCount == 3
                && song.spec.volumeOffset == index * 100
                && song.spec.totalSize == 300
                && song.headerLine.contains("fileid=")
                && song.originalPayload.count == 100
        })
        do {
            let decodedParts = try split.map { try MIDICodec.read(data: MIDICodec.write(song: $0)) }
            let assembled = try GlyphoneVolume.assemble(decodedParts)
            check("volume assemble", assembled.payload == rawVol)
            check("volume assemble crc", assembled.crcOK)
            check("volume assemble not part", !assembled.spec.isVolumePart)
            check("volume assemble uncompressed", assembled.spec.compression == .none)
            do {
                _ = try GlyphoneVolume.assemble([decodedParts[0], decodedParts[2]])
                check("volume missing throws", false)
            } catch let error as GlyphoneError {
                if case .missingVolumes(let missing, let total, _) = error {
                    check("volume missing", missing == [2] && total == 3)
                    check(
                        "volume missing text",
                        GlyphoneVolume.missingDescription(error)?.contains("Missing 2") == true
                    )
                } else {
                    check("volume missing case", false, "\(error)")
                }
            }
        } catch {
            check("volume split roundtrip", false, "\(error)")
        }
        let zeros = Data(repeating: 0, count: 300)
        var autoVol = EncodeSpec()
        autoVol.compression = .auto
        autoVol.performance = false
        let one = GlyphoneVolume.encode(zeros, spec: autoVol, volumeSize: 100)
        check("volume compressible stays one", one.count == 1 && !one[0].spec.isVolumePart)
        check("volume export name", ExportName.volume(text: "", fileName: "Archive.zip", spec: splitSpec, index: 1, total: 3) == "Archive.glyph-001.mid")

        check("unit parse 32nd", NoteUnit.parse("32nd") == .thirtySecond)
        check("unit parse thirty-second", NoteUnit.parse("thirty-second") == .thirtySecond)
        check("unit parse 8th", NoteUnit.parse("8th") == .eighth)
        check("unit parse Quarter", NoteUnit.parse("Quarter") == .quarter)
        check("unit parse 1/16", NoteUnit.parse("1/16") == .sixteenth)
        check("unit parse 480", NoteUnit.parse("480") == .quarter)
        check("unit parse 128th", NoteUnit.parse("128th") == .hundredTwentyEighth)
        check("unit parse 64th", NoteUnit.parse("64th") == .sixtyFourth)
        check("unit parse 16th triplet", NoteUnit.parse("16th triplet") == .sixteenthTriplet)
        check("unit parse 8t", NoteUnit.parse("8t") == .eighthTriplet)
        check("unit parse dotted quarter", NoteUnit.parse("dotted quarter") == .dottedQuarter)
        check("unit parse d16", NoteUnit.parse("d16") == .dottedSixteenth)
        check("unit parse half", NoteUnit.parse("half") == .half)
        check("unit parse whole", NoteUnit.parse("whole") == .whole)
        check("unit parse 1920", NoteUnit.parse("1920") == .whole)
        check("unit parse reject", NoteUnit.parse("triplet") == nil)
        check("unit parse blank", NoteUnit.parse("  ") == nil)
        let gridTicks = NoteUnit.allCases.map { $0.ticks(tpq: EncodeSpec.ticksPerQuarter) }
        check("unit ticks unique", Set(gridTicks).count == gridTicks.count)
        check("unit ticks sorted", gridTicks == gridTicks.sorted())
        check("128th is 15", NoteUnit.hundredTwentyEighth.ticks(tpq: 480) == 15)
        check("64th is 30", NoteUnit.sixtyFourth.ticks(tpq: 480) == 30)
        check("16th triplet is 80", NoteUnit.sixteenthTriplet.ticks(tpq: 480) == 80)
        check("8th triplet is 160", NoteUnit.eighthTriplet.ticks(tpq: 480) == 160)
        check("dotted 16th is 180", NoteUnit.dottedSixteenth.ticks(tpq: 480) == 180)
        check("dotted 8th is 360", NoteUnit.dottedEighth.ticks(tpq: 480) == 360)
        check("dotted quarter is 720", NoteUnit.dottedQuarter.ticks(tpq: 480) == 720)
        check("half is 960", NoteUnit.half.ticks(tpq: 480) == 960)
        check("whole is 1920", NoteUnit.whole.ticks(tpq: 480) == 1920)
        check("legacy 60 is 32nd", NoteUnit.matching(ticks: 60, tpq: 480) == .thirtySecond)
        check("legacy 120 is 16th", NoteUnit.matching(ticks: 120, tpq: 480) == .sixteenth)
        check("legacy 240 is 8th", NoteUnit.matching(ticks: 240, tpq: 480) == .eighth)
        check("legacy 480 is quarter", NoteUnit.matching(ticks: 480, tpq: 480) == .quarter)

        var gridDuration: [NoteUnit: Int] = [:]
        let gridSample = Data([0x00, 0x48, 0x69, 0xFF])
        for unit in NoteUnit.allCases {
            for scheme in Scheme.mappingCases {
                var gridSpec = EncodeSpec()
                gridSpec.scheme = scheme
                gridSpec.unit = unit
                gridSpec.compression = .none
                gridSpec.scale = .pentatonic
                gridSpec.root = 48
                let song = encode(payload: gridSample, spec: gridSpec)
                check(
                    "unit ticks \(unit.rawValue)",
                    song.spec.unitTicks == unit.ticks(tpq: EncodeSpec.ticksPerQuarter)
                )
                check(
                    "unit header \(scheme.rawValue)/\(unit.rawValue)",
                    song.headerLine.contains("unit=\(song.spec.unitTicks)")
                )
                do {
                    let decoded = try MIDICodec.read(data: MIDICodec.write(song: song))
                    check(
                        "unit roundtrip \(scheme.rawValue)/\(unit.rawValue)",
                        decoded.payload == gridSample && decoded.spec.unit == unit
                    )
                } catch {
                    check("unit midi \(scheme.rawValue)/\(unit.rawValue)", false, "\(error)")
                }
                if scheme == .cluster {
                    gridDuration[unit] = song.durationTicks
                }
            }
        }
        if let fine = gridDuration[.thirtySecond], let coarse = gridDuration[.quarter] {
            check("quarter spans eight 32nds", coarse == fine * 8 && fine > 0)
        } else {
            check("grid durations", false)
        }
        if let quarterSpan = gridDuration[.quarter], let wholeSpan = gridDuration[.whole] {
            check("whole spans four quarters", wholeSpan == quarterSpan * 4 && quarterSpan > 0)
        } else {
            check("whole duration", false)
        }
        var feedSpec = EncodeSpec()
        feedSpec.scheme = .cluster
        feedSpec.unit = .hundredTwentyEighth
        feedSpec.feedAudible = true
        feedSpec.compression = .none
        let feedSong = encode(payload: gridSample, spec: feedSpec)
        do {
            let decoded = try MIDICodec.read(data: MIDICodec.write(song: feedSong))
            check(
                "128th feed roundtrip",
                decoded.payload == gridSample && decoded.spec.unit == .hundredTwentyEighth
            )
        } catch {
            check("128th feed roundtrip", false, "\(error)")
        }

        func expectMargin(_ scheme: Scheme, _ ticks: Int, late: Int, early: Int, trimEnd: Int, trimStart: Int) {
            let margin = ReliabilityProbe.measure(
                scheme: scheme,
                ticks: ticks,
                payload: ReliabilityProbe.hostile(for: scheme),
                spec: EncodeSpec()
            )
            check(
                "margin \(scheme.rawValue) \(ticks)",
                margin.clean
                    && margin.late == late
                    && margin.early == early
                    && margin.trimEnd == trimEnd
                    && margin.trimStart == trimStart,
                "late \(margin.late) early \(margin.early) trimEnd \(margin.trimEnd) trimStart \(margin.trimStart) clean \(margin.clean)"
            )
        }
        expectMargin(.cluster, 120, late: 60, early: 59, trimEnd: 59, trimStart: 60)
        expectMargin(.cluster, 15, late: 7, early: 7, trimEnd: 7, trimStart: 7)
        expectMargin(.cluster, 2, late: 1, early: 0, trimEnd: 0, trimStart: 1)
        expectMargin(.cluster, 1, late: 0, early: 0, trimEnd: 0, trimStart: 0)
        expectMargin(.stream, 120, late: 60, early: 59, trimEnd: 59, trimStart: 60)
        expectMargin(.dyad, 15, late: 7, early: 7, trimEnd: 7, trimStart: 7)
        let oneTick = ReliabilityProbe.measure(
            scheme: .cluster,
            ticks: 1,
            payload: ReliabilityProbe.hostile(for: .cluster),
            spec: EncodeSpec()
        )
        check("1 tick quantize", oneTick.quantizeBad == 2)
        var rawSpec = EncodeSpec()
        rawSpec.scheme = .cluster
        rawSpec.compression = .none
        rawSpec.performance = false
        rawSpec.feedAudible = false
        rawSpec.setUnitTicks(7)
        let sevenSample = ReliabilityProbe.hostile(for: .cluster)
        let sevenSong = encode(payload: sevenSample, spec: rawSpec)
        check("raw unit header", sevenSong.headerLine.contains("unit=7") && sevenSong.spec.unitTicks == 7)
        do {
            let decoded = try MIDICodec.read(data: MIDICodec.write(song: sevenSong))
            check("raw 7 tick roundtrip", decoded.payload == sevenSample && decoded.spec.unitTicks == 7)
        } catch {
            check("raw 7 tick roundtrip", false, "\(error)")
        }
        var namedTicks = EncodeSpec()
        namedTicks.setUnitTicks(120)
        check("120 ticks stays 16th", namedTicks.unit == .sixteenth && namedTicks.rawUnitTicks == nil)

        let unsafePacked = FolderArchive.pack(
            FolderArchive.Packed(
                rootName: "x",
                entries: [
                    .init(relativePath: "../etc/passwd", data: Data("nope".utf8)),
                    .init(relativePath: "ok.txt", data: Data("yes".utf8)),
                ]
            )
        )
        do {
            let unpacked = try FolderArchive.unpack(unsafePacked)
            check(
                "unsafe path skipped",
                unpacked.entries.count == 1
                    && unpacked.entries[0].relativePath == "ok.txt"
                    && unpacked.entries[0].data == Data("yes".utf8)
            )
        } catch {
            check("unsafe path skipped", false, "\(error)")
        }

        do {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("glyphone-dup-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let left = root.appendingPathComponent("left", isDirectory: true)
            let right = root.appendingPathComponent("right", isDirectory: true)
            try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: right, withIntermediateDirectories: true)
            try Data("one".utf8).write(to: left.appendingPathComponent("same.txt"))
            try Data("two".utf8).write(to: right.appendingPathComponent("same.txt"))
            let dup = try FolderArchive.collect(fromURLs: [
                left.appendingPathComponent("same.txt"),
                right.appendingPathComponent("same.txt"),
            ])
            check("duplicate names stay relative", dup.entries.count == 2 && dup.entries.allSatisfy {
                !$0.relativePath.hasPrefix("/") && FolderArchive.isSafeRelativePath($0.relativePath)
            })
            check(
                "duplicate names distinct",
                Set(dup.entries.map(\.relativePath)).count == 2
                    && dup.entries.contains { $0.data == Data("one".utf8) }
                    && dup.entries.contains { $0.data == Data("two".utf8) }
            )
        } catch {
            check("duplicate names", false, "\(error)")
        }

        var streamHold = EncodeSpec()
        streamHold.scheme = .stream
        streamHold.compression = .none
        streamHold.performance = false
        streamHold.feedAudible = false
        let heldZeros = Data(repeating: 0, count: 40)
        let streamSong = encode(payload: heldZeros, spec: streamHold)
        let streamDrawn = streamSong.materializedNotes().filter { $0.role == .data }
        check("stream hold count", streamDrawn.count == 1)
        check(
            "stream hold length",
            streamDrawn.first?.durationTicks == 40 * 2 * streamHold.unitTicks
        )
        check(
            "stream hold decode",
            decode(notes: streamSong.materializedNotes(), spec: streamSong.spec, byteCount: 40, tpq: 480) == heldZeros
        )
        var dyadHold = streamHold
        dyadHold.scheme = .dyad
        let dyadSong = encode(payload: heldZeros, spec: dyadHold)
        let dyadDrawn = dyadSong.materializedNotes().filter { $0.role == .data }
        check("dyad hold count", dyadDrawn.count == 2)
        check(
            "dyad hold length",
            dyadDrawn.allSatisfy { $0.durationTicks == 40 * dyadHold.unitTicks }
        )
        check(
            "dyad hold decode",
            decode(notes: dyadSong.materializedNotes(), spec: dyadSong.spec, byteCount: 40, tpq: 480) == heldZeros
        )
        var chunkHold = streamHold
        chunkHold.trackLayout = .chunks
        chunkHold.chunkBytes = 64
        let chunkZeros = Data(repeating: 0, count: 80)
        let chunkSong = encode(payload: chunkZeros, spec: chunkHold)
        check(
            "stream hold respects chunks",
            chunkSong.materializedNotes().filter { $0.role == .data }.count == 2
        )

        func writtenChannelEvents(_ song: EncodedSong) -> Int {
            MIDICodec.parseLenient(data: MIDICodec.write(song: song)).notes.filter { $0.channel == 0 }.count * 2
        }
        let multiBody = Data((0..<200).map { UInt8($0 & 0xFF) })
        for scheme in Scheme.mappingCases {
            var multi = EncodeSpec()
            multi.scheme = scheme
            multi.compression = .none
            multi.performance = false
            multi.feedAudible = false
            multi.trackLayout = .chunks
            multi.chunkBytes = 64
            let song = encode(payload: multiBody, spec: multi)
            let estimate = estimateNoteEvents(multiBody, scheme: scheme, spec: multi)
            check(
                "multipart estimate \(scheme.rawValue)",
                estimate == writtenChannelEvents(song),
                "estimate \(estimate) written \(writtenChannelEvents(song))"
            )
        }

        let clusterBare = "GLYPHONE/1;scheme=cluster;scale=pentatonic;root=48;unit=120;program=0;bytes=1;crc=00000000"
        let streamBare = "GLYPHONE/1;scheme=stream;scale=pentatonic;root=48;unit=120;program=0;bytes=1;crc=00000000"
        check("legacy cluster feed", parseHeader(clusterBare)?.spec.feedAudible == true)
        check("stream omits feed", parseHeader(streamBare)?.spec.feedAudible == false)

        var slow = EncodeSpec()
        slow.scheme = .cluster
        slow.compression = .none
        slow.tempoBPM = 1
        let slowMIDI = MIDICodec.write(song: encode(payload: Data([0x01]), spec: slow))
        if let marker = slowMIDI.range(of: Data([0xFF, 0x51, 0x03])) {
            let start = marker.upperBound
            let tempoBytes = slowMIDI.subdata(in: start..<(start + 3))
            check("slow tempo clamped", tempoBytes == Data([0xFF, 0xFF, 0xFF]))
        } else {
            check("slow tempo clamped", false, "no tempo meta")
        }

        var shortChunk = EncodeSpec()
        shortChunk.trackLayout = .chunks
        shortChunk.chunkBytes = 32
        check(
            "chunk size floor",
            shortChunk.dataPartCount(wireBytes: 200) == 4,
            "got \(shortChunk.dataPartCount(wireBytes: 200))"
        )

        var perf = EncodeSpec()
        perf.scheme = .cluster
        perf.compression = .none
        perf.performance = true
        perf.feedAudible = false
        let perfShort = encode(payload: Data(repeating: 0x61, count: 10), spec: perf)
        let shortPads = perfShort.materializedNotes().filter { $0.role == .pad }
        check(
            "pad stays inside a short song",
            !shortPads.isEmpty && shortPads.allSatisfy {
                $0.endTick > $0.startTick && $0.endTick <= perfShort.durationTicks
            }
        )
        let perfExact = encode(payload: Data(repeating: 0x61, count: 8), spec: perf)
        let exactPads = perfExact.materializedNotes().filter { $0.role == .pad }
        check(
            "pad fills a whole block",
            !exactPads.isEmpty && exactPads.allSatisfy { $0.durationTicks == 8 * perf.unitTicks }
        )

        if failures.isEmpty {
            return "Self-test passed (\(Scheme.mappingCases.count) schemes × \(PitchScale.allCases.count) scales)"
        }
        return "Self-test FAILED (\(failures.count))\n" + failures.prefix(40).joined(separator: "\n")
    }
}
