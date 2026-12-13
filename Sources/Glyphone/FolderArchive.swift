import AppCore
import Foundation

enum FolderArchive {
    static let magic = Data("GPAR".utf8)
    static let version: UInt8 = 1

    static let skipNames: Set<String> = [
        ".DS_Store", "Thumbs.db", ".git", ".svn", ".hg",
        "node_modules", ".build", "DerivedData", "__pycache__", ".swiftpm",
    ]

    struct Entry: Equatable {
        var relativePath: String
        var data: Data
    }

    struct Packed: Equatable {
        var rootName: String
        var entries: [Entry]

        var fileCount: Int { entries.count }
        var byteCount: Int { entries.reduce(0) { $0 + $1.data.count } }
    }

    static func isArchive(_ data: Data) -> Bool {
        data.count >= 8 && data.prefix(4) == magic
    }

    static func collect(from root: URL) throws -> Packed {
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }

        guard FileSupport.isDirectory(root) else {
            throw GlyphoneError.empty
        }

        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey]
        let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        )
        var entries: [Entry] = []
        let rootPath = root.standardizedFileURL.path
        while let item = enumerator?.nextObject() as? URL {
            let name = item.lastPathComponent
            if skipNames.contains(name) {
                enumerator?.skipDescendants()
                continue
            }
            let values = try item.resourceValues(forKeys: Set(keys))
            if values.isDirectory == true { continue }
            guard values.isRegularFile == true else { continue }
            let data = try Data(contentsOf: item)
            var rel = item.standardizedFileURL.path
            if rel.hasPrefix(rootPath) {
                rel = String(rel.dropFirst(rootPath.count))
                if rel.hasPrefix("/") { rel.removeFirst() }
            }
            rel = rel.replacingOccurrences(of: "\\", with: "/")
            if rel.isEmpty { rel = name }
            if !isSafeRelativePath(rel) { continue }
            entries.append(Entry(relativePath: rel, data: data))
        }
        entries.sort { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
        let rootName = root.lastPathComponent
        return Packed(rootName: rootName, entries: entries)
    }

    static func collect(fromURLs urls: [URL]) throws -> Packed {
        var files: [URL] = []
        var folders: [URL] = []
        for url in urls {
            if FileSupport.isDirectory(url) {
                folders.append(url)
            } else {
                files.append(url)
            }
        }
        if folders.count == 1, files.isEmpty {
            return try collect(from: folders[0])
        }
        var packed = Packed(rootName: "drop", entries: [])
        var used = Set<String>()
        for folder in folders {
            let inner = try collect(from: folder)
            for entry in inner.entries {
                let path = uniquePath("\(inner.rootName)/\(entry.relativePath)", used: &used)
                packed.entries.append(Entry(relativePath: path, data: entry.data))
            }
        }
        for file in files {
            let data = try FileSupport.read(file)
            let path = uniquePath(file.lastPathComponent, used: &used)
            packed.entries.append(Entry(relativePath: path, data: data))
        }
        packed.entries.sort { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
        return packed
    }

    static func pack(_ packed: Packed) -> Data {
        var out = Data()
        out.append(magic)
        out.append(version)
        let name = Data(packed.rootName.utf8)
        out.append(u16(UInt16(clamping: name.count)))
        out.append(name)
        out.append(u32(UInt32(clamping: packed.entries.count)))
        for entry in packed.entries {
            let path = Data(entry.relativePath.utf8)
            out.append(u16(UInt16(clamping: path.count)))
            out.append(path)
            out.append(u32(UInt32(clamping: entry.data.count)))
            out.append(entry.data)
        }
        return out
    }

    static func unpack(_ data: Data) throws -> Packed {
        var r = Reader(data: data)
        guard r.bytes(4) == Array(magic) else {
            throw GlyphoneError.decompressionFailed("Not a Glyphone folder archive.")
        }
        let ver = r.u8()
        guard ver == version else {
            throw GlyphoneError.decompressionFailed("Unsupported archive version \(ver).")
        }
        let nameLen = Int(r.u16())
        let rootName = String(bytes: r.bytes(nameLen), encoding: .utf8) ?? "archive"
        let count = Int(r.u32())
        var entries: [Entry] = []
        entries.reserveCapacity(count)
        for _ in 0..<count {
            let pathLen = Int(r.u16())
            let pathBytes = r.bytes(pathLen)
            guard pathBytes.count == pathLen else {
                throw GlyphoneError.decompressionFailed("Folder archive is truncated.")
            }
            let path = String(bytes: pathBytes, encoding: .utf8) ?? "file"
            let size = Int(r.u32())
            let bytes = r.bytes(size)
            guard bytes.count == size else {
                throw GlyphoneError.decompressionFailed("Folder archive is truncated.")
            }
            // Skip unsafe paths after consuming their bytes so the next entry stays aligned.
            guard isSafeRelativePath(path) else { continue }
            entries.append(Entry(relativePath: path, data: Data(bytes)))
        }
        return Packed(rootName: rootName, entries: entries)
    }

    /// File bodies for the paper preview — contents, not a name listing.
    static func contentsText(_ packed: Packed) -> String {
        packed.entries.map { preview(for: $0.data) }.joined(separator: "\n\n")
    }

    static func preview(for data: Data) -> String {
        let textCap = 16_384
        if let text = String(data: data, encoding: .utf8), !text.contains("\0") {
            if text.count <= textCap { return text }
            let end = text.index(text.startIndex, offsetBy: textCap)
            return String(text[..<end]) + "\n… \(text.count - textCap) more characters"
        }
        let shown = data.prefix(512)
        let hex = shown.map { String(format: "%02x", $0) }.joined(separator: " ")
        if data.count > shown.count {
            return hex + "\n… \(data.count - shown.count) more bytes"
        }
        return hex
    }

    static func extract(_ packed: Packed, to directory: URL) throws {
        let destRoot = directory.appendingPathComponent(packed.rootName, isDirectory: true)
        try FileManager.default.createDirectory(at: destRoot, withIntermediateDirectories: true)
        for entry in packed.entries {
            guard isSafeRelativePath(entry.relativePath) else { continue }
            let dest = destRoot.appendingPathComponent(entry.relativePath)
            try FileManager.default.createDirectory(
                at: dest.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try entry.data.write(to: dest, options: .atomic)
        }
    }

    static func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.hasPrefix("~") else { return false }
        let parts = path.split(separator: "/")
        return !parts.contains("..") && !parts.contains("")
    }

    private static func uniquePath(_ path: String, used: inout Set<String>) -> String {
        if used.insert(path).inserted { return path }
        let slash = path.lastIndex(of: "/")
        let dir = slash.map { String(path[...$0]) } ?? ""
        let file = slash.map { String(path[path.index(after: $0)...]) } ?? path
        let dot = file.lastIndex(of: ".")
        let base: String
        let ext: String
        if let dot, dot != file.startIndex {
            base = String(file[..<dot])
            ext = String(file[file.index(after: dot)...])
        } else {
            base = file
            ext = ""
        }
        var i = 2
        while true {
            let candidate = ext.isEmpty ? "\(dir)\(base)-\(i)" : "\(dir)\(base)-\(i).\(ext)"
            if used.insert(candidate).inserted { return candidate }
            i += 1
        }
    }

    private static func u16(_ v: UInt16) -> Data {
        Data([UInt8(v >> 8), UInt8(v & 0xFF)])
    }

    private static func u32(_ v: UInt32) -> Data {
        Data([
            UInt8((v >> 24) & 0xFF),
            UInt8((v >> 16) & 0xFF),
            UInt8((v >> 8) & 0xFF),
            UInt8(v & 0xFF),
        ])
    }

    private struct Reader {
        let data: Data
        var offset = 0

        mutating func u8() -> UInt8 {
            guard offset < data.count else { return 0 }
            let v = data[offset]
            offset += 1
            return v
        }

        mutating func u16() -> UInt16 {
            (UInt16(u8()) << 8) | UInt16(u8())
        }

        mutating func u32() -> UInt32 {
            (UInt32(u8()) << 24) | (UInt32(u8()) << 16) | (UInt32(u8()) << 8) | UInt32(u8())
        }

        mutating func bytes(_ n: Int) -> [UInt8] {
            guard n > 0 else { return [] }
            let end = min(data.count, offset + n)
            let slice = Array(data[offset..<end])
            offset = end
            return slice
        }
    }
}
