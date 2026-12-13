import Foundation

enum CompressionKind: String, CaseIterable, Identifiable, Equatable {
    case auto
    case none
    case lzfse
    case zlib
    case lz4
    case lzma

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .none: return "Off"
        case .lzfse: return "LZFSE"
        case .zlib: return "Zlib"
        case .lz4: return "LZ4"
        case .lzma: return "LZMA"
        }
    }

    var help: String {
        switch self {
        case .auto:
            return "Try LZFSE, Zlib, LZ4, and LZMA; encode the smallest result that actually shrinks. Decode reads the codec from the MIDI header."
        case .none:
            return "Encode raw bytes. One MIDI column per original byte (or two notes in Stream)."
        case .lzfse:
            return "Apple LZFSE, skipped if it expands the payload."
        case .zlib:
            return "zlib, skipped if it expands the payload."
        case .lz4:
            return "LZ4, skipped if it expands the payload."
        case .lzma:
            return "LZMA, skipped if it expands the payload."
        }
    }

    var nsAlgorithm: NSData.CompressionAlgorithm? {
        switch self {
        case .auto, .none: return nil
        case .lzfse: return .lzfse
        case .zlib: return .zlib
        case .lz4: return .lz4
        case .lzma: return .lzma
        }
    }

    static var autoCandidates: [CompressionKind] { [.lzfse, .zlib, .lz4, .lzma] }

    static func parse(_ raw: String) -> CompressionKind {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if key == "auto" { return .none }
        return CompressionKind(rawValue: key) ?? .none
    }
}

enum PayloadCompression {
    static let minInputBytes = 12
    static let minAbsoluteSavings = 16
    static let minRelativeSavings = 0.05
    static let smallPayloadLimit = 1_024

    static func apply(
        _ data: Data,
        preferred: CompressionKind,
        skipSlow: Bool = false
    ) -> (Data, CompressionKind) {
        guard !data.isEmpty, preferred != .none else {
            return (data, .none)
        }
        if data.count < minInputBytes {
            return (data, .none)
        }

        let candidates: [CompressionKind]
        switch preferred {
        case .auto:
            // LZMA is too expensive for live typing / picker changes.
            candidates = skipSlow
                ? [.lzfse, .zlib, .lz4]
                : CompressionKind.autoCandidates
        case .none:
            return (data, .none)
        default:
            candidates = [preferred]
        }

        var bestData = data
        var bestKind = CompressionKind.none
        var bestSize = data.count
        for kind in candidates {
            guard let algo = kind.nsAlgorithm else { continue }
            guard let compressed = try? (data as NSData).compressed(using: algo) as Data else {
                continue
            }
            guard compressed.count < bestSize,
                  isWorthwhile(original: data.count, compressed: compressed.count)
            else { continue }
            bestSize = compressed.count
            bestData = compressed
            bestKind = kind
        }
        return (bestData, bestKind)
    }

    static func isWorthwhile(original: Int, compressed: Int) -> Bool {
        guard original > 0, compressed > 0, compressed < original else { return false }
        let saved = original - compressed
        if original < smallPayloadLimit {
            return saved >= 1
        }
        let relative = Double(saved) / Double(original)
        return saved >= minAbsoluteSavings && relative >= minRelativeSavings
    }

    static func decompress(_ data: Data, kind: CompressionKind, expectedSize: Int = 0) throws -> Data {
        guard kind != .none, kind != .auto else { return data }
        guard let algo = kind.nsAlgorithm else {
            throw GlyphoneError.decompressionFailed("Unknown compression “\(kind.rawValue)”.")
        }
        let out: Data
        do {
            out = try (data as NSData).decompressed(using: algo) as Data
        } catch {
            throw GlyphoneError.decompressionFailed(error.localizedDescription)
        }
        if expectedSize > 0, out.count != expectedSize {
            throw GlyphoneError.decompressionFailed(
                "size mismatch: decompressed \(out.count) bytes, expected \(expectedSize)"
            )
        }
        return out
    }
}
