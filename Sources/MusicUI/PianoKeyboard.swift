#if canImport(SwiftUI)
import SwiftUI

/// Shared keyboard renderer. Workspace adapters choose the range and visual palette.
public struct PianoKeyboard: View {
    private let range: ClosedRange<Int>
    private let active: Set<UInt8>
    private let roundedWhiteKeys: Bool
    private let color: (Int, Bool, Bool) -> Color
    private let onDown: (UInt8) -> Void
    private let onUp: (UInt8) -> Void
    @State private var held: UInt8?

    public init(range: ClosedRange<Int>, active: Set<UInt8>, roundedWhiteKeys: Bool = false,
                color: @escaping (Int, Bool, Bool) -> Color,
                onDown: @escaping (UInt8) -> Void, onUp: @escaping (UInt8) -> Void) {
        self.range = range; self.active = active; self.roundedWhiteKeys = roundedWhiteKeys
        self.color = color; self.onDown = onDown; self.onUp = onUp
    }

    public var body: some View {
        GeometryReader { geo in
            let whites = KeyboardGeometry.whitePitches(in: range)
            let width = geo.size.width / CGFloat(max(1, whites.count))
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(whites, id: \.self) { pitch in
                        key(pitch, black: false, width: width, height: geo.size.height)
                    }
                }
                ForEach(KeyboardGeometry.blackPitches(in: range), id: \.self) { pitch in
                    let x = CGFloat(KeyboardGeometry.whitesBefore(pitch, in: whites)) * width - width * 0.31
                    key(pitch, black: true, width: width * 0.62, height: geo.size.height * 0.62)
                        .offset(x: x)
                }
            }
        }
        .onDisappear { release() }
        .onChange(of: range) { _ in release() }
    }

    private func key(_ pitch: Int, black: Bool, width: CGFloat, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: black || roundedWhiteKeys ? 3 : 0, style: .continuous)
        return shape.fill(color(pitch, black, active.contains(UInt8(pitch))))
            .overlay(shape.strokeBorder(Color.black.opacity(black ? 0.4 : 0.23), lineWidth: 0.6))
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    let note = UInt8(pitch)
                    guard held != note else { return }
                    release()
                    held = note
                    onDown(note)
                }
                .onEnded { _ in release() })
            .accessibilityLabel(Text("MIDI note \(pitch)"))
    }

    private func release() {
        guard let note = held else { return }
        held = nil
        onUp(note)
    }
}
#endif
