import AppKit
import SwiftUI

extension Notification.Name {
    static let glyphoneSendToXOR = Notification.Name("Glyphone.sendToXOR")
}

@MainActor public final class GlyphoneHost {
    private let player = PlaybackEngine()
    public var onSendToXOR: ((Data, String, Bool) -> Void)?
    public lazy var view: NSView = makeView()
    public init() {}
    private func makeView() -> NSView {
        let frame = NSRect(x: 0, y: 0, width: 1120, height: 780)
        let container = NSView(frame: frame)
        let hosting = NSHostingView(rootView: ContentView(player: player, onSendToXOR: { [weak self] data, title, intoA in
            self?.onSendToXOR?(data, title, intoA)
        }))
        // Keep SwiftUI fitting-size constraints out of the native window layout.
        hosting.sizingOptions = []
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        let catcher = FileDropCatcherView(frame: container.bounds)
        catcher.onURLs = { [weak self] urls in self?.open(urls) }
        container.addSubview(catcher)
        container.registerForDraggedTypes(DropSupport.pasteboardTypes)
        return container
    }
    public func open(_ urls: [URL]) {
        for url in urls { OpenFileBridge.enqueueWithoutFlush(url) }
        OpenFileBridge.requestFlush()
    }
    public func stop() { player.stop(); player.previewPitch = nil }
    public enum Command: Equatable { case open, export, play, stop, new, encode, saveDecoded, salvage, probe, sendA, sendB }
    public func perform(_ command: Command) {
        let name: Notification.Name
        switch command {
        case .open: name = .glyphoneOpenPanel
        case .export: name = .glyphoneSavePanel
        case .play: name = .glyphoneTogglePlay
        case .stop: name = .glyphoneStop
        case .new: name = .glyphoneNew
        case .encode: name = .glyphoneEncodeFile
        case .saveDecoded: name = .glyphoneSaveDecoded
        case .salvage: name = .glyphoneSalvage
        case .probe: name = .glyphoneProbe
        case .sendA, .sendB:
            NotificationCenter.default.post(name: .glyphoneSendToXOR, object: command == .sendA)
            return
        }
        NotificationCenter.default.post(name: name, object: nil)
    }
}
