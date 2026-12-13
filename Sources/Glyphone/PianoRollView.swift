import MusicCore
import MusicUI
import SwiftUI

struct PianoRollView: View {
    let song: EncodedSong
    let currentTime: TimeInterval
    var onSeek: (TimeInterval) -> Void

    var body: some View {
        GeometryReader { geo in
            let layout = makeLayout(size: geo.size)
            PianoRollSurface(background: Theme.roll, border: Color.white.opacity(0.08), radius: 10,
                             draw: { ctx, size in
                drawGrid(ctx: ctx, size: size, layout: layout)
                drawNotes(ctx: ctx, size: size, layout: layout)
                layout.drawPlayhead(ctx, size: size, time: currentTime, color: Theme.gold, lineWidth: 1.4)
            }, onDrag: { point in
                onSeek(layout.time(at: point.x, width: geo.size.width))
            })
        }
    }

    private typealias Layout = PianoRollGeometry

    private func makeLayout(size: CGSize) -> Layout {
        Layout(size: size, pitchMin: Int(song.pitchMin), pitchMax: Int(song.pitchMax), bounds: 0...127,
               padding: 1, minimumSpan: 8, duration: song.durationSeconds, currentTime: currentTime,
               minimumDuration: 0.25, fullWindowLimit: 12, scrollingWindow: 10, lookBehind: 0.2)
    }

    private func drawGrid(ctx: GraphicsContext, size: CGSize, layout: Layout) {
        let palette = Set(song.spec.palette)
        let usable = size.width - layout.leftGutter
        for i in 0..<layout.pitchCount {
            let pitch = layout.pitchHi - i
            let y = 4 + CGFloat(i) * layout.rowH
            if NoteName.isBlack(pitch) {
                var row = Path()
                row.addRect(CGRect(x: layout.leftGutter, y: y, width: usable, height: layout.rowH))
                ctx.fill(row, with: .color(Color.black.opacity(0.28)))
            }
            if palette.contains(UInt8(pitch)) {
                var row = Path()
                row.addRect(CGRect(x: layout.leftGutter, y: y, width: usable, height: layout.rowH))
                ctx.fill(row, with: .color(Theme.gold.opacity(0.06)))
            }
            if pitch % 12 == 0 {
                var line = Path()
                line.move(to: CGPoint(x: layout.leftGutter, y: y + layout.rowH))
                line.addLine(to: CGPoint(x: size.width, y: y + layout.rowH))
                ctx.stroke(line, with: .color(Color.white.opacity(0.12)), lineWidth: 0.8)
            }
            if layout.rowH >= 10 {
                let name = NoteName.label(pitch)
                ctx.draw(
                    Text(name)
                        .font(.system(size: min(10, layout.rowH - 1), weight: .medium, design: .monospaced))
                        .foregroundColor(palette.contains(UInt8(pitch)) ? Theme.gold : .white.opacity(0.45)),
                    at: CGPoint(x: layout.leftGutter / 2, y: y + layout.rowH / 2)
                )
            }
        }

        let beat = 60.0 / max(1, song.spec.tempoBPM)
        var t = ceil(layout.windowStart / beat) * beat
        while t < layout.windowStart + layout.window {
            let x = layout.x(at: t, width: size.width)
            var line = Path()
            line.move(to: CGPoint(x: x, y: 4))
            line.addLine(to: CGPoint(x: x, y: size.height - 4))
            let bar = Int((t / beat).rounded()) % 4 == 0
            ctx.stroke(line, with: .color(Color.white.opacity(bar ? 0.16 : 0.06)), lineWidth: bar ? 1 : 0.6)
            t += beat
        }
    }

    private func drawNotes(ctx: GraphicsContext, size: CGSize, layout: Layout) {
        let windowEnd = layout.windowStart + layout.window
        for note in song.notes(overlappingFrom: layout.windowStart, to: windowEnd) {
            let start = note.startSeconds(tempoBPM: song.spec.tempoBPM, tpq: song.ticksPerQuarter)
            let end = note.endSeconds(tempoBPM: song.spec.tempoBPM, tpq: song.ticksPerQuarter)
            guard let rect = layout.noteRect(pitch: Int(note.pitch), start: start, end: end,
                                             width: size.width, inset: 0.6, horizontalGap: 0.6) else { continue }
            let path = Path(roundedRect: rect, cornerRadius: min(3, rect.height / 2))
            let lit = start <= currentTime && currentTime < end
            let fill: Color
            switch note.role {
            case .feed:
                fill = Color.white.opacity(lit ? 0.28 : 0.10)
            case .data:
                fill = lit ? Theme.gold : Theme.note
            case .bass:
                fill = lit ? Color(red: 0.35, green: 0.82, blue: 0.72) : Color(red: 0.20, green: 0.55, blue: 0.50)
            case .pad:
                fill = lit ? Color(red: 0.45, green: 0.55, blue: 0.95) : Color(red: 0.28, green: 0.34, blue: 0.62).opacity(0.7)
            case .percussion:
                fill = lit ? Color(red: 0.95, green: 0.55, blue: 0.40) : Color(red: 0.70, green: 0.32, blue: 0.28)
            case .accent:
                fill = lit ? Color(red: 1.0, green: 0.72, blue: 0.30) : Color(red: 0.85, green: 0.45, blue: 0.18)
            }
            ctx.fill(path, with: .color(fill))
        }
    }

}
