import MusicCore
import MusicUI
import SwiftUI

struct PianoRollView: View {
    let notes: [NoteEvent]
    let duration: TimeInterval
    let currentTime: TimeInterval
    let pitchMin: UInt8
    let pitchMax: UInt8
    let active: Set<UInt8>
    /// Pitch classes in the selected scale. Nil draws every row the usual way.
    var scaleClasses: Set<Int>? = nil
    var ghosts: [NoteEvent] = []
    var editing = false
    var onSeek: (TimeInterval) -> Void
    var onRemove: ((Int) -> Void)? = nil

    @State private var hoveredNoteID: Int?

    var body: some View {
        GeometryReader { geo in
            let layout = makeLayout(size: geo.size)
            PianoRollSurface(background: Color(nsColor: .controlBackgroundColor),
                             border: editing ? Color.accentColor.opacity(0.85) : Color.primary.opacity(0.08),
                             radius: 12, borderWidth: editing ? 1.5 : 1,
                             draw: { ctx, size in
                drawGrid(ctx: ctx, size: size, layout: layout)
                drawGhosts(ctx: ctx, size: size, layout: layout)
                drawNotes(ctx: ctx, size: size, layout: layout)
                layout.drawPlayhead(ctx, size: size, time: currentTime, color: .orange, lineWidth: 1.5)
            }, onDrag: { point in
                guard !editing else { return }
                onSeek(layout.time(at: point.x, width: geo.size.width))
            }, onEnd: { point in
                guard editing else { return }
                if let id = noteID(at: point, size: geo.size, layout: layout) { onRemove?(id) }
                else { onSeek(layout.time(at: point.x, width: geo.size.width)) }
            })
            .onContinuousHover { phase in
                guard editing else {
                    hoveredNoteID = nil
                    return
                }
                switch phase {
                case .active(let location):
                    hoveredNoteID = noteID(at: location, size: geo.size, layout: layout)
                case .ended:
                    hoveredNoteID = nil
                }
            }
        }
    }

    private typealias Layout = PianoRollGeometry

    private func makeLayout(size: CGSize) -> Layout {
        Layout(size: size, pitchMin: Int(pitchMin), pitchMax: Int(pitchMax), bounds: 21...108,
               padding: 2, minimumSpan: 12, duration: duration, currentTime: currentTime,
               minimumDuration: 0.01, fullWindowLimit: 24, scrollingWindow: 16, lookBehind: 0.25)
    }

    private func drawGrid(ctx: GraphicsContext, size: CGSize, layout: Layout) {
        let usable = size.width - layout.leftGutter
        for i in 0..<layout.pitchCount {
            let pitch = layout.pitchHi - i
            let y = 4 + CGFloat(i) * layout.rowH
            let inScale = scaleClasses?.contains(pitch % 12) ?? true
            if !inScale {
                var row = Path()
                row.addRect(CGRect(x: layout.leftGutter, y: y, width: usable, height: layout.rowH))
                ctx.fill(row, with: .color(Color.primary.opacity(0.09)))
            } else if NoteNames.isBlackKey(pitch) {
                var row = Path()
                row.addRect(CGRect(x: layout.leftGutter, y: y, width: usable, height: layout.rowH))
                ctx.fill(row, with: .color(Color.primary.opacity(0.045)))
            }
            if pitch % 12 == 0 {
                var line = Path()
                line.move(to: CGPoint(x: layout.leftGutter, y: y + layout.rowH))
                line.addLine(to: CGPoint(x: size.width, y: y + layout.rowH))
                ctx.stroke(line, with: .color(Color.primary.opacity(0.08)), lineWidth: 1)

                let name = Text(NoteNames.name(UInt8(pitch)))
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundColor(.secondary)
                ctx.draw(name, at: CGPoint(x: 20, y: y + layout.rowH * 0.5), anchor: .center)
            }
        }

        let beats = max(1, Int(layout.window / 0.5))
        for b in 0...beats {
            let t = layout.windowStart + Double(b) * 0.5
            let x = layout.x(at: t, width: size.width)
            var line = Path()
            line.move(to: CGPoint(x: x, y: 4))
            line.addLine(to: CGPoint(x: x, y: size.height - 4))
            ctx.stroke(line, with: .color(Color.primary.opacity(b % 2 == 0 ? 0.08 : 0.04)), lineWidth: 1)
        }
    }

    private func drawGhosts(ctx: GraphicsContext, size: CGSize, layout: Layout) {
        for note in ghosts {
            guard let rect = layout.noteRect(pitch: Int(note.pitch), start: note.start, end: note.end,
                                             width: size.width, inset: 1) else { continue }
            let path = Path(roundedRect: rect, cornerRadius: min(3, rect.height / 2))
            ctx.fill(path, with: .color(Color.primary.opacity(0.22)))
        }
    }

    private func drawNotes(ctx: GraphicsContext, size: CGSize, layout: Layout) {
        for note in notes {
            guard let rect = barRect(note: note, size: size, layout: layout) else { continue }
            let path = Path(roundedRect: rect, cornerRadius: min(3, rect.height / 2))
            let lit = active.contains(note.pitch) && currentTime >= note.start && currentTime < note.end
            let alpha = 0.45 + note.amplitude * 0.55
            let color: Color
            if editing && hoveredNoteID == note.id {
                color = Color.red.opacity(0.85)
            } else if lit {
                color = Color.yellow.opacity(0.95)
            } else {
                color = Color.accentColor.opacity(alpha)
            }
            ctx.fill(path, with: .color(color))
        }
    }

    private func barRect(note: NoteEvent, size: CGSize, layout: Layout) -> CGRect? {
        layout.noteRect(pitch: Int(note.pitch), start: note.start, end: note.end,
                        width: size.width, inset: 1, minimumWidth: 3)
    }

    private func noteID(at point: CGPoint, size: CGSize, layout: Layout) -> Int? {
        for note in notes.reversed() {
            guard let rect = barRect(note: note, size: size, layout: layout), rect.contains(point) else { continue }
            return note.id
        }
        return nil
    }

}
