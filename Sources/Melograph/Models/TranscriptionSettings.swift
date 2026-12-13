import MusicCore
import Foundation

enum MIDIExportMode: String, CaseIterable, Identifiable {
    case singleTrack = "Single Track"
    case separated = "3 Parts"

    var id: String { rawValue }

    var detail: String {
        switch self {
        case .singleTrack: return "Original format-0 export"
        case .separated: return "Bass, harmony, and melody"
        }
    }
}

enum ThreePartStyle: String, CaseIterable, Identifiable {
    case unified = "Unified"
    case separated = "Separated"

    var id: String { rawValue }

    var detail: String {
        switch self {
        case .unified:
            return "All three tracks use the selected instrument"
        case .separated:
            return "Bass and Harmony use role-specific instruments"
        }
    }
}

enum SensitivityPreset: String, CaseIterable, Identifiable {
    case strict = "Strict"
    case balanced = "Balanced"
    case sensitive = "Sensitive"

    var id: String { rawValue }

    var detail: String {
        switch self {
        case .strict: return "Fewer notes, cleaner"
        case .balanced: return "Good default"
        case .sensitive: return "Catch quiet notes"
        }
    }

    var onsetThresh: Double {
        switch self {
        case .strict: return 0.6
        case .balanced: return 0.5
        case .sensitive: return 0.32
        }
    }

    var frameThresh: Double {
        switch self {
        case .strict: return 0.4
        case .balanced: return 0.3
        case .sensitive: return 0.2
        }
    }

    var minNoteLen: Int {
        switch self {
        case .strict: return 7
        case .balanced: return 5
        case .sensitive: return 3
        }
    }
}

struct TranscriptionSettings: Equatable {
    var preset: SensitivityPreset = .balanced
    var scale: PitchScale = .chromatic
    /// Pitch class of the tonic, 0 is C. Chromatic ignores it.
    var root: Int = 0
    var program: UInt8 = 0
    var exportMode: MIDIExportMode = .separated
    var threePartStyle: ThreePartStyle = .unified
    var minFreq: Double? = 27.5
    var maxFreq: Double? = 4186.0
    var inferOnsets = true
    var melodiaTrick = true

    var onsetThresh: Double { preset.onsetThresh }
    var frameThresh: Double { preset.frameThresh }
    var minNoteLen: Int { preset.minNoteLen }

    func jsonObject() -> [String: Any] {
        var obj: [String: Any] = [
            "onsetThresh": onsetThresh,
            "frameThresh": frameThresh,
            "minNoteLen": minNoteLen,
            "inferOnsets": inferOnsets,
            "melodiaTrick": melodiaTrick,
            "includePitchBends": false,
        ]
        if let minFreq { obj["minFreq"] = minFreq }
        if let maxFreq { obj["maxFreq"] = maxFreq }
        return obj
    }
}

enum GMInstruments {
    static let names = GMInstrumentCatalog.names

    static let favorites = GMInstrumentCatalog.favorites

    /// In-app voice. General MIDI programs stop at 127, and 127 is Gunshot,
    /// so this sentinel must never be written or sent as a program change.
    static let theremin: UInt8 = 255

    /// Closest simple tone in the General MIDI set. Used only in exported files.
    static let thereminFallback: UInt8 = 79

    static let families = GMInstrumentCatalog.families

    static func isTheremin(_ program: UInt8) -> Bool {
        program == theremin
    }

    static func generalMIDIProgram(_ program: UInt8) -> UInt8 {
        if program == theremin { return thereminFallback }
        return min(127, program)
    }

    static func trackTitle(_ title: String, program: UInt8) -> String {
        guard program == theremin else { return title }
        if title.hasSuffix(" (Theremin)") { return title }
        return title + " (Theremin)"
    }

    static func name(for program: UInt8) -> String {
        if program == theremin { return "Theremin" }
        return GMInstrumentCatalog.name(for: program)
    }

    static func shortName(for program: UInt8) -> String {
        GMInstrumentCatalog.shortName(name(for: program))
    }
}
