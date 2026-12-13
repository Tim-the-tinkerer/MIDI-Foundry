import AppKit
import SwiftUI

public enum MelographCLI {
    @MainActor public static func runIfRequested() -> Bool {
        if CommandLine.arguments.contains("--xor-self-test") {
            let xor = XORSelfTest.run()
            let scale = ScaleSelfTest.run()
            exit(xor != 0 ? xor : scale)
        }
        if CommandLine.arguments.contains("--transcribe-self-test") {
            TranscriptionSelfTest.run()
            return true
        }
        return false
    }
}
