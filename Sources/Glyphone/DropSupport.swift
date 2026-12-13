import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension Notification.Name {
    static let glyphoneFileDragTargeted = Notification.Name("Glyphone.fileDragTargeted")
    static let glyphoneOpenPanel = Notification.Name("Glyphone.openPanel")
    static let glyphoneSavePanel = Notification.Name("Glyphone.savePanel")
    static let glyphoneTogglePlay = Notification.Name("Glyphone.togglePlay")
    static let glyphoneStop = Notification.Name("Glyphone.stop")
    static let glyphoneNew = Notification.Name("Glyphone.new")
    static let glyphoneEncodeFile = Notification.Name("Glyphone.encodeFile")
    static let glyphoneSaveDecoded = Notification.Name("Glyphone.saveDecoded")
    static let glyphoneSalvage = Notification.Name("Glyphone.salvage")
    static let glyphoneProbe = Notification.Name("Glyphone.probe")
}

enum DropSupport {
    static let pasteboardTypes: [NSPasteboard.PasteboardType] = [
        .fileURL,
        NSPasteboard.PasteboardType("public.file-url"),
        NSPasteboard.PasteboardType(rawValue: "NSFilenamesPboardType"),
        .URL,
    ]

    private static let sessionLock = NSLock()
    private static var _fileDragLikelyActive = false
    private static var monitorsInstalled = false
    private static var localMonitor: Any?
    private static var globalMonitor: Any?

    static func installDragSessionMonitorsIfNeeded() {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        guard !monitorsInstalled else { return }
        monitorsInstalled = true
        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDragged, .leftMouseDown, .leftMouseUp, .flagsChanged]
        ) { event in
            updateFileDragState(from: event)
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDragged, .leftMouseUp]
        ) { event in
            updateFileDragState(from: event)
        }
    }

    private static func updateFileDragState(from event: NSEvent) {
        switch event.type {
        case .leftMouseUp:
            setFileDragLikelyActive(false)
        case .leftMouseDragged:
            if dragPasteboardHasFiles { setFileDragLikelyActive(true) }
        case .leftMouseDown:
            if !dragPasteboardHasFiles { setFileDragLikelyActive(false) }
        default:
            break
        }
    }

    private static func setFileDragLikelyActive(_ active: Bool) {
        sessionLock.lock()
        let changed = _fileDragLikelyActive != active
        _fileDragLikelyActive = active
        sessionLock.unlock()
        if changed, !active {
            NotificationCenter.default.post(
                name: .glyphoneFileDragTargeted,
                object: nil,
                userInfo: ["targeted": false]
            )
        }
    }

    static var fileDragLikelyActive: Bool {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        return _fileDragLikelyActive
    }

    static func noteDraggingSessionEntered() { setFileDragLikelyActive(true) }
    static func noteDraggingSessionEnded() { setFileDragLikelyActive(false) }

    static var dragPasteboardHasFiles: Bool {
        let pb = NSPasteboard(name: .drag)
        return pb.availableType(from: pasteboardTypes) != nil
    }

    static var isActiveDragMotion: Bool {
        if let event = NSApp.currentEvent {
            switch event.type {
            case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
                return true
            default: break
            }
        }
        return fileDragLikelyActive
    }

    static var shouldClaimHitTestForFileDrop: Bool {
        guard dragPasteboardHasFiles else { return false }
        if fileDragLikelyActive { return true }
        if isActiveDragMotion { return true }
        if NSEvent.pressedMouseButtons != 0 {
            if let event = NSApp.currentEvent {
                switch event.type {
                case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp:
                    return false
                default:
                    return true
                }
            }
            return true
        }
        return false
    }

    static func urls(fromDraggingInfo sender: NSDraggingInfo) -> [URL] {
        urls(from: sender.draggingPasteboard)
    }

    static func urls(from pb: NSPasteboard) -> [URL] {
        var urls: [URL] = []
        if let objects = pb.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true,
        ]) as? [URL] {
            urls.append(contentsOf: objects.filter(\.isFileURL))
        }
        if urls.isEmpty,
           let paths = pb.propertyList(
            forType: NSPasteboard.PasteboardType(rawValue: "NSFilenamesPboardType")
           ) as? [String] {
            urls.append(contentsOf: paths.map { URL(fileURLWithPath: $0) })
        }
        if urls.isEmpty,
           let data = pb.data(forType: .fileURL),
           let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !str.isEmpty {
            if str.hasPrefix("file:"), let u = URL(string: str), u.isFileURL {
                urls.append(u)
            } else if str.hasPrefix("/") {
                urls.append(URL(fileURLWithPath: str))
            }
        }
        var seen = Set<String>()
        return urls.filter { url in
            let key = url.standardizedFileURL.path
            if seen.contains(key) { return false }
            seen.insert(key)
            return true
        }
    }

    static let utTypes: [UTType] = [.fileURL, .data, .item, .content, .folder, .directory]

    static func loadFileURL(from provider: NSItemProvider, completion: @escaping (URL?) -> Void) {
        if provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url {
                    DispatchQueue.main.async { completion(url) }
                    return
                }
                loadFileURLViaTypeIdentifier(from: provider, completion: completion)
            }
            return
        }
        loadFileURLViaTypeIdentifier(from: provider, completion: completion)
    }

    private static func loadFileURLViaTypeIdentifier(
        from provider: NSItemProvider,
        completion: @escaping (URL?) -> Void
    ) {
        let typeID = UTType.fileURL.identifier
        provider.loadItem(forTypeIdentifier: typeID, options: nil) { item, _ in
            let url = fileURL(fromDropItem: item)
            DispatchQueue.main.async { completion(url) }
        }
    }

    static func fileURL(fromDropItem item: NSSecureCoding?) -> URL? {
        if let url = item as? URL { return url }
        if let nsurl = item as? NSURL { return nsurl as URL }
        if let data = item as? Data {
            if let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL {
                return url
            }
            if let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !str.isEmpty {
                if str.hasPrefix("file:"), let url = URL(string: str) { return url }
                return URL(fileURLWithPath: str)
            }
        }
        if let str = item as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("file:"), let url = URL(string: trimmed) { return url }
            return URL(fileURLWithPath: trimmed)
        }
        return nil
    }

    @discardableResult
    static func handleProviders(
        _ providers: [NSItemProvider],
        completion: @escaping (URL?) -> Void
    ) -> Bool {
        guard let provider = providers.first else {
            completion(nil)
            return false
        }
        loadFileURL(from: provider, completion: completion)
        return true
    }
}

final class FileDropCatcherView: NSView {
    var onURLs: (([URL]) -> Void)?
    private var dragDepth = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = false
        autoresizingMask = [.width, .height]
        registerForDraggedTypes(DropSupport.pasteboardTypes)
        DropSupport.installDragSessionMonitorsIfNeeded()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        if dragDepth > 0 { return self }
        guard DropSupport.shouldClaimHitTestForFileDrop else { return nil }
        return self
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        DropSupport.noteDraggingSessionEntered()
        dragDepth += 1
        if dragDepth == 1 { postTargeted(true) }
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dragDepth = max(0, dragDepth - 1)
        if dragDepth == 0 { endDragSession() }
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        var urls = DropSupport.urls(fromDraggingInfo: sender)
        if urls.isEmpty { urls = DropSupport.urls(from: sender.draggingPasteboard) }
        endDragSession()
        guard !urls.isEmpty else { return false }
        deliver(urls)
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) { endDragSession() }

    override func mouseDown(with event: NSEvent) {
        if let superview {
            let point = superview.convert(event.locationInWindow, from: nil)
            for sibling in superview.subviews.reversed() where sibling !== self {
                let local = sibling.convert(point, from: superview)
                if let hit = sibling.hitTest(local) {
                    hit.mouseDown(with: event)
                    return
                }
            }
        }
        super.mouseDown(with: event)
    }

    private func deliver(_ urls: [URL]) {
        if Thread.isMainThread {
            onURLs?(urls)
        } else {
            DispatchQueue.main.async { [weak self] in self?.onURLs?(urls) }
        }
    }

    private func endDragSession() {
        dragDepth = 0
        DropSupport.noteDraggingSessionEnded()
        postTargeted(false)
    }

    private func postTargeted(_ targeted: Bool) {
        NotificationCenter.default.post(
            name: .glyphoneFileDragTargeted,
            object: nil,
            userInfo: ["targeted": targeted]
        )
    }
}

private struct FileDropModifier: ViewModifier {
    @Binding var isTargeted: Bool
    var onURL: (URL) -> Void

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onDrop(of: DropSupport.utTypes, isTargeted: $isTargeted) { providers in
                DropSupport.handleProviders(providers) { url in
                    guard let url else { return }
                    onURL(url)
                }
            }
    }
}

extension View {
    func onFileDrop(isTargeted: Binding<Bool>, perform: @escaping (URL) -> Void) -> some View {
        modifier(FileDropModifier(isTargeted: isTargeted, onURL: perform))
    }
}
