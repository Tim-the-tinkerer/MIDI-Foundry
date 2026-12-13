import MusicUI
import SwiftUI

struct KeyboardView: View {
    let lo: Int
    let hi: Int
    let active: Set<UInt8>
    let palette: Set<UInt8>
    var onDown: (UInt8) -> Void
    var onUp: (UInt8) -> Void

    var body: some View {
        PianoKeyboard(range: KeyboardGeometry.displayRange(low: lo, high: hi, bounds: 0...127),
                      active: active, roundedWhiteKeys: true, color: keyColor, onDown: onDown, onUp: onUp)
    }

    private func keyColor(_ pitch: Int, _ black: Bool, _ lit: Bool) -> Color {
        if lit { return Theme.gold }
        if black { return Color(red: 0.10, green: 0.10, blue: 0.12) }
        if palette.contains(UInt8(pitch)) { return Color(red: 0.96, green: 0.93, blue: 0.82) }
        return Color(red: 0.94, green: 0.94, blue: 0.91)
    }
}
