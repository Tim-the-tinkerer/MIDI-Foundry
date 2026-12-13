import AVFoundation
import AudioToolbox

/// Independent instances preserve the workspace-specific signal paths and lifecycle.
@MainActor
public final class PlaybackAudioGraph {
    public let engine = AVAudioEngine()
    public let reverb = AVAudioUnitReverb()
    public let gainNode = AVAudioMixerNode()
    public private(set) var synth: AVAudioUnit?
    public var audioUnit: AudioUnit? { synth?.audioUnit }

    public init() {}

    public func attachSynth(_ unit: AVAudioUnit) {
        synth = unit
        engine.attach(unit)
    }

    public func attachEffects(drySource: AVAudioNode? = nil) {
        engine.attach(reverb)
        engine.attach(gainNode)
        if let drySource { engine.attach(drySource) }
        DLSSynth.prepareChamber(reverb)
    }

    public func connectEffects(input: AVAudioNode, drySource: AVAudioNode? = nil) {
        engine.connect(input, to: reverb, format: nil)
        engine.connect(reverb, to: gainNode, format: nil)
        if let drySource { engine.connect(drySource, to: gainNode, format: nil) }
        engine.connect(gainNode, to: engine.mainMixerNode, format: nil)
    }

    public func prepareAndStart() throws {
        engine.prepare()
        try engine.start()
    }

    public func ensureRunning() throws {
        if !engine.isRunning { try engine.start() }
    }

    public func applyLevel(_ level: PlaybackLevel, alsoMainMixer: Bool = false) {
        gainNode.outputVolume = level.gain
        if alsoMainMixer { engine.mainMixerNode.outputVolume = level.gain }
    }
}

public extension DLSSynth {
    static func send(_ message: SynthMessage, to unit: AudioUnit) {
        MusicDeviceMIDIEvent(unit, message.status, message.data1, message.data2, 0)
    }

    static func setChannelLevel(_ channel: UInt8, volume: UInt32, expression: UInt32, on unit: AudioUnit) {
        send(.control(channel, 7, volume), to: unit)
        send(.control(channel, 11, expression), to: unit)
    }

    static func silence(_ channel: UInt8, on unit: AudioUnit) {
        send(.control(channel, 123, 0), to: unit)
        send(.control(channel, 120, 0), to: unit)
    }

    static func selectGMProgram(_ program: UInt8, channel: UInt8, on unit: AudioUnit) {
        send(.control(channel, 0, 0), to: unit)
        send(.control(channel, 32, 0), to: unit)
        send(.program(channel, program), to: unit)
    }
}
