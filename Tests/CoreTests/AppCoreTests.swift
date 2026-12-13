import XCTest
import Foundation
import AppCore

final class AppCoreTests: XCTestCase {
    func testMIDIClassificationPreservesWorkspacePolicies() {
        for ext in ["mid", "MID", "Midi", "smf", "SMF"] {
            let url = URL(fileURLWithPath: "/tmp/song.\(ext)")
            XCTAssertTrue(FileSupport.isMIDI(url))
            XCTAssertTrue(FileSupport.isMIDI(url, includeKaraoke: true))
        }
        for ext in ["kar", "KAR"] {
            let url = URL(fileURLWithPath: "/tmp/song.\(ext)")
            XCTAssertFalse(FileSupport.isMIDI(url))
            XCTAssertTrue(FileSupport.isMIDI(url, includeKaraoke: true))
        }
        for name in ["song", "song.mid.txt", "song.wav", "song.zip", "song.mp4"] {
            let url = URL(fileURLWithPath: "/tmp/\(name)")
            XCTAssertFalse(FileSupport.isMIDI(url))
            XCTAssertFalse(FileSupport.isMIDI(url, includeKaraoke: true))
        }
    }

    func testDirectoryAndScopedRead() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("音楽 test.mid")
        let missing = root.appendingPathComponent("missing.mid")
        let bytes = Data((0...255).map(UInt8.init))
        try bytes.write(to: file)
        XCTAssertTrue(FileSupport.isDirectory(root))
        XCTAssertFalse(FileSupport.isDirectory(file))
        XCTAssertFalse(FileSupport.isDirectory(missing))
        XCTAssertEqual(try FileSupport.read(file), bytes)
        XCTAssertThrowsError(try FileSupport.read(missing))
        XCTAssertEqual(FileSupport.withAccess(to: file) { 42 }, 42)
        XCTAssertThrowsError(try FileSupport.withAccess(to: file) { throw CocoaError(.fileReadUnknown) })
    }

    func testExportStemsMatchLegacy() {
        let samples = ["", " ", ".", "..", "  A/B:C\\D  ", "a\nb\tc", "Ångström 音楽",
                       String(repeating: "x", count: 300), String(repeating: "🎵", count: 80),
                       String(repeating: "e\u{301}", count: 100), "👨‍👩‍👧‍👦" + String(repeating: "a", count: 100)]
        for name in samples {
            let legacyTranscription = name.components(separatedBy: CharacterSet(charactersIn: "/:\\"))
                .joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertEqual(ExportStem.transcription(name), legacyTranscription.isEmpty ? "MIDI" : legacyTranscription)
            let forbidden = CharacterSet(charactersIn: "/:\\").union(.controlCharacters)
            let cleaned = name.components(separatedBy: forbidden).joined(separator: "-")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            var legacy = ""
            for character in cleaned {
                guard legacy.utf8.count + String(character).utf8.count <= 90 else { break }
                legacy.append(character)
            }
            if legacy.isEmpty || legacy == "." || legacy == ".." { legacy = "MIDI" }
            XCTAssertEqual(ExportStem.xor(name), legacy)
            XCTAssertLessThanOrEqual(ExportStem.xor(name).utf8.count, 90)
        }
    }
}
