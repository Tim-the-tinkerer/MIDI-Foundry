import AudioCore
import AppKit
import AVFoundation
import AudioToolbox
import Combine
import Foundation

@MainActor
final class PlaybackEngine: NSObject, ObservableObject {
    @Published private(set) var song: EncodedSong?
    @Published private(set) var isPlaying = false
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0
    @Published var volume: Double = 0.85 {
        didSet { applyVolume() }
    }
    @Published var reverbEnabled = true {
        didSet { applyReverb() }
    }
    @Published var looping = false
    @Published private(set) var engineLabel = "—"
    @Published var errorMessage: String?
    @Published var previewPitch: UInt8?

    private let audio = PlaybackAudioGraph()
    private var synthReady = false
    private let ticker = PlaybackTicker()
    private var clock = PlaybackClock()
    private var lastDispatchTime: TimeInterval = 0
    private var sounding = Set<Int>()
    private var lastProgram: UInt8?
    private var lastProgramForChannel: [UInt8: UInt8] = [:]
    private var seeking = false
    private var deferredOffs: [EncodedNote] = []
    private var lastUIPublish: CFTimeInterval = 0
    private static let uiInterval: CFTimeInterval = 1.0 / 24.0

    private var synthAU: AudioUnit? { audio.audioUnit }

    override init() {
        super.init()
        bootstrapAudio()
    }

    func load(_ song: EncodedSong?) {
        stop()
        self.song = song
        duration = max(song?.durationSeconds ?? 0, 0)
        currentTime = 0
        lastDispatchTime = 0
        deferredOffs.removeAll()
        errorMessage = nil
        lastUIPublish = 0
    }

    /// Swap the encoded song without resetting the transport to zero.
    func replace(_ song: EncodedSong, restartVoices: Bool = true) {
        let playing = isPlaying
        let old = self.song
        var pos = currentPlaybackTime()
        let tempoChanged = old.map { abs($0.spec.tempoBPM - song.spec.tempoBPM) > 0.01 } ?? false
        if tempoChanged, let old,
           old.spec.scheme == song.spec.scheme,
           old.spec.unitTicks == song.spec.unitTicks,
           old.payload.count == song.payload.count {
            let tick = old.tick(at: pos)
            pos = EncodedNote.seconds(tick: tick, tempoBPM: song.spec.tempoBPM, tpq: song.ticksPerQuarter)
        }
        self.song = song
        duration = max(song.durationSeconds, 0)
        let clamped = min(max(0, pos), max(0, duration))
        currentTime = clamped
        if playing, restartVoices {
            allSoundOff()
            sounding.removeAll()
            deferredOffs.removeAll()
            lastDispatchTime = clamped
            clock.time = clamped
            clock.anchor = Date()
            applyVolume()
            sendProgram(song.spec.program)
            if song.spec.performance {
                sendProgram(PerformanceLayer.bassProgram(column: 0), channel: PerformanceLayer.bassChannel)
                sendProgram(PerformanceLayer.padProgram, channel: PerformanceLayer.padChannel)
                sendProgram(0, channel: PerformanceLayer.drumChannel)
            }
            startHeldNotes(at: clamped)
        } else if !playing || tempoChanged {
            lastDispatchTime = clamped
            clock.time = clamped
            if playing { clock.anchor = Date() }
        }
    }

    private func currentPlaybackTime() -> TimeInterval {
        if isPlaying, let position = clock.position() {
            return position
        }
        return currentTime
    }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func play() {
        guard let song, !song.payload.isEmpty else { return }
        if !synthReady || audio.synth == nil {
            errorMessage = "Synth isn’t ready yet — try Play again in a moment."
            return
        }
        errorMessage = nil
        if currentTime >= duration - 0.04 {
            currentTime = 0
            lastDispatchTime = 0
        }
        ensureEngineRunning()
        allSoundOff()
        sounding.removeAll()
        deferredOffs.removeAll()
        applyVolume()
        lastProgramForChannel.removeAll()
        sendProgram(song.spec.program)
        if song.spec.performance {
            sendProgram(PerformanceLayer.bassProgram(column: 0), channel: PerformanceLayer.bassChannel)
            sendProgram(PerformanceLayer.padProgram, channel: PerformanceLayer.padChannel)
            sendProgram(0, channel: PerformanceLayer.drumChannel)
        }
        clock.time = currentTime
        lastDispatchTime = currentTime
        clock.anchor = Date()
        isPlaying = true
        startHeldNotes(at: currentTime)
        startTick()
    }

    func pause() {
        let pos = currentPlaybackTime()
        isPlaying = false
        clock.anchor = nil
        currentTime = pos
        lastDispatchTime = pos
        clock.time = pos
        allSoundOff()
        sounding.removeAll()
        stopTick()
    }

    func stop() {
        isPlaying = false
        clock.anchor = nil
        currentTime = 0
        lastDispatchTime = 0
        deferredOffs.removeAll()
        allSoundOff()
        sounding.removeAll()
        stopTick()
    }

    func seek(to time: TimeInterval) {
        let clamped = min(max(0, time), max(0, duration))
        seeking = true
        currentTime = clamped
        lastDispatchTime = clamped
        clock.time = clamped
        deferredOffs.removeAll()
        if isPlaying {
            clock.anchor = Date()
            allSoundOff()
            sounding.removeAll()
            applyVolume()
            startHeldNotes(at: clamped)
        }
        seeking = false
    }

    func beginScrub() {
        seeking = true
        if isPlaying {
            allSoundOff()
            sounding.removeAll()
        }
    }

    func scrub(to time: TimeInterval) {
        currentTime = min(max(0, time), max(0, duration))
    }

    func endScrub() {
        seeking = false
        seek(to: currentTime)
    }

    func activeNotes() -> [EncodedNote] {
        song?.soundingNotes(at: currentTime) ?? []
    }

    func activePitches() -> Set<UInt8> {
        Set(activeNotes().filter { $0.role == .data }.map(\.pitch))
    }

    func noteOnPreview(_ pitch: UInt8) {
        if previewPitch == pitch { return }
        let previous = previewPitch
        previewPitch = pitch
        guard let au = synthAU else { return }
        if let previous {
            DLSSynth.send(.noteOff(0, previous), to: au)
        }
        applyVolume()
        if let program = song?.spec.program {
            sendProgram(program)
        }
        DLSSynth.send(.noteOn(0, pitch, scaledVelocity(96)), to: au)
    }

    func noteOffPreview(_ pitch: UInt8) {
        if previewPitch == pitch { previewPitch = nil }
        guard let au = synthAU else { return }
        DLSSynth.send(.noteOff(0, pitch), to: au)
    }

    // MARK: - Audio

    private func bootstrapAudio() {
        DLSSynth.instantiate { [weak self] unit, _ in
            Task { @MainActor in
                guard let self else { return }
                if let unit {
                    self.attachSynth(unit)
                } else {
                    self.engineLabel = "No synth"
                    self.errorMessage = "Couldn’t open the macOS General MIDI synth."
                }
            }
        }
    }

    private func attachSynth(_ unit: AVAudioUnit) {
        audio.attachSynth(unit)
        audio.attachEffects()
        applyReverb()
        audio.connectEffects(input: unit)
        applyVolume()
        do {
            try audio.prepareAndStart()
            synthReady = true
            engineLabel = "DLS Synth"
        } catch {
            engineLabel = "No synth"
            errorMessage = error.localizedDescription
        }
    }

    private func ensureEngineRunning() {
        do {
            try audio.ensureRunning()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyVolume() {
        let level = PlaybackLevel(volume)
        audio.applyLevel(level, alsoMainMixer: true)
        guard let au = synthAU else { return }
        let feedAudible = song?.spec.feedAudible ?? false
        for channel in UInt8(0)..<16 {
            let muted = channel == 15 && !feedAudible
            DLSSynth.setChannelLevel(channel, volume: muted ? 0 : level.controller,
                                     expression: muted ? 0 : 127, on: au)
        }
    }

    private func applyReverb() {
        audio.reverb.wetDryMix = reverbEnabled ? 18 : 0
    }

    private func scaledVelocity(_ velocity: UInt8) -> UInt32 {
        PlaybackLevel(volume).scaledVelocity(velocity)
    }

    private func sendProgram(_ program: UInt8, channel: UInt8 = 0) {
        guard let au = synthAU else { return }
        if lastProgramForChannel[channel] != program {
            DLSSynth.send(.program(channel, program), to: au)
            lastProgramForChannel[channel] = program
        }
        if channel == 0 { lastProgram = program }
    }

    private func sendCC(_ channel: UInt8, controller: UInt8, value: UInt8) {
        guard let au = synthAU else { return }
        DLSSynth.send(.control(channel, controller, UInt32(value)), to: au)
    }

    private func startHeldNotes(at time: TimeInterval) {
        guard let song else { return }
        deferredOffs.removeAll()
        var notes = song.soundingNotes(at: time)
        if !song.spec.feedAudible {
            notes.removeAll { $0.role == .feed }
        }
        notes.sort { roleRank($0.role) < roleRank($1.role) }
        for note in notes {
            startNote(note)
        }
        applyPerformanceControllers(at: time, song: song)
    }

    /// Fire every note-on / note-off in `(last, now]`, offs before ons at the same tick
    /// so repeated pitches retrigger. Notes that start and end in one hitch stay on
    /// until the next callback so they still speak.
    private func dispatchEvents(from last: TimeInterval, to now: TimeInterval, song: EncodedSong) {
        let t0 = song.tick(at: last)
        let t1 = song.tick(at: now)
        guard t1 > t0 else { return }

        for note in deferredOffs {
            stopNote(note)
        }
        deferredOffs.removeAll()

        let notes = song.notes(overlappingFrom: last, to: now).filter {
            song.spec.feedAudible || $0.role != .feed
        }

        struct Event {
            var tick: Int
            var on: Bool
            var note: EncodedNote
            var key: Int
        }
        var events: [Event] = []
        events.reserveCapacity(notes.count * 2)
        // Pair each note with its place in this list. EncodedNote.id is reused
        // across data, drums, and pads, so it cannot tell those notes apart.
        for (key, note) in notes.enumerated() {
            if note.startTick > t0 && note.startTick <= t1 {
                events.append(Event(tick: note.startTick, on: true, note: note, key: key))
            }
            if note.endTick > t0 && note.endTick <= t1 {
                events.append(Event(tick: note.endTick, on: false, note: note, key: key))
            }
        }
        events.sort { a, b in
            if a.tick != b.tick { return a.tick < b.tick }
            if a.on != b.on { return !a.on && b.on }
            return roleRank(a.note.role) < roleRank(b.note.role)
        }

        var started = Set<Int>()
        for event in events {
            if event.on {
                startNote(event.note)
                started.insert(event.key)
            } else if started.contains(event.key) {
                deferredOffs.append(event.note)
            } else {
                stopNote(event.note)
            }
        }
        applyPerformanceControllers(at: now, song: song)
    }

    private func roleRank(_ role: NoteRole) -> Int {
        switch role {
        case .data: return 0
        case .bass: return 1
        case .pad: return 2
        case .feed: return 3
        case .accent: return 4
        case .percussion: return 5
        }
    }

    private func applyPerformanceControllers(at time: TimeInterval, song: EncodedSong) {
        guard song.spec.performance, let col = song.playheadColumn(at: time) else { return }
        sendProgram(PerformanceLayer.bassProgram(column: col), channel: PerformanceLayer.bassChannel)
        sendCC(PerformanceLayer.bassChannel, controller: 10, value: PerformanceLayer.pan(column: col))
        sendCC(PerformanceLayer.padChannel, controller: 10, value: PerformanceLayer.pan(column: col))
        // The MIDI writer samples expression every 16 columns and holds that value.
        let exprCol = (col / 16) * 16
        sendCC(PerformanceLayer.bassChannel, controller: 11, value: PerformanceLayer.expression(payload: song.payload, column: exprCol))
    }

    private func startNote(_ note: EncodedNote) {
        guard let au = synthAU, let song else { return }
        switch note.role {
        case .data:
            sendProgram(song.spec.program, channel: 0)
        case .bass:
            sendProgram(PerformanceLayer.bassProgram(column: max(0, note.column)), channel: note.channel)
        case .pad:
            sendProgram(PerformanceLayer.padProgram, channel: note.channel)
        case .feed, .percussion, .accent:
            break
        }
        let vel = scaledVelocity(note.velocity)
        if vel == 0 { return }
        DLSSynth.send(.noteOn(note.channel, note.pitch, vel), to: au)
        sounding.insert(note.id)
    }

    private func stopNote(_ note: EncodedNote) {
        guard let au = synthAU else { return }
        DLSSynth.send(.noteOff(note.channel, note.pitch), to: au)
        sounding.remove(note.id)
    }

    private func allSoundOff() {
        guard let au = synthAU else { return }
        for channel in UInt8(0)..<16 {
            DLSSynth.silence(channel, on: au)
        }
        lastProgram = nil
        lastProgramForChannel.removeAll()
        deferredOffs.removeAll()
    }

    private func startTick() {
        stopTick()
        let timer = Timer(
            timeInterval: PlaybackTicker.interval,
            target: self,
            selector: #selector(handleTick),
            userInfo: nil,
            repeats: true
        )
        ticker.start(timer)
    }

    @objc private func handleTick() {
        tickOnce()
    }

    private func stopTick() {
        ticker.stop()
    }

    private func tickOnce() {
        guard isPlaying, !seeking, var time = clock.position() else { return }
        if time >= duration {
            if looping, duration > 0.05 {
                allSoundOff()
                sounding.removeAll()
                currentTime = 0
                lastDispatchTime = 0
                clock.time = 0
                clock.anchor = Date()
                time = 0
                startHeldNotes(at: 0)
            } else {
                currentTime = duration
                stop()
                currentTime = duration
                return
            }
        }
        if let song {
            dispatchEvents(from: lastDispatchTime, to: time, song: song)
        }
        lastDispatchTime = time
        let now = CFAbsoluteTimeGetCurrent()
        if now - lastUIPublish >= Self.uiInterval {
            lastUIPublish = now
            currentTime = time
        }
    }
}
