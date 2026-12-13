import Foundation

/// Common file classification. Glyphone intentionally does not recognize KAR
/// as an encoded payload by extension; the musical workspace does.
public enum FileSupport {
    public static func isMIDI(_ url: URL, includeKaraoke: Bool = false) -> Bool {
        switch url.pathExtension.lowercased() {
        case "mid", "midi", "smf": return true
        case "kar": return includeKaraoke
        default: return false
        }
    }

    public static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// A failed scope acquisition is normal for ordinary, non-sandboxed URLs.
    /// Always attempt the operation and balance only successful acquisitions.
    public static func withAccess<T>(to url: URL, _ operation: () throws -> T) rethrows -> T {
        #if os(macOS)
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        #endif
        return try operation()
    }

    public static func read(_ url: URL) throws -> Data {
        try withAccess(to: url) { try Data(contentsOf: url) }
    }
}

/// Export stem cleanup with explicit policies for the two existing naming styles.
public enum ExportStem {
    public static func transcription(_ name: String) -> String {
        let cleaned = clean(name, forbidden: CharacterSet(charactersIn: "/:\\"))
        return cleaned.isEmpty ? "MIDI" : cleaned
    }

    public static func xor(_ name: String) -> String {
        let cleaned = clean(name, forbidden: CharacterSet(charactersIn: "/:\\").union(.controlCharacters))
        var result = ""
        var bytes = 0
        for character in cleaned {
            let length = String(character).utf8.count
            guard bytes + length <= 90 else { break }
            result.append(character)
            bytes += length
        }
        return result.isEmpty || result == "." || result == ".." ? "MIDI" : result
    }

    private static func clean(_ name: String, forbidden: CharacterSet) -> String {
        name.components(separatedBy: forbidden).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
