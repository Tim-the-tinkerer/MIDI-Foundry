import Foundation

enum GlyphoneVolume {
    /// Compress the complete source first. If the wire still exceeds the
    /// layout ceiling, split the **original** into volume-sized chunks
    /// (one MIDI file each) instead of prefix-only.
    static func encode(
        _ original: Data,
        spec: EncodeSpec,
        skipSlowCompression: Bool = false,
        volumeSize: Int? = nil
    ) -> [EncodedSong] {
        let size = max(1, volumeSize ?? EncodeEngine.payloadLimit(for: spec))
        let planned = EncodeEngine.plan(
            original,
            spec: spec,
            skipSlowCompression: skipSlowCompression,
            limit: size
        )
        if !planned.isTruncated {
            return [EncodeEngine.encode(plan: planned, spec: spec)]
        }
        guard original.count > size else {
            return [EncodeEngine.encode(plan: planned, spec: spec)]
        }
        let fullCRC = CRC32.hash(original)
        let fileID = CRC32.hex(fullCRC)
        let count = (original.count + size - 1) / size
        var songs: [EncodedSong] = []
        songs.reserveCapacity(count)
        for i in 0..<count {
            let offset = i * size
            let end = min(original.count, offset + size)
            let chunk = original.subdata(in: offset..<end)
            var part = spec
            part.sourceByteCount = nil
            part.fileID = fileID
            part.volumeIndex = i + 1
            part.volumeCount = count
            part.volumeOffset = offset
            part.totalSize = original.count
            part.fullCRC = fullCRC
            songs.append(
                EncodeEngine.encode(payload: chunk, spec: part, skipSlowCompression: skipSlowCompression)
            )
        }
        return songs
    }

    static func fileName(stem: String, index: Int, total: Int) -> String {
        let width = max(3, String(total).count)
        let n = String(format: "%0\(width)d", index)
        return "\(stem).glyph-\(n).mid"
    }

    /// Strip a trailing `.glyph-NNN` before the extension so a save named
    /// `Archive.mid` or `Archive.glyph-001.mid` both yield stem `Archive`.
    static func exportStem(from url: URL) -> String {
        var name = url.deletingPathExtension().lastPathComponent
        if let range = name.range(of: #"\.glyph-\d+$"#, options: .regularExpression) {
            name = String(name[..<range.lowerBound])
        }
        return name.isEmpty ? "glyphone" : name
    }

    static func write(_ songs: [EncodedSong], chosenURL: URL) throws -> [URL] {
        if songs.count == 1 {
            try MIDICodec.write(song: songs[0]).write(to: chosenURL)
            return [chosenURL]
        }
        let directory = chosenURL.deletingLastPathComponent()
        let stem = exportStem(from: chosenURL)
        var urls: [URL] = []
        urls.reserveCapacity(songs.count)
        for (index, song) in songs.enumerated() {
            let name = fileName(stem: stem, index: index + 1, total: songs.count)
            let url = directory.appendingPathComponent(name)
            try MIDICodec.write(song: song).write(to: url)
            urls.append(url)
        }
        return urls
    }

    static func assemble(_ parts: [DecodeResult]) throws -> DecodeResult {
        guard !parts.isEmpty else { throw GlyphoneError.empty }
        let volumes = parts.filter(\.spec.isVolumePart)
        if volumes.isEmpty { return parts[0] }

        let ids = Set(volumes.compactMap(\.spec.fileID).filter { !$0.isEmpty })
        guard ids.count <= 1 else {
            throw GlyphoneError.decompressionFailed("Selected MIDI files belong to more than one Glyphone volume set.")
        }
        let fileID = ids.first ?? ""
        let group = volumes.filter { fileID.isEmpty || ($0.spec.fileID ?? "") == fileID }
        let totals = Set(group.compactMap(\.spec.volumeCount))
        guard totals.count <= 1 else {
            throw GlyphoneError.decompressionFailed("Volume headers disagree about the number of parts.")
        }
        let total = totals.first ?? group.count

        var byIndex: [Int: DecodeResult] = [:]
        for part in group {
            guard let index = part.spec.volumeIndex, index >= 1, index <= total else {
                throw GlyphoneError.decompressionFailed("A volume has an invalid part number.")
            }
            if let existing = byIndex[index] {
                if existing.actualCRC != part.actualCRC || existing.payload != part.payload {
                    throw GlyphoneError.decompressionFailed("Conflicting copies of volume \(index) were selected.")
                }
                continue
            }
            byIndex[index] = part
        }

        let missing = (1...total).filter { byIndex[$0] == nil }
        if !missing.isEmpty {
            throw GlyphoneError.missingVolumes(missing: missing, total: total, fileID: fileID)
        }
        let ordered = (1...total).compactMap { byIndex[$0] }

        let declaredSizes = Set(ordered.compactMap(\.spec.totalSize))
        guard declaredSizes.count <= 1 else {
            throw GlyphoneError.decompressionFailed("Volume headers disagree about the original file size.")
        }
        let sum = ordered.reduce(0) { $0 + $1.payload.count }
        if let declared = declaredSizes.first, declared > sum {
            throw GlyphoneError.decompressionFailed(
                "Volume set declares \(declared) bytes but the parts contain \(sum)."
            )
        }
        let expected = declaredSizes.first ?? sum
        var combined = Data(count: expected)
        var covered = [Bool](repeating: false, count: expected)

        for (ordinal, part) in ordered.enumerated() {
            let offset = part.spec.volumeOffset ?? ordered.prefix(ordinal).reduce(0) { $0 + $1.payload.count }
            guard offset >= 0, offset <= expected, part.payload.count <= expected - offset else {
                throw GlyphoneError.decompressionFailed("Volume \(part.spec.volumeIndex ?? ordinal + 1) has an invalid byte offset or size.")
            }
            let end = offset + part.payload.count
            if covered[offset..<end].contains(true) {
                throw GlyphoneError.decompressionFailed("Volume byte ranges overlap; the set may contain a mismatched part.")
            }
            combined.replaceSubrange(offset..<end, with: part.payload)
            for i in offset..<end { covered[i] = true }
        }

        if let firstGap = covered.firstIndex(of: false) {
            throw GlyphoneError.decompressionFailed("Reassembled volume set has a gap beginning at byte \(firstGap).")
        }

        let actual = CRC32.hash(combined)
        var spec = ordered[0].spec
        spec.volumeIndex = nil
        spec.volumeCount = nil
        spec.volumeOffset = nil
        spec.sourceByteCount = nil
        spec.compression = .none
        spec.uncompressedCount = nil
        spec.totalSize = combined.count
        if let full = spec.fullCRC, full != actual {
            throw GlyphoneError.decompressionFailed(
                "Reassembled CRC mismatch (expected \(CRC32.hex(full)), got \(CRC32.hex(actual))). One or more volumes are damaged or from another set."
            )
        }
        return DecodeResult(
            spec: spec,
            payload: combined,
            notes: [],
            ticksPerQuarter: EncodeSpec.ticksPerQuarter,
            declaredCRC: spec.fullCRC ?? actual,
            actualCRC: actual,
            headerLine: ordered[0].headerLine,
            warning: nil
        )
    }

    static func missingDescription(_ error: GlyphoneError) -> String? {
        if case .missingVolumes(let missing, let total, let fileID) = error {
            let list = missing.map { String($0) }.joined(separator: ", ")
            let id = fileID.isEmpty ? "" : " \(fileID)"
            return "Volume set\(id): have \(total - missing.count) of \(total). Missing \(list)."
        }
        return nil
    }
}
