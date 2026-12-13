import MusicCore
import Foundation

enum PlayheadMap {
    /// Map playback position onto the UTF-8 offset of whatever string is on screen
    /// (original text, a live prefix, hex dump, or compressed payload).
    static func offset(
        displayed: String,
        original _: Data,
        compressed: Bool,
        column: Int?,
        time: TimeInterval,
        duration: TimeInterval
    ) -> Int? {
        let n = displayed.utf8.count
        guard n > 0 else { return nil }

        if !compressed, let col = column {
            if looksLikeHexDump(displayed) {
                return min(col * 3, n - 1)
            }
            return min(col, n - 1)
        }

        guard duration > 0.001 else { return 0 }
        let t = min(max(0, time / duration), 0.999999)
        return min(n - 1, Int((t * Double(n)).rounded(.down)))
    }

    /// Inspect a short prefix only — never tokenize the whole dump.
    private static func looksLikeHexDump(_ displayed: String) -> Bool {
        let prefix = displayed.prefix(96)
        var tokens = 0
        var hexRun = 0
        for ch in prefix {
            if ch == " " || ch == "\n" {
                if hexRun == 2 {
                    tokens += 1
                    hexRun = 0
                } else if hexRun != 0 {
                    return false
                }
                continue
            }
            guard ch.isHexDigit else { return false }
            hexRun += 1
            if hexRun > 2 { return false }
        }
        if hexRun == 2 { tokens += 1 }
        return tokens >= 2
    }
}

enum ExportName {
    /// Suggested `.mid` filename from source text or an original file name.
    static func midi(text: String, fileName: String?, spec: EncodeSpec, truncated: Bool) -> String {
        var parts: [String] = [stem(text: text, fileName: fileName)]
        if truncated {
            parts.append("prefix")
        }
        parts.append(spec.scheme.rawValue)
        parts.append(filenameToken(spec.scale.rawValue))
        parts.append(rootToken(spec.root))
        parts.append(filenameToken(spec.lengthLabel))
        parts.append(filenameToken(GMInstruments.shortName(for: spec.program)))
        if spec.performance {
            parts.append("perf")
        }
        if spec.compression != .none, spec.compression != .auto {
            parts.append(spec.compression.rawValue)
        }
        if spec.trackLayout == .chunks {
            parts.append("multi\(spec.chunkBytes)")
        }
        if spec.scheme == .cluster, !spec.feedAudible {
            parts.append("silentfeed")
        }
        return parts.joined(separator: "-") + ".mid"
    }

    static func volume(text: String, fileName: String?, spec: EncodeSpec, index: Int, total: Int) -> String {
        let base = stem(text: text, fileName: fileName)
        return GlyphoneVolume.fileName(stem: base, index: index, total: total)
    }

    static func stem(text: String, fileName: String?) -> String {
        if let fileName, !fileName.isEmpty {
            let base = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
            let cleaned = sanitize(base)
            if !cleaned.isEmpty { return cleaned }
        }
        return stemFromText(text)
    }

    static func stemFromText(_ text: String) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var line = ""
        for raw in lines {
            var candidate = String(raw).trimmingCharacters(in: .whitespaces)
            while candidate.hasPrefix("#") {
                candidate.removeFirst()
            }
            candidate = candidate.trimmingCharacters(in: .whitespaces)
            if !candidate.isEmpty {
                line = candidate
                break
            }
        }
        let words = line.split(whereSeparator: \.isWhitespace).prefix(5)
        let joined = words.joined(separator: " ")
        let cleaned = sanitize(joined)
        return cleaned.isEmpty ? "glyphone" : cleaned
    }

    static func sanitize(_ raw: String) -> String {
        var scalars: [Character] = []
        var lastWasHyphen = false
        for scalar in raw.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                scalars.append(Character(scalar))
                lastWasHyphen = false
            } else if !lastWasHyphen, !scalars.isEmpty {
                scalars.append("-")
                lastWasHyphen = true
            }
        }
        while scalars.last == "-" {
            scalars.removeLast()
        }
        let clipped = String(scalars.prefix(40))
        return clipped.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    static func rootToken(_ pitch: Int) -> String {
        NoteName.label(pitch).replacingOccurrences(of: "#", with: "s")
    }

    static func filenameToken(_ raw: String) -> String {
        let lowered = raw.lowercased()
        let cleaned = sanitize(lowered)
        return cleaned.isEmpty ? "x" : cleaned
    }
}
