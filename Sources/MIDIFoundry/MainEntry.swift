import AppCore
import AppKit
import Melograph
import Glyphone
import UniformTypeIdentifiers

@main
struct MainEntry {
    @MainActor static func main() {
        if MelographCLI.runIfRequested() || GlyphoneCLI.runIfRequested() { return }
        let app = NSApplication.shared
        let delegate = FoundryDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor
final class FoundryDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private enum Workspace: Int, CaseIterable {
        case melograph, glyphone, xor
        var title: String {
            switch self { case .melograph: return "Melograph"; case .glyphone: return "Glyphone"; case .xor: return "MIDI XOR" }
        }
        var symbol: String {
            switch self { case .melograph: return "waveform"; case .glyphone: return "music.note.list"; case .xor: return "arrow.triangle.merge" }
        }
        var detail: String {
            switch self { case .melograph: return "Audio to MIDI"; case .glyphone: return "Data in music"; case .xor: return "MIDI interference" }
        }
    }
    private let melograph = MelographHost()
    private lazy var glyphone: GlyphoneHost = {
        let host = GlyphoneHost()
        host.onSendToXOR = { [weak self] data, title, intoA in
            self?.receiveMIDI(data, title: title, intoA: intoA)
        }
        return host
    }()
    private var active: Workspace = .melograph
    private var window: NSWindow?
    private var content: NSView?
    private var currentView: NSView?
    private var buttons: [Workspace: NSButton] = [:]
    private var pending: [URL] = []

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { false }
    func applicationShouldRestoreApplicationState(_ app: NSApplication) -> Bool { false }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
        melograph.onModeChanged = { [weak self] xor in
            guard let self, self.active != .glyphone else { return }
            self.show(xor ? .xor : .melograph)
        }
        makeWindow()
        if !pending.isEmpty {
            let urls = pending; pending.removeAll()
            DispatchQueue.main.async { [weak self] in self?.route(urls) }
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window?.makeKeyAndOrderFront(nil); return true
    }
    func application(_ application: NSApplication, open urls: [URL]) { accept(urls) }
    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        accept([URL(fileURLWithPath: filename)]); return true
    }
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        accept(filenames.map { URL(fileURLWithPath: $0) }); sender.reply(toOpenOrPrint: .success)
    }
    private func accept(_ urls: [URL]) {
        guard window != nil else { pending += urls; return }
        route(urls)
    }
    private func route(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        let midi = urls.allSatisfy { FileSupport.isMIDI($0, includeKaraoke: true) }
        let audio = urls.contains { url in
            let type = UTType(filenameExtension: url.pathExtension)
            return type?.conforms(to: .audio) == true || type?.conforms(to: .movie) == true
        }
        if active == .glyphone || (midi && urls.allSatisfy(isGlyphoneMIDI)) || (!midi && !audio) {
            guard show(.glyphone) else { return }
            // The native hosting view consumes queued opens on appearance too.
            glyphone.open(urls)
        } else {
            guard show(midi ? .xor : .melograph) else { return }
            melograph.open(urls)
        }
    }

    private func isGlyphoneMIDI(_ url: URL) -> Bool {
        // Glyphone puts its format marker in the conductor track. Limit the sniff to
        // the first 64 KiB; other files can still be opened in Glyphone explicitly.
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let bytes = try? handle.read(upToCount: 65_536) else { return false }
        return bytes.range(of: Data("GLYPHONE/1".utf8)) != nil
    }

    private func makeWindow() {
        let defaultSize = NSSize(width: 1300, height: 800)
        let minSize = NSSize(width: 1140, height: 680)
        let frame = NSRect(origin: .zero, size: defaultSize)
        let root = NSView(frame: frame)
        root.autoresizesSubviews = true
        root.autoresizingMask = [.width, .height]
        let sidebarWidth: CGFloat = 174
        let dividerWidth: CGFloat = 1
        let sidebar = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: sidebarWidth, height: frame.height))
        sidebar.material = .sidebar
        sidebar.blendingMode = .withinWindow
        sidebar.state = .active
        sidebar.autoresizingMask = [.height, .maxXMargin]
        // A plain vertical divider has no intrinsic height; NSBox.separator
        // can introduce horizontal-separator sizing constraints.
        let line = NSView(frame: NSRect(x: sidebarWidth, y: 0, width: dividerWidth, height: frame.height))
        line.wantsLayer = true
        line.layer?.backgroundColor = NSColor.separatorColor.cgColor
        line.autoresizingMask = [.height, .maxXMargin]
        let paneX = sidebarWidth + dividerWidth
        let pane = NSView(frame: NSRect(x: paneX, y: 0, width: frame.width - paneX, height: frame.height))
        pane.autoresizesSubviews = true
        pane.autoresizingMask = [.width, .height]
        for view in [sidebar, line, pane] { root.addSubview(view) }
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false; sidebar.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -12), stack.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 18)])
        let title = NSTextField(labelWithString: "MIDI Foundry")
        title.font = .systemFont(ofSize: 17, weight: .semibold); stack.addArrangedSubview(title)
        let label = NSTextField(labelWithString: "WORKSPACES")
        label.font = .systemFont(ofSize: 10, weight: .semibold); label.textColor = .secondaryLabelColor
        stack.setCustomSpacing(22, after: title); stack.addArrangedSubview(label)
        for workspace in Workspace.allCases {
            let button = NSButton(title: workspace.title, target: self, action: #selector(switchWorkspace(_:)))
            button.tag = workspace.rawValue; button.bezelStyle = .recessed
            button.setButtonType(.pushOnPushOff); button.alignment = .left
            button.image = NSImage(systemSymbolName: workspace.symbol, accessibilityDescription: workspace.title)
            button.imagePosition = .imageLeft; button.toolTip = workspace.detail
            stack.addArrangedSubview(button); button.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            let sub = NSTextField(labelWithString: workspace.detail)
            sub.textColor = .secondaryLabelColor; sub.font = .systemFont(ofSize: 10)
            stack.addArrangedSubview(sub); stack.setCustomSpacing(16, after: sub)
            buttons[workspace] = button
        }
        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "MIDI Foundry"
        window.contentView = root
        window.contentMinSize = minSize
        window.setContentSize(defaultSize)
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        // Retire the v1.0.0 saved frame, which may contain a collapsed height.
        let frameName = "MIDIFoundryMainV2"
        window.center()
        window.setFrameAutosaveName(frameName)
        _ = window.setFrameUsingName(frameName)
        func repairWindowSizeIfNeeded() {
            let size = window.contentRect(forFrameRect: window.frame).size
            if size.width < minSize.width || size.height < minSize.height {
                window.setContentSize(defaultSize)
                window.center()
            }
        }
        repairWindowSizeIfNeeded()
        self.window = window; self.content = pane
        root.layoutSubtreeIfNeeded()
        show(.melograph)
        root.layoutSubtreeIfNeeded()
        repairWindowSizeIfNeeded()
        window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func switchWorkspace(_ sender: NSButton) {
        if let workspace = Workspace(rawValue: sender.tag) { show(workspace) }
    }
    @discardableResult private func show(_ workspace: Workspace) -> Bool {
        guard let content else { return false }
        if active != workspace && active != .glyphone && melograph.isRecording {
            alert("Stop recording first", "Finish or stop the microphone recording before switching workspaces.")
            updateButtons(); return false
        }
        if active != workspace {
            window?.makeFirstResponder(nil)
            if active == .glyphone { glyphone.stop() } else { melograph.stop() }
        }
        active = workspace
        let next: NSView
        if workspace == .glyphone { next = glyphone.view }
        else { melograph.select(xor: workspace == .xor); next = melograph.view }
        // Keep both hosting views attached, preserving SwiftUI state and WebKit workers.
        if next.superview == nil {
            next.autoresizingMask = [.width, .height]
            content.addSubview(next)
            next.frame = content.bounds
        }
        if currentView !== next { currentView?.isHidden = true; next.isHidden = false; currentView = next }
        updateButtons(); buildMenu(); return true
    }
    private func updateButtons() { for (workspace, button) in buttons { button.state = workspace == active ? .on : .off } }
    private func alert(_ title: String, _ detail: String) {
        let alert = NSAlert(); alert.messageText = title; alert.informativeText = detail; alert.runModal()
    }
    private func receiveMIDI(_ data: Data, title: String, intoA: Bool) {
        guard !melograph.isRecording else { alert("Stop recording first", "Finish the microphone recording before sending MIDI to XOR."); return }
        do {
            try melograph.importMIDI(data, title: title, intoA: intoA)
            show(.xor)
        } catch { alert("Could not import MIDI", error.localizedDescription) }
    }
    @objc private func sendA(_ sender: Any?) { send(intoA: true) }
    @objc private func sendB(_ sender: Any?) { send(intoA: false) }
    private func send(intoA: Bool) {
        if active == .glyphone { glyphone.perform(intoA ? .sendA : .sendB); return }
        guard active == .melograph, let (data, title) = melograph.transcriptionMIDI() else {
            alert("No transcription available", "Finish a transcription before sending it to MIDI XOR."); return
        }
        receiveMIDI(data, title: title, intoA: intoA)
    }
    @objc private func openFile(_ sender: Any?) { if active == .glyphone { glyphone.perform(.open) } else { melograph.openPanel() } }
    @objc private func exportFile(_ sender: Any?) { if active == .glyphone { glyphone.perform(.export) } else { melograph.export() } }
    @objc private func play(_ sender: Any?) { if active == .glyphone { glyphone.perform(.play) } else { melograph.play() } }
    @objc private func stop(_ sender: Any?) { if active == .glyphone { glyphone.stop() } else { melograph.stop() } }
    @objc private func record(_ sender: Any?) { if active == .melograph { melograph.record() } }
    @objc private func newDocument(_ sender: Any?) { if active == .glyphone { glyphone.perform(.new) } }
    @objc private func encode(_ sender: Any?) { if active == .glyphone { glyphone.perform(.encode) } }
    @objc private func salvage(_ sender: Any?) { if active == .glyphone { glyphone.perform(.salvage) } }
    @objc private func saveDecoded(_ sender: Any?) { if active == .glyphone { glyphone.perform(.saveDecoded) } }
    @objc private func probe(_ sender: Any?) { if active == .glyphone { glyphone.perform(.probe) } }
    @objc private func openXOR(_ sender: Any?) { if show(.xor) { melograph.openPanel() } }
    @objc private func menuWorkspace(_ sender: NSMenuItem) { if let value = Workspace(rawValue: sender.tag) { show(value) } }
    @objc private func about(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [.applicationName: "MIDI Foundry", .credits: NSAttributedString(string: "Melograph · Audio transcription (Spotify Basic Pitch)\nGlyphone · Lossless data encoding and recovery\nMIDI XOR · Musical interference\nmacOS General MIDI DLS synthesis")])
    }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(sendA(_:)) || menuItem.action == #selector(sendB(_:)) { return active == .glyphone || (active == .melograph && !melograph.isBusy && !melograph.isRecording) }
        return true
    }
    private func buildMenu() {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = NSMenuItem(); bar.addItem(item); let menu = NSMenu(title: title); item.submenu = menu; return menu
        }
        @discardableResult func command(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key); item.target = self; item.keyEquivalentModifierMask = modifiers; return item
        }
        let app = menu("MIDI Foundry")
        command(app, "About MIDI Foundry", #selector(about(_:)))
        app.addItem(.separator()); app.addItem(withTitle: "Hide MIDI Foundry", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hide = app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h"); hide.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator()); app.addItem(withTitle: "Quit MIDI Foundry", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = menu("File")
        if active == .glyphone { command(file, "New", #selector(newDocument(_:)), "n") }
        command(file, active == .glyphone ? "Decode MIDI…" : "Open…", #selector(openFile(_:)), "o")
        command(file, "XOR Two MIDI Files…", #selector(openXOR(_:)), "o", [.command, .shift])
        if active == .glyphone {
            command(file, "Encode File or Folder…", #selector(encode(_:)), "e")
            command(file, "Salvage MIDI…", #selector(salvage(_:)), "l")
        }
        file.addItem(.separator()); command(file, "Export MIDI…", #selector(exportFile(_:)), "s")
        if active == .glyphone { command(file, "Save Decoded Text…", #selector(saveDecoded(_:)), "s", [.command, .shift]) }
        if active != .xor {
            file.addItem(.separator()); command(file, "Send \(active == .glyphone ? "Preview" : "Transcription") to XOR Voice A", #selector(sendA(_:)))
            command(file, "Send \(active == .glyphone ? "Preview" : "Transcription") to XOR Voice B", #selector(sendB(_:)))
        }
        file.addItem(.separator()); file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = menu("Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let work = menu("Workspace")
        for ws in Workspace.allCases {
            let item = command(work, ws.title, #selector(menuWorkspace(_:)), String(ws.rawValue + 1)); item.tag = ws.rawValue; item.state = ws == active ? .on : .off
        }
        let controls = menu("Controls")
        // Command+Space is reserved by macOS; unmodified space is retained for Melograph/XOR.
        command(controls, "Play/Pause", #selector(play(_:)), active == .glyphone ? "p" : " ", active == .glyphone ? [.command, .shift] : [])
        command(controls, "Stop", #selector(stop(_:)), ".")
        if active == .melograph { command(controls, "Record", #selector(record(_:)), "r") }
        if active == .glyphone { command(controls, "Probe Reliability", #selector(probe(_:)), "r", [.command, .shift]) }
        let windows = menu("Window")
        windows.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windows.addItem(.separator()); windows.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windows; NSApp.mainMenu = bar
    }
}
