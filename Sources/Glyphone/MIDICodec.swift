import AppCore
import MIDICore
import Foundation

enum MIDICodec {
    static func write(song: EncodedSong) -> Data {
        let dataTracks = payloadTracks(song)
        let ntrks = 1 + dataTracks.count + (song.spec.performance ? 1 : 0)
        var data = MIDIFile.header(format: 1, trackCount: UInt16(clamping: ntrks), division: UInt16(clamping: song.ticksPerQuarter))
        MIDIFile.appendTrack(conductorTrack(song), to: &data)
        for track in dataTracks {
            MIDIFile.appendTrack(track, to: &data)
        }
        if song.spec.performance {
            MIDIFile.appendTrack(performanceTrack(song), to: &data)
        }
        return data
    }

    static func read(url: URL) throws -> DecodeResult {
        try FileSupport.withAccess(to: url) { try read(data: Data(contentsOf: url)) }
    }

    struct ParsedMIDI {
        var tpq: Int
        var tempoBPM: Double
        var headerLine: String
        var notes: [EncodedNote]
        var warnings: [String]
        var truncated: Bool
    }

    /// Best-effort SMF parse. Survives truncated tracks, lying chunk lengths, and a missing MThd.
    static func parseLenient(data: Data) -> ParsedMIDI {
        var warnings: [String] = []
        var truncated = false
        var r = MIDIByteCursor(data: data)
        var tpq = EncodeSpec.ticksPerQuarter
        var trackCount = Int.max
        var tempoBPM = 120.0
        var headerLine = ""
        var rawNotes: [RawNote] = []
        var nextID = 0

        if r.remaining >= 14 {
            let magic = r.ascii(4)
            if magic == "MThd" {
                let headerLen = Int(r.u32())
                if headerLen < 6 {
                    truncated = true
                    warnings.append("MIDI header is truncated")
                } else {
                    _ = r.u16()
                    trackCount = Int(r.u16())
                    let divisionRaw = r.u16()
                    if headerLen > 6 { r.skip(headerLen - 6) }
                    if divisionRaw & 0x8000 != 0 {
                        warnings.append("SMPTE division — assuming 480 TPQ")
                    } else if divisionRaw > 0 {
                        tpq = Int(divisionRaw)
                    }
                }
            } else {
                r.offset = data.startIndex
                warnings.append("Missing MThd — scanning for tracks")
            }
        } else {
            truncated = true
            warnings.append("File is too small for a Standard MIDI header")
        }

        var tracksRead = 0
        while r.remaining >= 8, tracksRead < trackCount {
            if r.ascii(4) != "MTrk" {
                r.offset = max(data.startIndex, r.offset - 4)
                guard let pos = r.find("MTrk") else { break }
                r.offset = pos
                _ = r.ascii(4)
                warnings.append("Re-synced to an MTrk chunk")
            }
            let declaredLen = Int(r.u32())
            let available = r.remaining
            if available < declaredLen {
                truncated = true
                warnings.append("Track \(tracksRead + 1) is truncated")
            }
            let trackEnd = r.offset + min(declaredLen, available)

            var tick = 0
            var running: UInt8 = 0
            var open: [UInt16: [(tick: Int, vel: UInt8, id: Int)]] = [:]
            let savedEnd = r.end
            r.end = trackEnd

            trackEvents: while r.offset < trackEnd {
                guard let delta = r.vlq(.glyphoneRecovery) else { break }
                tick += delta
                guard r.offset < trackEnd else { break }
                var status = r.peek()
                if status < 0x80 {
                    guard running >= 0x80 else {
                        truncated = true
                        break
                    }
                    status = running
                } else {
                    _ = r.u8()
                    if status < 0xF0 {
                        running = status
                    } else if status <= 0xF7 {
                        // Sysex and system common cancel running status. Meta (0xFF) does not.
                        running = 0
                    }
                }

                if status == 0xFF {
                    guard let meta = r.u8(), let len = r.vlq(.glyphoneRecovery) else {
                        truncated = true
                        break trackEvents
                    }
                    let payload = r.bytes(len)
                    if payload.count != len {
                        truncated = true
                        break trackEvents
                    }
                    if meta == 0x2F {
                        break
                    } else if meta == 0x51, payload.count == 3 {
                        let us = MIDIFile.tempoValue(payload)
                        if us > 0 {
                            tempoBPM = 60_000_000.0 / Double(us)
                        }
                    } else if meta == 0x01 || meta == 0x03 || meta == 0x06 {
                        let text = String(bytes: payload, encoding: .utf8)
                            ?? String(bytes: payload, encoding: .isoLatin1)
                            ?? ""
                        if text.hasPrefix(EncodeEngine.magic) {
                            headerLine = text
                        }
                    }
                    continue
                }

                if status == 0xF0 || status == 0xF7 {
                    guard let len = r.vlq(.glyphoneRecovery) else {
                        truncated = true
                        break trackEvents
                    }
                    if r.bytes(len).count != len {
                        truncated = true
                        break trackEvents
                    }
                    continue
                }

                if status == 0xF1 || status == 0xF3 {
                    guard r.u8() != nil else {
                        truncated = true
                        break trackEvents
                    }
                    continue
                }
                if status == 0xF2 {
                    guard r.u8() != nil, r.u8() != nil else {
                        truncated = true
                        break trackEvents
                    }
                    continue
                }
                if status == 0xF6 || (status >= 0xF4 && status <= 0xF5) {
                    continue
                }

                let type = status & 0xF0
                let channel = status & 0x0F
                switch type {
                case 0x80, 0x90, 0xA0, 0xB0, 0xE0:
                    guard let d1 = r.u8(), let d2 = r.u8() else {
                        truncated = true
                        break trackEvents
                    }
                    if type == 0x90 || type == 0x80 {
                        let pitch = d1
                        let vel = d2
                        let key = UInt16(channel) << 8 | UInt16(pitch)
                        let isOn = type == 0x90 && vel > 0
                        if isOn {
                            var stack = open[key] ?? []
                            stack.append((tick, vel, nextID))
                            nextID += 1
                            open[key] = stack
                        } else if var stack = open[key], !stack.isEmpty {
                            let started = stack.removeLast()
                            open[key] = stack
                            rawNotes.append(
                                RawNote(
                                    id: started.id,
                                    pitch: pitch,
                                    velocity: started.vel,
                                    channel: channel,
                                    startTick: started.tick,
                                    endTick: max(started.tick + 1, tick)
                                )
                            )
                        }
                    }
                case 0xC0, 0xD0:
                    guard r.u8() != nil else {
                        truncated = true
                        break trackEvents
                    }
                default:
                    break
                }
            }
            r.end = savedEnd

            for (key, stack) in open {
                let channel = UInt8(key >> 8)
                let pitch = UInt8(key & 0xFF)
                for started in stack {
                    rawNotes.append(
                        RawNote(
                            id: started.id,
                            pitch: pitch,
                            velocity: started.vel,
                            channel: channel,
                            startTick: started.tick,
                            endTick: max(started.tick + 1, tick)
                        )
                    )
                }
            }

            r.offset = trackEnd
            tracksRead += 1
        }

        if tracksRead == 0 {
            warnings.append("No MIDI tracks could be read")
        }

        let notes: [EncodedNote] = rawNotes.map { raw in
            EncodedNote(
                id: raw.id,
                pitch: raw.pitch,
                velocity: raw.velocity,
                channel: raw.channel,
                startTick: scaleTick(raw.startTick, from: tpq, to: EncodeSpec.ticksPerQuarter),
                endTick: scaleTick(raw.endTick, from: tpq, to: EncodeSpec.ticksPerQuarter),
                column: -1,
                role: raw.channel == 15 ? .feed : (raw.channel == 0 ? .data : .bass)
            )
        }

        return ParsedMIDI(
            tpq: EncodeSpec.ticksPerQuarter,
            tempoBPM: tempoBPM,
            headerLine: headerLine,
            notes: notes,
            warnings: warnings,
            truncated: truncated
        )
    }

    static func read(data: Data) throws -> DecodeResult {
        let parsedMIDI = parseLenient(data: data)
        let headerLine = parsedMIDI.headerLine
        let tempoBPM = parsedMIDI.tempoBPM
        let notes = parsedMIDI.notes

        guard let parsed = EncodeEngine.parseHeader(headerLine) else {
            throw GlyphoneError.notGlyphone
        }

        var spec = parsed.spec
        spec.tempoBPM = tempoBPM

        let wire = EncodeEngine.decode(
            notes: notes,
            spec: spec,
            byteCount: parsed.bytes,
            tpq: EncodeSpec.ticksPerQuarter
        )
        let payload: Data
        if spec.compression != .none, spec.compression != .auto {
            payload = try PayloadCompression.decompress(
                wire,
                kind: spec.compression,
                expectedSize: spec.uncompressedCount ?? 0
            )
        } else {
            payload = wire
        }
        let actualCRC = CRC32.hash(payload)
        var warning: String?
        if actualCRC != parsed.crc {
            warning = "CRC mismatch — the MIDI may have been edited."
        } else if spec.kind == .text, String(data: payload, encoding: .utf8) == nil {
            warning = "Payload is not valid UTF-8 text."
        }
        if FolderArchive.isArchive(payload) {
            spec.kind = .archive
        }
        if spec.isVolumePart {
            let part = spec.volumeIndex ?? 0
            let vols = spec.volumeCount ?? 0
            let volume = "Volume \(part) of \(vols). Open the other .glyph-NNN.mid files in this set to reconstruct the original."
            warning = warning.map { "\($0) \(volume)" } ?? volume
        } else if let source = spec.sourceByteCount, source > payload.count {
            let prefix = "PREFIX ONLY — this MIDI holds \(payload.count.formatted()) of \(source.formatted()) original bytes. The rest cannot be restored."
            warning = warning.map { "\($0) \(prefix)" } ?? prefix
        }

        return DecodeResult(
            spec: spec,
            payload: payload,
            notes: [],
            ticksPerQuarter: EncodeSpec.ticksPerQuarter,
            declaredCRC: parsed.crc,
            actualCRC: actualCRC,
            headerLine: headerLine,
            warning: warning
        )
    }

    private static func scaleTick(_ tick: Int, from: Int, to: Int) -> Int {
        if from == to { return tick }
        return Int((Double(tick) * Double(to) / Double(max(1, from))).rounded())
    }

    // MARK: - Write helpers

    private static func conductorTrack(_ song: EncodedSong) -> [UInt8] {
        var events: [MIDITimedEvent] = []
        events.append(MIDITimedEvent(tick: 0, order: 0, bytes: MIDIFile.meta(0x03, Array("Glyphone".utf8))))
        events.append(MIDITimedEvent(tick: 0, order: 1, bytes: MIDIFile.meta(0x01, Array(song.headerLine.utf8))))
        let us = min(0xFF_FFFF, max(1, Int((60_000_000.0 / max(1, song.spec.tempoBPM)).rounded())))
        events.append(MIDITimedEvent(tick: 0, order: 2, bytes: MIDIFile.meta(0x51, MIDIFile.tempoPayload(us))))
        events.append(MIDITimedEvent(tick: 0, order: 3, bytes: MIDIFile.meta(0x58, [4, 2, 24, 8])))
        if song.spec.performance {
            for (col, _) in song.payload.enumerated() {
                guard let name = PerformanceLayer.marker(payload: song.payload, column: col),
                      name == "section" || name == "block" else { continue }
                let tick = col * song.ticksPerByte
                events.append(MIDITimedEvent(tick: tick, order: 5, bytes: MIDIFile.meta(0x06, Array(name.utf8))))
            }
        }
        events.append(MIDITimedEvent(tick: song.durationTicks, order: 9, bytes: MIDIFile.meta(0x2F, [])))
        var writer = MIDITrackWriter(encoding: .running)
        writer.emitSorted(events)
        return writer.bytes
    }

    private static func performanceTrack(_ song: EncodedSong) -> [UInt8] {
        var w = MIDITrackWriter(encoding: .running)

        let bassCh = PerformanceLayer.bassChannel
        let padCh = PerformanceLayer.padChannel
        w.emit(0, [0xC0 | bassCh, PerformanceLayer.bassProgram(column: 0)])
        w.emit(0, [0xC0 | padCh, PerformanceLayer.padProgram])
        w.emit(0, [0xB0 | bassCh, 7, 96])
        w.emit(0, [0xB0 | padCh, 7, 72])
        w.emit(0, [0xB9, 7, 100])
        w.emit(0, [0xB0 | bassCh, 10, PerformanceLayer.pan(column: 0)])
        w.emit(0, [0xB0 | padCh, 10, PerformanceLayer.pan(column: 0)])
        w.emit(0, [0xB0 | bassCh, 11, 90])

        var prevBass: UInt8?
        var prevPad: [UInt8] = []
        var lastBassProgram = PerformanceLayer.bassProgram(column: 0)
        var lastPan = PerformanceLayer.pan(column: 0)
        var lastExpr: UInt8 = 90
        let tpb = song.ticksPerByte

        for col in 0..<song.payload.count {
            let start = col * tpb
            let hits = PerformanceLayer.notes(
                payload: song.payload,
                column: col,
                spec: song.spec,
                ticksPerByte: tpb,
                idBase: 0
            )
            let bassProg = PerformanceLayer.bassProgram(column: col)
            if bassProg != lastBassProgram {
                w.emit(start, [0xC0 | bassCh, bassProg])
                lastBassProgram = bassProg
            }
            let pan = PerformanceLayer.pan(column: col)
            if pan != lastPan {
                w.emit(start, [0xB0 | bassCh, 10, pan])
                w.emit(start, [0xB0 | padCh, 10, pan])
                lastPan = pan
            }
            if col % 16 == 0 {
                let expr = PerformanceLayer.expression(payload: song.payload, column: col)
                if expr != lastExpr {
                    w.emit(start, [0xB0 | bassCh, 11, expr])
                    lastExpr = expr
                }
            }

            let bass = hits.first(where: { $0.role == .bass })
            if let prevBass, prevBass != bass?.pitch {
                w.noteOff(start, channel: bassCh, pitch: prevBass)
            }
            if let bass, bass.pitch != prevBass {
                w.noteOn(start, channel: bassCh, pitch: bass.pitch, vel: bass.velocity)
            }
            prevBass = bass?.pitch

            let pads = hits.filter { $0.role == .pad }
            if !pads.isEmpty {
                for pitch in prevPad {
                    w.noteOff(start, channel: padCh, pitch: pitch)
                }
                prevPad = []
                for pad in pads {
                    w.noteOn(start, channel: padCh, pitch: pad.pitch, vel: pad.velocity)
                    prevPad.append(pad.pitch)
                }
            }

            let drums = hits.filter { $0.role == .percussion || $0.role == .accent }
            for hit in drums {
                w.noteOn(start, channel: 9, pitch: hit.pitch, vel: hit.velocity)
            }
            for hit in drums.sorted(by: { $0.endTick < $1.endTick }) {
                w.noteOff(hit.endTick, channel: 9, pitch: hit.pitch)
            }
        }

        let end = song.durationTicks
        if let prevBass {
            w.noteOff(end, channel: bassCh, pitch: prevBass)
        }
        for pitch in prevPad {
            w.noteOff(end, channel: padCh, pitch: pitch)
        }
        w.emit(end, MIDIFile.meta(0x2F, []))
        return w.bytes
    }

    private static func payloadTracks(_ song: EncodedSong) -> [[UInt8]] {
        let total = song.payload.count
        let parts = song.dataPartCount
        let chunk = song.spec.trackLayout == .chunks ? max(64, song.spec.chunkBytes) : max(total, 1)
        var tracks: [[UInt8]] = []
        tracks.reserveCapacity(parts)
        var start = 0
        var index = 0
        if total == 0 {
            tracks.append(payloadTrack(song, columns: 0..<0, part: 1, parts: 1))
            return tracks
        }
        while start < total {
            let end = min(total, start + chunk)
            tracks.append(payloadTrack(song, columns: start..<end, part: index + 1, parts: parts))
            start = end
            index += 1
        }
        return tracks
    }

    private static func payloadTrack(
        _ song: EncodedSong,
        columns: Range<Int>,
        part: Int,
        parts: Int
    ) -> [UInt8] {
        var w = MIDITrackWriter(encoding: .running)

        let name = parts > 1 ? "Glyphone data \(part)/\(parts)" : "Glyphone data"
        w.emit(0, MIDIFile.meta(0x03, Array(name.utf8)))
        if song.spec.program != 0 {
            w.emit(0, [0xC0, song.spec.program])
        }
        if song.spec.scheme == .cluster, song.spec.feedAudible {
            w.emit(0, [0xBF, 7, 64])
            w.emit(0, [0xBF, 11, 127])
        }

        let unit = song.spec.unitTicks
        let payload = song.payload
        let tpb = song.ticksPerByte
        let endTick = columns.isEmpty ? 0 : columns.upperBound * tpb

        guard !columns.isEmpty else {
            w.emit(0, MIDIFile.meta(0x2F, []))
            return w.bytes
        }

        switch song.spec.scheme {
        case .auto, .cluster:
            let palette = song.spec.scale.palette(root: song.spec.root, count: 8)
            let feedPitch = UInt8(max(0, Int(palette[0]) - 12))
            let feedLen = max(1, unit / 4)
            let writeFeed = song.spec.feedAudible
            var prev: Set<UInt8> = []
            for col in columns {
                let byte = payload[col]
                let start = col * unit
                var now: Set<UInt8> = []
                now.reserveCapacity(8)
                for bit in 0..<8 where byte & (1 << bit) != 0 {
                    now.insert(palette[bit])
                }
                for pitch in prev where !now.contains(pitch) {
                    w.noteOff(start, channel: 0, pitch: pitch)
                }
                for pitch in now where !prev.contains(pitch) {
                    w.noteOn(start, channel: 0, pitch: pitch, vel: 100)
                }
                if writeFeed {
                    w.noteOn(start, channel: 15, pitch: feedPitch, vel: 32)
                    w.noteOff(start + feedLen, channel: 15, pitch: feedPitch)
                }
                prev = now
            }
            for pitch in prev {
                w.noteOff(endTick, channel: 0, pitch: pitch)
            }

        case .stream:
            let palette = song.spec.scale.palette(root: song.spec.root, count: 16)
            var prevLo: UInt8?
            for col in columns {
                let byte = payload[col]
                let hi = palette[Int(byte >> 4)]
                let lo = palette[Int(byte & 0x0F)]
                let t0 = col * 2 * unit
                let t1 = t0 + unit
                if let prevLo, prevLo != hi {
                    w.noteOff(t0, channel: 0, pitch: prevLo)
                }
                if prevLo != hi {
                    w.noteOn(t0, channel: 0, pitch: hi, vel: 104)
                }
                if hi != lo {
                    w.noteOff(t1, channel: 0, pitch: hi)
                    w.noteOn(t1, channel: 0, pitch: lo, vel: 96)
                }
                prevLo = lo
            }
            if let prevLo {
                w.noteOff(endTick, channel: 0, pitch: prevLo)
            }

        case .dyad:
            let palette = song.spec.scale.palette(root: song.spec.root, count: 32)
            var prev: (UInt8, UInt8)?
            for col in columns {
                let byte = payload[col]
                let low = palette[Int(byte >> 4)]
                let high = palette[16 + Int(byte & 0x0F)]
                let start = col * unit
                if let prev {
                    if prev.0 != low { w.noteOff(start, channel: 0, pitch: prev.0) }
                    if prev.1 != high { w.noteOff(start, channel: 0, pitch: prev.1) }
                }
                if prev?.0 != low { w.noteOn(start, channel: 0, pitch: low, vel: 100) }
                if prev?.1 != high { w.noteOn(start, channel: 0, pitch: high, vel: 100) }
                prev = (low, high)
            }
            if let prev {
                w.noteOff(endTick, channel: 0, pitch: prev.0)
                w.noteOff(endTick, channel: 0, pitch: prev.1)
            }
        }

        w.emit(endTick, MIDIFile.meta(0x2F, []))
        return w.bytes
    }

    private struct RawNote {
        var id: Int
        var pitch: UInt8
        var velocity: UInt8
        var channel: UInt8
        var startTick: Int
        var endTick: Int
    }

}
