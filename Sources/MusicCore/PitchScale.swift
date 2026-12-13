import Foundation

/// Musical scales used to snap a transcription. The interval patterns match Glyphone.
public enum PitchScale: String, CaseIterable, Identifiable {
    case chromatic
    case major
    case minor
    case pentatonic
    case blues
    case wholeTone

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .chromatic: return "Chromatic"
        case .major: return "Major"
        case .minor: return "Minor"
        case .pentatonic: return "Pentatonic"
        case .blues: return "Blues"
        case .wholeTone: return "Whole tone"
        }
    }

    /// Step sizes in semitones, repeating from the root.
    /// Blues is the minor blues scale Glyphone uses: root, minor third, fourth, flat fifth, fifth, minor seventh.
    public var intervals: [Int] {
        switch self {
        case .chromatic: return [1]
        case .major: return [2, 2, 1, 2, 2, 2, 1]
        case .minor: return [2, 1, 2, 2, 1, 2, 2]
        case .pentatonic: return [2, 2, 3, 2, 3]
        case .blues: return [3, 2, 1, 1, 3, 2]
        case .wholeTone: return [2]
        }
    }

    public func pitchClasses(root: Int) -> Set<Int> {
        if self == .chromatic { return Set(0..<12) }
        var classes = Set<Int>()
        var pitchClass = normalized(root)
        let steps = intervals
        var index = 0
        while classes.insert(pitchClass).inserted {
            pitchClass = (pitchClass + steps[index % steps.count]) % 12
            index += 1
            if index > 24 { break }
        }
        return classes
    }

    /// Nearest MIDI pitch that belongs to this scale. An equal distance snaps down.
    public func snap(_ pitch: UInt8, root: Int) -> UInt8 {
        if self == .chromatic { return pitch }
        let classes = pitchClasses(root: root)
        let source = Int(pitch)
        if classes.contains(source % 12) { return pitch }

        var best = source
        var bestDistance = Int.max
        for candidate in 0...127 where classes.contains(candidate % 12) {
            let distance = abs(candidate - source)
            if distance < bestDistance || (distance == bestDistance && candidate < best) {
                best = candidate
                bestDistance = distance
            }
        }
        return UInt8(best)
    }

    public func palette(root: Int, count: Int) -> [UInt8] {
        guard count > 0 else { return [] }
        let rootClamped = max(0, min(127, root))
        var result: [Int] = []
        var used = Set<Int>()

        func add(_ p: Int) {
            let c = max(0, min(127, p))
            if used.insert(c).inserted {
                result.append(c)
            }
        }

        let iv = intervals
        var pitch = rootClamped
        var step = 0
        add(pitch)
        var guardCount = 0
        while result.count < count && guardCount < 400 {
            pitch += iv[step % iv.count]
            step += 1
            guardCount += 1
            if pitch > 127 { break }
            add(pitch)
        }

        pitch = rootClamped
        step = 0
        guardCount = 0
        while result.count < count && guardCount < 400 {
            pitch -= iv[step % iv.count]
            step += 1
            guardCount += 1
            if pitch < 0 { break }
            add(pitch)
        }

        var fill = 0
        while result.count < count && fill <= 127 {
            add(fill)
            fill += 1
        }
        return result.map { UInt8($0) }
    }

    /// "C Major". Chromatic does not name a tonic.
    public func selectionLabel(root: Int) -> String {
        if self == .chromatic { return title }
        return "\(NoteNames.names[normalized(root)]) \(title)"
    }

    private func normalized(_ root: Int) -> Int {
        ((root % 12) + 12) % 12
    }
}
