import AppKit
import SwiftUI
import Combine

@MainActor public final class MelographHost {
    private let controller = MelographController()
    private var subscription: AnyCancellable?
    public var onModeChanged: ((Bool) -> Void)?
    public lazy var view: NSView = {
        let hosting = NSHostingView(rootView: ContentView(
            controller: controller, player: controller.midiPlayer,
            engine: controller.engine, recorder: controller.recorder))
        // The native workspace pane owns sizing, not SwiftUI's fitting size.
        hosting.sizingOptions = []
        return hosting
    }()
    public init() {
        subscription = controller.$workspace.dropFirst().sink { [weak self] mode in
            // @Published emits before storage is updated.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.controller.workspace == mode else { return }
                self.onModeChanged?(mode == .xor)
            }
        }
    }
    public var isRecording: Bool { controller.recorder.isRecording || controller.startingRecording }
    public var isBusy: Bool { controller.isBusy }
    public var isXOR: Bool { controller.workspace == .xor }
    public func select(xor: Bool) { controller.setWorkspace(xor ? .xor : .transcribe) }
    public func stop() { controller.stopAll() }
    public func open(_ urls: [URL]) { controller.openFiles(urls) }
    public func openPanel() { controller.openPanel() }
    public func export() { controller.saveMIDI() }
    public func play() { controller.toggleMIDI() }
    public func record() { controller.toggleRecord() }
    public func importMIDI(_ data: Data, title: String, intoA: Bool) throws {
        try controller.importFoundryMIDI(data, title: title, intoA: intoA)
    }
    public func transcriptionMIDI() -> (Data, String)? { controller.foundryTranscriptionMIDI() }
}
