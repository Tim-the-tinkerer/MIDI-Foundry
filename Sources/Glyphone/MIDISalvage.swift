import AppCore
import MusicCore
import Foundation

/// Recover a Glyphone payload from MIDI that lost its header, was re-exported
/// by a DAW, truncated, or otherwise damaged.
enum MIDISalvage {
    struct Report {
        var result: DecodeResult
        var inferred: Bool
        var detail: String
        var confidence: Double
        var parseWarnings: [String]
    }

    static func salvage(url: URL) throws -> Report {
        try FileSupport.withAccess(to: url) { try salvage(data: Data(contentsOf: url)) }
    }

    static func displayText(_ data: Data) -> String {
        if FolderArchive.isArchive(data), let packed = try? FolderArchive.unpack(data) {
            return FolderArchive.contentsText(packed)
        }
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        let lossy = String(decoding: data, as: UTF8.self)
        let ok = lossy.unicodeScalars.filter {
            $0.value == 9 || $0.value == 10 || $0.value == 13 || $0.value >= 32
        }.count
        if !lossy.isEmpty, Double(ok) / Double(lossy.unicodeScalars.count) >= 0.55 {
            return lossy
        }
        return data.prefix(4_096).map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    static func salvage(data: Data) throws -> Report {
        let parsed = MIDICodec.parseLenient(data: data)
        let dataNotes = parsed.notes.filter { $0.channel == 0 }
        guard !dataNotes.isEmpty else {
            throw GlyphoneError.notGlyphone
        }

        if let header = EncodeEngine.parseHeader(parsed.headerLine) {
            var spec = header.spec
            spec.tempoBPM = parsed.tempoBPM
            let wire = EncodeEngine.decode(
                notes: dataNotes,
                spec: spec,
                byteCount: max(1, header.bytes),
                tpq: EncodeSpec.ticksPerQuarter
            )
            let payload = (try? finishPayload(wire, spec: spec)) ?? wire
            let crc = CRC32.hash(payload)
            if crc == header.crc, !parsed.truncated {
                return makeReport(
                    spec: spec,
                    payload: payload,
                    crcDeclared: header.crc,
                    headerLine: parsed.headerLine,
                    inferred: false,
                    detail: "Glyphone header present.",
                    confidence: 1,
                    parseWarnings: parsed.warnings,
                    truncated: parsed.truncated
                )
            }
            if let recovered = bestRecovery(notes: dataNotes, preferred: spec, tempo: parsed.tempoBPM),
               recovered.confidence >= 0.45 {
                var warning = "Header CRC failed or the file is damaged — recovered by salvaging the remaining notes."
                if !parsed.warnings.isEmpty {
                    warning += " " + parsed.warnings.joined(separator: " ")
                }
                var result = recovered.result
                result.warning = warning
                result.declaredCRC = header.crc
                return Report(
                    result: result,
                    inferred: true,
                    detail: recovered.detail,
                    confidence: recovered.confidence,
                    parseWarnings: parsed.warnings
                )
            }
        }

        guard let recovered = bestRecovery(notes: dataNotes, preferred: nil, tempo: parsed.tempoBPM) else {
            throw GlyphoneError.notGlyphone
        }
        var bits = parsed.warnings
        bits.insert("No GLYPHONE/1 header — inferred \(recovered.detail).", at: 0)
        if parsed.truncated {
            bits.append("The MIDI file looks truncated; recovered bytes may be a prefix.")
        }
        var result = recovered.result
        result.warning = bits.joined(separator: " ")
        result.headerLine = ""
        return Report(
            result: result,
            inferred: true,
            detail: recovered.detail,
            confidence: recovered.confidence,
            parseWarnings: parsed.warnings
        )
    }

    private struct Candidate {
        var result: DecodeResult
        var detail: String
        var confidence: Double
    }

    private static func bestRecovery(
        notes: [EncodedNote],
        preferred: EncodeSpec?,
        tempo: Double
    ) -> Candidate? {
        var specs: [EncodeSpec] = []
        if var preferred {
            preferred.tempoBPM = tempo
            specs.append(preferred)
        }
        specs.append(contentsOf: inferredSpecs(notes: notes, tempo: tempo))

        let guessUnit = inferUnit(notes).ticks(tpq: EncodeSpec.ticksPerQuarter)
        let occupied = Set(notes.map { Int((Double($0.startTick) / Double(max(1, guessUnit))).rounded()) })
        let span = (occupied.max() ?? 0) - (occupied.min() ?? 0) + 1
        let occupancy = span > 0 ? Double(occupied.count) / Double(span) : 1
        let compactOrder = occupancy < 0.97 ? [true, false] : [false, true]

        var seen = Set<String>()
        var best: Candidate?
        for spec in specs {
            let key = "\(spec.scheme.rawValue)|\(spec.scale.rawValue)|\(spec.root)|\(spec.unit.rawValue)"
            if !seen.insert(key).inserted { continue }
            for compact in compactOrder {
                guard let candidate = attempt(notes: notes, spec: spec, compact: compact) else { continue }
                let better: Bool
                if best == nil {
                    better = true
                } else if candidate.confidence > best!.confidence + 0.02 {
                    better = true
                } else if abs(candidate.confidence - best!.confidence) <= 0.02,
                          candidate.result.payload.count > best!.result.payload.count {
                    better = true
                } else {
                    better = false
                }
                if better {
                    best = candidate
                }
                if candidate.confidence >= 1.0 { return candidate }
            }
        }
        return best
    }

    private static func inferredSpecs(notes: [EncodedNote], tempo: Double) -> [EncodeSpec] {
        let unit = inferUnit(notes)
        let scheme = inferScheme(notes, unit: unit.ticks(tpq: EncodeSpec.ticksPerQuarter))
        let (scale, root) = inferScaleRoot(notes, scheme: scheme)

        var primary = EncodeSpec()
        primary.scheme = scheme
        primary.scale = scale
        primary.root = root
        primary.unit = unit
        primary.tempoBPM = tempo
        primary.performance = false
        primary.compression = .none
        primary.kind = .file

        var out = [primary]
        // Full scheme × unit grid at the inferred scale/root. Small files
        // don't light up the whole palette, so unique-pitch guesses miss.
        for schemeTry in Scheme.mappingCases {
            for unitTry in NoteUnit.allCases {
                if schemeTry == scheme, unitTry == unit { continue }
                var copy = primary
                copy.scheme = schemeTry
                copy.unit = unitTry
                out.append(copy)
            }
        }
        if scale != .pentatonic || root != 48 {
            var fallback = primary
            fallback.scale = .pentatonic
            fallback.root = 48
            out.insert(fallback, at: 1)
            for schemeTry in Scheme.mappingCases {
                for unitTry in NoteUnit.allCases {
                    var copy = fallback
                    copy.scheme = schemeTry
                    copy.unit = unitTry
                    out.append(copy)
                }
            }
        }
        return out
    }

    private static func inferUnit(_ notes: [EncodedNote]) -> NoteUnit {
        let durs = notes.map { max(1, $0.endTick - $0.startTick) }.sorted()
        let medianDur = durs.isEmpty ? EncodeSpec.ticksPerQuarter / 4 : durs[durs.count / 2]
        let starts = notes.map(\.startTick).sorted()
        var gaps: [Int] = []
        var prev = starts.first ?? 0
        for start in starts.dropFirst() {
            let gap = start - prev
            if gap > 0 { gaps.append(gap) }
            prev = start
        }
        let medianGap = gaps.isEmpty ? medianDur : gaps.sorted()[gaps.count / 2]
        return NoteUnit.matching(ticks: min(medianDur, medianGap), tpq: EncodeSpec.ticksPerQuarter)
    }

    private static func inferScheme(_ notes: [EncodedNote], unit: Int) -> Scheme {
        var perSlot: [Int: Int] = [:]
        for note in notes {
            let slot = Int((Double(note.startTick) / Double(max(1, unit))).rounded())
            perSlot[slot, default: 0] += 1
        }
        let counts = perSlot.values.sorted()
        let median = counts.isEmpty ? 1 : counts[counts.count / 2]
        let unique = Set(notes.map(\.pitch)).count
        if unique > 20 { return .dyad }
        if median >= 3 { return .cluster }
        if median >= 2 { return .dyad }
        if unique > 10 { return .stream }
        return .cluster
    }

    private static func inferScaleRoot(_ notes: [EncodedNote], scheme: Scheme) -> (PitchScale, Int) {
        let unique = Set(notes.map(\.pitch))
        let need = scheme == .cluster ? 8 : (scheme == .stream ? 16 : 32)
        var best: (PitchScale, Int, Int) = (.pentatonic, 48, -1)
        for scale in PitchScale.allCases {
            for root in stride(from: 36, through: 72, by: 1) {
                let pal = Set(scale.palette(root: root, count: need))
                let hit = unique.intersection(pal).count
                if hit > best.2 {
                    best = (scale, root, hit)
                } else if hit == best.2, scale == .pentatonic, root == 48 {
                    best = (scale, root, hit)
                }
            }
        }
        return (best.0, best.1)
    }

    private static func attempt(notes: [EncodedNote], spec: EncodeSpec, compact: Bool) -> Candidate? {
        let unit = max(1, spec.unitTicks)
        var prepared = quantize(notes, unit: unit)
        if compact {
            prepared = compactSlots(prepared, unit: unit)
        } else {
            prepared = shiftToOrigin(prepared, unit: unit)
        }
        guard !prepared.isEmpty else { return nil }
        let maxTick = prepared.map(\.endTick).max() ?? 0
        let columns: Int
        switch spec.scheme {
        case .stream:
            columns = max(1, (maxTick + unit - 1) / (unit * 2))
        case .cluster, .dyad, .auto:
            columns = max(1, (maxTick + unit - 1) / unit)
        }
        let wire = EncodeEngine.decode(
            notes: prepared,
            spec: spec,
            byteCount: columns,
            tpq: EncodeSpec.ticksPerQuarter
        )
        let (payload, compression) = unwrapCompression(wire)
        var stored = spec
        stored.compression = compression
        stored.uncompressedCount = compression == .none ? nil : payload.count
        if FolderArchive.isArchive(payload), (try? FolderArchive.unpack(payload)) != nil {
            stored.kind = .archive
        } else if String(data: payload, encoding: .utf8) != nil {
            stored.kind = .text
        } else {
            stored.kind = .file
        }
        let score = confidence(payload)
        guard score > 0.12 else { return nil }
        let compactNote = compact ? ", empty columns skipped" : ""
        let detail = "\(spec.scheme.title) / \(spec.scale.title) / \(NoteName.label(spec.root)) / \(spec.unit.title)\(compactNote)"
        let crc = CRC32.hash(payload)
        let result = DecodeResult(
            spec: stored,
            payload: payload,
            notes: [],
            ticksPerQuarter: EncodeSpec.ticksPerQuarter,
            declaredCRC: crc,
            actualCRC: crc,
            headerLine: "",
            warning: "Salvaged MIDI — \(detail)."
        )
        return Candidate(result: result, detail: detail, confidence: score)
    }

    private static func moved(_ note: EncodedNote, start: Int, end: Int) -> EncodedNote {
        EncodedNote(
            id: note.id,
            pitch: note.pitch,
            velocity: note.velocity,
            channel: note.channel,
            startTick: start,
            endTick: max(start + 1, end),
            column: note.column,
            role: note.role
        )
    }

    private static func quantize(_ notes: [EncodedNote], unit: Int) -> [EncodedNote] {
        notes.map { note in
            let slot = Int((Double(note.startTick) / Double(unit)).rounded())
            let start = max(0, slot) * unit
            let dur = max(unit, note.endTick - note.startTick)
            return moved(note, start: start, end: start + dur)
        }
    }

    private static func shiftToOrigin(_ notes: [EncodedNote], unit: Int) -> [EncodedNote] {
        guard let minStart = notes.map(\.startTick).min() else { return notes }
        let origin = (minStart / unit) * unit
        guard origin != 0 else { return notes }
        return notes.map { moved($0, start: $0.startTick - origin, end: $0.endTick - origin) }
    }

    private static func compactSlots(_ notes: [EncodedNote], unit: Int) -> [EncodedNote] {
        let slots = Set(notes.map { $0.startTick / unit }).sorted()
        guard !slots.isEmpty else { return notes }
        var map: [Int: Int] = [:]
        map.reserveCapacity(slots.count)
        for (i, slot) in slots.enumerated() {
            map[slot] = i
        }
        return notes.map { note in
            let col = map[note.startTick / unit] ?? 0
            let dur = max(unit, note.endTick - note.startTick)
            return moved(note, start: col * unit, end: col * unit + dur)
        }
    }

    private static func unwrapCompression(_ wire: Data) -> (Data, CompressionKind) {
        if looksHealthy(wire) { return (wire, .none) }
        var best = wire
        var bestKind = CompressionKind.none
        var bestScore = confidence(wire)
        for kind in CompressionKind.autoCandidates {
            guard let out = try? PayloadCompression.decompress(wire, kind: kind, expectedSize: 0) else { continue }
            let score = confidence(out)
            if score > bestScore {
                bestScore = score
                best = out
                bestKind = kind
            }
        }
        return (best, bestKind)
    }

    private static func finishPayload(_ wire: Data, spec: EncodeSpec) throws -> Data {
        if spec.compression != .none, spec.compression != .auto {
            return try PayloadCompression.decompress(
                wire,
                kind: spec.compression,
                expectedSize: spec.uncompressedCount ?? 0
            )
        }
        return wire
    }

    private static func looksHealthy(_ data: Data) -> Bool {
        if intactArchive(data) != nil { return true }
        if let text = String(data: data, encoding: .utf8), textScore(text) >= 0.75 {
            return true
        }
        return false
    }

    private static func intactArchive(_ data: Data) -> FolderArchive.Packed? {
        guard FolderArchive.isArchive(data), let packed = try? FolderArchive.unpack(data) else {
            return nil
        }
        guard packed.fileCount > 0, packed.fileCount < 4_096 else { return nil }
        guard packed.byteCount > 0, packed.byteCount <= data.count else { return nil }
        guard packed.entries.allSatisfy({ FolderArchive.isSafeRelativePath($0.relativePath) }) else {
            return nil
        }
        return packed
    }

    private static func confidence(_ data: Data) -> Double {
        if data.isEmpty { return 0 }
        if intactArchive(data) != nil { return 1.0 }
        if let text = String(data: data, encoding: .utf8) {
            return 0.45 + 0.50 * textScore(text)
        }
        let lossy = String(decoding: data, as: UTF8.self)
        let ts = textScore(lossy)
        if ts >= 0.7 {
            return 0.20 + 0.50 * ts
        }
        let zeros = data.reduce(into: 0) { if $1 == 0 { $0 += 1 } }
        let zeroFrac = Double(zeros) / Double(data.count)
        return max(0.05, 0.35 * (1 - zeroFrac))
    }

    private static func textScore(_ text: String) -> Double {
        guard !text.isEmpty else { return 0 }
        var ok = 0
        for ch in text.unicodeScalars {
            if ch.isASCII {
                if ch.value == 9 || ch.value == 10 || ch.value == 13 { ok += 1; continue }
                if ch.value >= 32 && ch.value != 127 { ok += 1 }
            } else {
                ok += 1
            }
        }
        return Double(ok) / Double(text.unicodeScalars.count)
    }

    private static func makeReport(
        spec: EncodeSpec,
        payload: Data,
        crcDeclared: UInt32,
        headerLine: String,
        inferred: Bool,
        detail: String,
        confidence: Double,
        parseWarnings: [String],
        truncated: Bool
    ) -> Report {
        var stored = spec
        if FolderArchive.isArchive(payload) { stored.kind = .archive }
        let actual = CRC32.hash(payload)
        var warning: String? = inferred ? "Salvaged MIDI — \(detail)." : nil
        if actual != crcDeclared {
            let crc = "CRC mismatch — the MIDI may have been edited."
            warning = warning.map { "\($0) \(crc)" } ?? crc
        }
        if truncated {
            let t = "The MIDI file looks truncated."
            warning = warning.map { "\($0) \(t)" } ?? t
        }
        if !parseWarnings.isEmpty {
            let extra = parseWarnings.joined(separator: " ")
            warning = warning.map { "\($0) \(extra)" } ?? extra
        }
        let result = DecodeResult(
            spec: stored,
            payload: payload,
            notes: [],
            ticksPerQuarter: EncodeSpec.ticksPerQuarter,
            declaredCRC: crcDeclared,
            actualCRC: actual,
            headerLine: headerLine,
            warning: warning
        )
        return Report(
            result: result,
            inferred: inferred,
            detail: detail,
            confidence: confidence,
            parseWarnings: parseWarnings
        )
    }
}
