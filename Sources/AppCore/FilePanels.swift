#if os(macOS)
import AppKit
import UniformTypeIdentifiers

/// Configure panels consistently without choosing a presentation policy.
/// Callers retain their existing modal/sheet lifecycle and export callbacks.
@MainActor
public enum FilePanels {
    public static func open(title: String, multiple: Bool = false,
                            directories: Bool = false, files: Bool = true,
                            types: [UTType]? = nil) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowsMultipleSelection = multiple
        panel.canChooseDirectories = directories
        panel.canChooseFiles = files
        if let types { panel.allowedContentTypes = types }
        return panel
    }

    public static func save(title: String, types: [UTType]? = nil) -> NSSavePanel {
        let panel = NSSavePanel()
        panel.title = title
        panel.canCreateDirectories = true
        if let types { panel.allowedContentTypes = types }
        return panel
    }

    // Preserve the original Melograph fallback for unregistered MIDI UTIs.
    public static var musicalMIDIImportTypes: [UTType] {
        [UTType("public.midi-audio") ?? .data]
    }

    public static var musicalMIDIExportTypes: [UTType] {
        [UTType("public.midi-audio") ?? UTType(filenameExtension: "mid") ?? .data]
    }
}
#endif
