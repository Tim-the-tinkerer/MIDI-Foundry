import Foundation

public enum NoteNames {
    public static let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    public static func label(_ pitch: Int) -> String {
        let n = ((pitch % 12) + 12) % 12
        let octave = pitch / 12 - 1
        return "\(names[n])\(octave)"
    }

    public static func label(_ pitch: UInt8) -> String { label(Int(pitch)) }

    public static func isBlack(_ pitch: Int) -> Bool {
        switch ((pitch % 12) + 12) % 12 {
        case 1, 3, 6, 8, 10: return true
        default: return false
        }
    }

    public static func parse(_ string: String) -> Int? {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        guard let match = trimmed.range(of: #"^([A-Ga-g])([#b]?)(-?\d+)$"#, options: .regularExpression) else {
            if let n = Int(trimmed), (0...127).contains(n) { return n }
            return nil
        }
        let s = String(trimmed[match])
        guard let letter = s.first else { return nil }
        var i = s.index(after: s.startIndex)
        var accidental = 0
        if i < s.endIndex, s[i] == "#" { accidental = 1; i = s.index(after: i) }
        else if i < s.endIndex, s[i] == "b" { accidental = -1; i = s.index(after: i) }
        guard let octave = Int(s[i...]) else { return nil }
        let letterMap: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        guard let pc = letterMap[Character(letter.uppercased())] else { return nil }
        let pitch = (octave + 1) * 12 + pc + accidental
        guard (0...127).contains(pitch) else { return nil }
        return pitch
    }
    public static func name(_ pitch: UInt8) -> String { label(pitch) }
    public static func isBlackKey(_ pitch: Int) -> Bool { isBlack(pitch) }
}
