import AVFoundation
import AudioToolbox

public enum DLSSynth {
    public static func instantiate(completion: @escaping (AVAudioUnit?, Error?) -> Void) {
        let desc = AudioComponentDescription(
            componentType: kAudioUnitType_MusicDevice,
            componentSubType: kAudioUnitSubType_DLSSynth,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0, componentFlagsMask: 0
        )
        AVAudioUnit.instantiate(with: desc, options: [], completionHandler: completion)
    }
    public static func prepareChamber(_ reverb: AVAudioUnitReverb) {
        reverb.loadFactoryPreset(.mediumChamber)
    }
}
