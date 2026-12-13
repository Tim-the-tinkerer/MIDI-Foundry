#if canImport(SwiftUI)
import SwiftUI
import MusicCore

public struct InstrumentPicker: View {
    @Binding private var selection: UInt8
    private let additionalProgram: UInt8?
    private let additionalName: String

    public init(selection: Binding<UInt8>, additionalProgram: UInt8? = nil, additionalName: String = "") {
        _selection = selection; self.additionalProgram = additionalProgram; self.additionalName = additionalName
    }

    public var body: some View {
        Picker("Instrument", selection: $selection) {
            Section("Favorites") {
                ForEach(GMInstrumentCatalog.favorites, id: \.self) { program in
                    Text(GMInstrumentCatalog.shortName(GMInstrumentCatalog.name(for: program))).tag(program)
                }
            }
            ForEach(GMInstrumentCatalog.families) { family in
                Section(family.name) {
                    ForEach(family.menuPrograms, id: \.self) { program in
                        Text(GMInstrumentCatalog.name(for: program)).tag(program)
                    }
                }
            }
            if let additionalProgram {
                Section("Additional") { Text(additionalName).tag(additionalProgram) }
            }
        }
        .pickerStyle(.menu)
    }
}

public struct LabeledControl<Content: View>: View {
    private let title: String
    private let content: Content
    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title; self.content = content()
    }
    public var body: some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(.secondary).fixedSize()
            content.labelsHidden()
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

public struct MusicPlayButton: View {
    private let playing: Bool
    private let midiLabel: Bool
    private let action: () -> Void
    private let shortcut: KeyEquivalent
    private let modifiers: EventModifiers
    public init(playing: Bool, midiLabel: Bool = false, shortcut: KeyEquivalent,
                modifiers: EventModifiers, action: @escaping () -> Void) {
        self.playing = playing; self.midiLabel = midiLabel; self.action = action
        self.shortcut = shortcut; self.modifiers = modifiers
    }
    public var body: some View {
        Button(action: action) {
            Label((playing ? "Pause" : "Play") + (midiLabel ? " MIDI" : ""),
                  systemImage: playing ? "pause.fill" : "play.fill")
        }
        .fixedSize()
        .keyboardShortcut(shortcut, modifiers: modifiers)
    }
}

public struct MusicStopButton: View {
    private let iconOnly: Bool
    private let action: () -> Void
    public init(iconOnly: Bool = false, action: @escaping () -> Void) {
        self.iconOnly = iconOnly; self.action = action
    }
    public var body: some View {
        Button(action: action) { Label("Stop", systemImage: "stop.fill") }
            .labelStyle(MusicStopLabelStyle(iconOnly: iconOnly))
            .fixedSize()
            .help("Stop playback")
    }
}

private struct MusicStopLabelStyle: LabelStyle {
    let iconOnly: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            if !iconOnly { configuration.title }
        }
    }
}

public struct MusicLoopToggle: View {
    @Binding private var looping: Bool
    public init(looping: Binding<Bool>) { _looping = looping }
    public var body: some View {
        Toggle("Loop", isOn: $looping).toggleStyle(.checkbox).fixedSize()
    }
}

public struct MusicVolumeSlider: View {
    @Binding private var volume: Double
    private let compact: Bool
    public init(volume: Binding<Double>, compact: Bool = false) {
        _volume = volume; self.compact = compact
    }
    public var body: some View {
        HStack(spacing: 6) {
            if compact { Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary) }
            else { Text("Volume").foregroundStyle(.secondary).fixedSize() }
            Slider(value: $volume, in: 0...1)
                .accessibilityLabel(Text("Volume"))
                .frame(minWidth: compact ? 80 : nil, maxWidth: compact ? 80 : nil)
        }
        .help("Volume")
    }
}
#endif
