import MIDICore
import Foundation

enum MIDIWriter {
    static func data(
        notes: [NoteEvent],
        bpm: Double = 120,
        ppq: Int = 480,
        program: UInt8 = 0,
        title: String = "Melograph"
    ) -> Data {
        let timing = Timing(bpm: bpm, ppq: ppq)
        let track = musicalTrack(
            notes: notes,
            title: title,
            channel: 0,
            program: program,
            timing: timing,
            includeTempo: true
        )
        return smf(format: 0, ppq: ppq, tracks: [track])
    }

    /// Writes a Standard MIDI File format 1 file with a conductor track followed by
    /// Bass, Harmony, and Melody tracks. Unified mode uses the selected program for
    /// all three parts; Separated mode gives Bass and Harmony role-specific voices.
    static func multitrackData(
        notes: [NoteEvent],
        bpm: Double = 120,
        ppq: Int = 480,
        melodyProgram: UInt8 = 0,
        style: ThreePartStyle = .unified,
        title: String = "Melograph"
    ) -> Data {
        let timing = Timing(bpm: bpm, ppq: ppq)
        let parts = NoteSeparator.separate(notes)

        let conductor = conductorTrack(title: title, timing: timing)
        let bassProgram: UInt8 = style == .unified ? melodyProgram : 32
        let harmonyProgram: UInt8 = style == .unified ? melodyProgram : 48
        let bass = musicalTrack(
            notes: parts.bass,
            title: "Bass",
            channel: 0,
            program: bassProgram,
            timing: timing,
            includeTempo: false
        )
        let harmony = musicalTrack(
            notes: parts.harmony,
            title: "Harmony",
            channel: 1,
            program: harmonyProgram,
            timing: timing,
            includeTempo: false
        )
        let melody = musicalTrack(
            notes: parts.melody,
            title: "Melody",
            channel: 2,
            program: melodyProgram,
            timing: timing,
            includeTempo: false
        )

        return smf(format: 1, ppq: ppq, tracks: [conductor, bass, harmony, melody])
    }

    /// Format 1 file: a conductor track, then one musical track per voice.
    static func layeredData(
        voices: [(title: String, notes: [NoteEvent], channel: UInt8, program: UInt8)],
        bpm: Double = 120,
        ppq: Int = 480,
        title: String = "Melograph"
    ) -> Data {
        let timing = Timing(bpm: bpm, ppq: ppq)
        var tracks = [conductorTrack(title: title, timing: timing)]
        for voice in voices {
            tracks.append(
                musicalTrack(
                    notes: voice.notes,
                    title: voice.title,
                    channel: voice.channel,
                    program: voice.program,
                    timing: timing,
                    includeTempo: false
                )
            )
        }
        return smf(format: 1, ppq: ppq, tracks: tracks)
    }

    private struct Timing {
        let ppq: Int
        let usPerQuarter: UInt32
        let ticksPerSecond: Double

        init(bpm: Double, ppq: Int) {
            let safeBPM = max(1, bpm)
            self.ppq = ppq
            self.usPerQuarter = UInt32((60_000_000.0 / safeBPM).rounded())
            self.ticksPerSecond = (safeBPM / 60.0) * Double(ppq)
        }
    }

    private static func conductorTrack(title: String, timing: Timing) -> Data {
        let events = commonMetaEvents(title: title, timing: timing)
        return encodeTrack(events: events)
    }

    private static func musicalTrack(
        notes: [NoteEvent],
        title: String,
        channel: UInt8,
        program: UInt8,
        timing: Timing,
        includeTempo: Bool
    ) -> Data {
        let safeChannel = min(15, channel)
        // 255 is the in-app Theremin. Clamping it would store Gunshot (127).
        let writtenProgram = GMInstruments.generalMIDIProgram(program)
        let writtenTitle = GMInstruments.trackTitle(title, program: program)
        var events: [MIDITimedEvent] = includeTempo ? commonMetaEvents(title: writtenTitle, timing: timing) : []

        if !includeTempo {
            events.append(trackNameEvent(writtenTitle, order: 2))
        }
        if GMInstruments.isTheremin(program) {
            events.append(instrumentNameEvent("Theremin", order: 3))
        }
        events.append(
            MIDITimedEvent(tick: 0, order: 4, bytes: [0xC0 | safeChannel, writtenProgram])
        )

        for note in notes {
            let start = max(0, Int((note.start * timing.ticksPerSecond).rounded()))
            let end = max(start + 1, Int((note.end * timing.ticksPerSecond).rounded()))
            let pitch = min(127, note.pitch)
            events.append(MIDITimedEvent(tick: start, order: 10, bytes: [0x90 | safeChannel, pitch, note.midiVelocity]))
            events.append(MIDITimedEvent(tick: end, order: 9, bytes: [0x80 | safeChannel, pitch, 0]))
        }

        return encodeTrack(events: events)
    }

    private static func commonMetaEvents(title: String, timing: Timing) -> [MIDITimedEvent] {
        [
            MIDITimedEvent(
                tick: 0,
                order: 0, bytes: MIDIFile.meta(0x51, MIDIFile.tempoPayload(Int(timing.usPerQuarter)))
            ),
            MIDITimedEvent(tick: 0, order: 1, bytes: [0xFF, 0x58, 0x04, 4, 2, 24, 8]),
            trackNameEvent(title, order: 2),
        ]
    }

    private static func trackNameEvent(_ name: String, order: Int) -> MIDITimedEvent {
        metaTextEvent(0x03, name, order: order)
    }

    private static func instrumentNameEvent(_ name: String, order: Int) -> MIDITimedEvent {
        metaTextEvent(0x04, name, order: order)
    }

    private static func metaTextEvent(_ type: UInt8, _ name: String, order: Int) -> MIDITimedEvent {
        let nameBytes = Array(name.utf8.prefix(120))
        return MIDITimedEvent(
            tick: 0,
            order: order, bytes: MIDIFile.meta(type, nameBytes)
        )
    }

    private static func encodeTrack(events: [MIDITimedEvent]) -> Data {
        var writer = MIDITrackWriter(encoding: .explicit)
        writer.emitSorted(events)
        writer.endTrack()
        return Data(writer.bytes)
    }

    private static func smf(format: UInt16, ppq: Int, tracks: [Data]) -> Data {
        var data = MIDIFile.header(format: format, trackCount: UInt16(tracks.count), division: UInt16(ppq))
        for track in tracks {
            MIDIFile.appendTrack(track, to: &data)
        }
        return data
    }
}
