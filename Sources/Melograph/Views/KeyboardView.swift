import MusicUI
import SwiftUI

struct KeyboardView: View {
    let pitchMin: Int
    let pitchMax: Int
    let active: Set<UInt8>
    var scaleClasses: Set<Int>? = nil
    var onNoteOn: (UInt8) -> Void
    var onNoteOff: (UInt8) -> Void

    var body: some View {
        PianoKeyboard(range: KeyboardGeometry.displayRange(low: pitchMin, high: pitchMax,
                      bounds: 21...108, padding: 2, minimumSpan: 16), active: active,
                      color: keyColor, onDown: onNoteOn, onUp: onNoteOff)
    }

    private func keyColor(_ pitch: Int, _ black: Bool, _ lit: Bool) -> Color {
        let inScale = scaleClasses?.contains(pitch % 12) ?? true
        if lit { return Color.accentColor.opacity(black ? 1 : 0.85) }
        if black {
            return inScale ? Color(red: 0.08, green: 0.08, blue: 0.09)
                           : Color(red: 0.42, green: 0.43, blue: 0.46)
        }
        return inScale ? Color(red: 0.97, green: 0.97, blue: 0.94)
                       : Color(red: 0.78, green: 0.79, blue: 0.81)
    }
}
