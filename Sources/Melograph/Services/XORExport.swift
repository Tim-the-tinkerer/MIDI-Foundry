import AppCore
import Foundation

/// Prepare an immutable export from the two sources and their computed mix.
/// Kept independent of AppKit so the disk-writing path can be regression tested.
enum XORExport {
    static func fileName(a: String, b: String, mode: XORExportMode) -> String {
        "\(ExportStem.xor(a))-XOR-\(ExportStem.xor(b)) \(mode.rawValue).mid"
    }

    static func data(mix: XORMix, a: MIDISequence, b: MIDISequence,
                     mode: XORExportMode, program: UInt8) -> Data {
        switch mode {
        case .interference:
            return MIDIWriter.data(notes: mix.notes, bpm: mix.bpm, program: program, title: "Interference")
        case .trio:
            return MIDIWriter.layeredData(
                voices: [
                    (title: "Voice A", notes: a.notes, channel: 0, program: a.auditionProgram(fallback: 0)),
                    (title: "Voice B", notes: b.notes, channel: 1, program: b.auditionProgram(fallback: 48)),
                    (title: "Interference", notes: mix.notes, channel: 2, program: program),
                ], bpm: mix.bpm, title: "\(a.title) XOR \(b.title)"
            )
        }
    }

    static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
    }
}
