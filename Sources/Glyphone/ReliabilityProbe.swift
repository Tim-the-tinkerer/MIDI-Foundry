import AppKit
import Foundation

/// How far a Glyphone file can be pushed before the bytes no longer come back.
///
/// Decode keeps a channel-0 note only when the column midpoint
/// `column * unit + unit / 2` falls inside the note. The probe writes a real
/// MIDI file, then shifts, trims, and quantizes those notes until decode
/// disagrees with the payload.
enum ReliabilityProbe {
    struct Margin: Equatable {
        var scheme: Scheme
        var label: String
        var ticks: Int
        var clean: Bool
        var late: Int
        var early: Int
        var trimEnd: Int
        var trimStart: Int
        /// Smallest quantize grid, in ticks, that loses a byte. Nil when every
        /// grid up to twice the column length still decodes.
        var quantizeBad: Int?
    }

    /// Bytes where consecutive columns do not hold a pitch, so each note is one column.
    static func hostile(for scheme: Scheme) -> Data {
        switch scheme {
        case .auto, .cluster:
            return Data((0..<32).map { $0 % 2 == 0 ? UInt8(0x55) : UInt8(0xAA) })
        case .stream, .dyad:
            var nibbles: [UInt8] = []
            var n: UInt8 = 0
            while nibbles.count < 64 {
                nibbles.append(n)
                n = (n + 1) % 16
            }
            var bytes: [UInt8] = []
            var i = 0
            while i + 1 < nibbles.count {
                bytes.append((nibbles[i] << 4) | nibbles[i + 1])
                i += 2
            }
            return Data(bytes)
        }
    }

    static func report(userPayload: Data?, spec: EncodeSpec, schemes: [Scheme]) -> String {
        var lines: [String] = []
        lines.append("Glyphone reliability")
        lines.append("")
        lines.append("A clean file still round-trips at 1 tick per column. A byte is lost when a note")
        lines.append("moves so the column midpoint falls outside it. Late and early are the largest")
        lines.append("shifts, in ticks, that still decode. Trim is how many ticks can be cut from the")
        lines.append("end or the start of each note. Quantize is the smallest grid that loses a byte.")
        lines.append("One tick past a number, the payload is wrong.")
        lines.append("")
        lines.append("With compression on, that first wrong wire byte also fails the CRC. A compressed")
        lines.append("payload does not come back partially.")
        lines.append("")
        lines.append(table(title: "Hostile payload — every column changes", payloads: schemes.map { scheme in
            (scheme, hostile(for: scheme), "\(hostile(for: scheme).count) bytes")
        }, spec: spec))

        if let userPayload {
            if userPayload.isEmpty {
                lines.append("")
                lines.append("This document is empty.")
            } else {
                let cap = 128
                let used = userPayload.prefix(cap)
                let note = userPayload.count > cap
                    ? "first \(cap) of \(userPayload.count) bytes"
                    : "\(userPayload.count) bytes"
                lines.append("")
                lines.append(table(title: "This document (\(note))", payloads: schemes.map { ($0, Data(used), note) }, spec: spec))
                lines.append("")
                lines.append("Held pitches survive longer than the hostile row. The hostile row is the edge.")
            }
        }
        return lines.joined(separator: "\n")
    }

    static func measure(scheme: Scheme, ticks: Int, payload: Data, spec base: EncodeSpec) -> Margin {
        var spec = base
        spec.scheme = scheme
        spec.compression = .none
        spec.performance = false
        spec.feedAudible = false
        spec.setUnitTicks(ticks)
        let song = EncodeEngine.encode(payload: payload, spec: spec)
        let notes = MIDICodec.parseLenient(data: MIDICodec.write(song: song)).notes
        let expected = song.payload
        let clean = EncodeEngine.decode(
            notes: notes,
            spec: song.spec,
            byteCount: expected.count,
            tpq: EncodeSpec.ticksPerQuarter
        ) == expected
        guard clean else {
            return Margin(
                scheme: scheme,
                label: song.spec.lengthLabel,
                ticks: ticks,
                clean: false,
                late: 0,
                early: 0,
                trimEnd: 0,
                trimStart: 0,
                quantizeBad: nil
            )
        }

        let late = largest(upTo: ticks) { shift in
            survives(notes, spec: song.spec, expected: expected) { note in
                moved(note, start: note.startTick + shift, end: note.endTick + shift)
            }
        }
        let early = largest(upTo: ticks) { shift in
            survives(notes, spec: song.spec, expected: expected) { note in
                moved(note, start: note.startTick - shift, end: note.endTick - shift)
            }
        }
        let trimEnd = largest(upTo: ticks) { cut in
            survives(notes, spec: song.spec, expected: expected) { note in
                moved(note, start: note.startTick, end: note.endTick - cut)
            }
        }
        let trimStart = largest(upTo: ticks) { cut in
            survives(notes, spec: song.spec, expected: expected) { note in
                moved(note, start: note.startTick + cut, end: note.endTick)
            }
        }
        let cap = max(ticks * 2 + 2, 4)
        var quantizeBad: Int?
        var grid = 2
        while grid <= cap {
            let tooFar = notes.contains { note in
                guard note.channel == 0 else { return false }
                let delta = snap(note.startTick, grid: grid) - note.startTick
                return delta > late || delta < -early
            }
            if tooFar {
                let ok = survives(notes, spec: song.spec, expected: expected) { note in
                    let delta = snap(note.startTick, grid: grid) - note.startTick
                    return moved(note, start: note.startTick + delta, end: note.endTick + delta)
                }
                if !ok {
                    quantizeBad = grid
                    break
                }
            }
            grid += 1
        }
        return Margin(
            scheme: scheme,
            label: song.spec.lengthLabel,
            ticks: ticks,
            clean: true,
            late: late,
            early: early,
            trimEnd: trimEnd,
            trimStart: trimStart,
            quantizeBad: quantizeBad
        )
    }

    static func show(_ text: String) {
        let textView = NSTextView()
        textView.string = text
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = true
        textView.backgroundColor = NSColor.textBackgroundColor
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: 780, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 820, height: 560))
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.documentView = textView

        let window = NSWindow(
            contentRect: scroll.frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Reliability"
        window.contentView = scroll
        window.setContentSize(NSSize(width: 820, height: 560))
        window.contentMinSize = NSSize(width: 640, height: 320)
        window.isReleasedWhenClosed = false
        window.center()
        panel?.close()
        panel = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private static var panel: NSWindow?

    // MARK: - Grid

    private static func grids() -> [(label: String, ticks: Int)] {
        var rows: [(String, Int)] = (1...8).map { ("\($0) tick\($0 == 1 ? "" : "s")", $0) }
        for unit in NoteUnit.allCases {
            let ticks = unit.ticks(tpq: EncodeSpec.ticksPerQuarter)
            if rows.contains(where: { $0.1 == ticks }) { continue }
            rows.append((unit.title, ticks))
        }
        return rows.sorted { $0.1 < $1.1 }
    }

    private static func table(
        title: String,
        payloads: [(Scheme, Data, String)],
        spec: EncodeSpec
    ) -> String {
        var lines = [title, ""]
        lines.append(
            "\(pad("scheme", 8)) \(pad("length", 16)) \(pad("ticks", 6)) \(pad("late", 6)) \(pad("early", 6)) \(pad("trim end", 9)) \(pad("trim start", 11)) quantize"
        )
        for (index, item) in payloads.enumerated() {
            if index > 0 { lines.append("") }
            for grid in grids() {
                let margin = measure(scheme: item.0, ticks: grid.1, payload: item.1, spec: spec)
                lines.append(line(margin))
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func line(_ margin: Margin) -> String {
        let quantize = margin.quantizeBad.map(String.init) ?? "none"
        let late = margin.clean ? String(margin.late) : "FAIL"
        let early = margin.clean ? String(margin.early) : "FAIL"
        let trimEnd = margin.clean ? String(margin.trimEnd) : "FAIL"
        let trimStart = margin.clean ? String(margin.trimStart) : "FAIL"
        return "\(pad(margin.scheme.rawValue, 8)) \(pad(margin.label, 16)) \(pad(String(margin.ticks), 6)) \(pad(late, 6)) \(pad(early, 6)) \(pad(trimEnd, 9)) \(pad(trimStart, 11)) \(quantize)"
    }

    private static func pad(_ text: String, _ width: Int) -> String {
        if text.count >= width { return text }
        return text + String(repeating: " ", count: width - text.count)
    }

    private static func largest(upTo limit: Int, test: (Int) -> Bool) -> Int {
        guard limit >= 0, test(0) else { return 0 }
        var best = 0
        var hi = limit
        while best < hi {
            let mid = best + (hi - best + 1) / 2
            if test(mid) {
                best = mid
            } else {
                hi = mid - 1
            }
        }
        return best
    }

    private static func survives(
        _ notes: [EncodedNote],
        spec: EncodeSpec,
        expected: Data,
        edit: (EncodedNote) -> EncodedNote?
    ) -> Bool {
        let edited = notes.compactMap { note -> EncodedNote? in
            guard note.channel == 0 else { return note }
            return edit(note)
        }
        let got = EncodeEngine.decode(
            notes: edited,
            spec: spec,
            byteCount: expected.count,
            tpq: EncodeSpec.ticksPerQuarter
        )
        return got == expected
    }

    /// A cut that reaches the start deletes the note. A zero-length note is not a note.
    private static func moved(_ note: EncodedNote, start: Int, end: Int) -> EncodedNote? {
        guard end > start else { return nil }
        return EncodedNote(
            id: note.id,
            pitch: note.pitch,
            velocity: note.velocity,
            channel: note.channel,
            startTick: start,
            endTick: end,
            column: note.column,
            role: note.role
        )
    }

    /// Nearest tick on `grid`. A tie moves to the later tick.
    private static func snap(_ tick: Int, grid: Int) -> Int {
        let g = max(1, grid)
        if tick >= 0 {
            return ((tick + g / 2) / g) * g
        }
        return -(((-tick + g / 2) / g) * g)
    }
}
