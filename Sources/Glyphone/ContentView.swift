import AppCore
import MusicCore
import MusicUI
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var player: PlaybackEngine
    var onSendToXOR: ((Data, String, Bool) -> Void)?

    init(player: PlaybackEngine, onSendToXOR: ((Data, String, Bool) -> Void)? = nil) {
        _player = StateObject(wrappedValue: player)
        self.onSendToXOR = onSendToXOR
    }
    @State private var mode: WorkMode = .encode
    @State private var plainText = "Hello, MIDI."
    @State private var spec = EncodeSpec()
    @State private var song: EncodedSong = EncodeEngine.encode(text: "Hello, MIDI.", spec: EncodeSpec())
    @State private var statusMessage: String?
    @State private var windowDropHighlight = false
    @State private var suppressLive = false
    @State private var binaryName: String?
    @State private var decodeWarning: String?
    @State private var crcOK = true
    @State private var decodeSession: DecodeSession?
    @State private var decodeText = ""
    @State private var decodeCopied = false
    @FocusState private var textFocused: Bool
    @State private var recomputeWorkItem: DispatchWorkItem?
    @State private var encodeGeneration = 0
    @State private var encodedCompressionPreference: CompressionKind = .auto
    @State private var fullCompressWorkItem: DispatchWorkItem?
    @State private var fullSource: Data?
    @State private var volumeInbox: [DecodeResult] = []

    private struct DecodeSession {
        var fileName: String
        var result: DecodeResult
        var song: EncodedSong
        var isBinary: Bool
        var salvaged: Bool = false
        var salvageDetail: String? = nil
        var volumeNote: String? = nil
    }

    private enum WorkMode: String, CaseIterable, Identifiable {
        case encode = "Encode"
        case decode = "Decode"
        case salvage = "Salvage"
        case roll = "Roll"
        case about = "About"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if showsVolumeBanner {
                volumeBanner
            } else if activeSong.isTruncated {
                truncationBanner
            }
            Divider()
            mainPane
            Divider()
            transport
        }
        .frame(minWidth: 960, minHeight: 640)
        .background(Theme.marble)
        .onAppear {
            DropSupport.installDragSessionMonitorsIfNeeded()
            player.load(song)
            textFocused = true
            consumePendingOpens()
        }
        .onReceive(NotificationCenter.default.publisher(for: OpenFileBridge.flushNotification)) { _ in
            consumePendingOpens()
        }
        .onReceive(NotificationCenter.default.publisher(for: .glyphoneFileDragTargeted)) { note in
            windowDropHighlight = (note.userInfo?["targeted"] as? Bool) ?? false
        }
        .onReceive(NotificationCenter.default.publisher(for: .glyphoneOpenPanel)) { _ in openMIDI() }
        .onReceive(NotificationCenter.default.publisher(for: .glyphoneSavePanel)) { _ in exportMIDI() }
        .onReceive(NotificationCenter.default.publisher(for: .glyphoneTogglePlay)) { _ in player.togglePlay() }
        .onReceive(NotificationCenter.default.publisher(for: .glyphoneStop)) { _ in player.stop() }
        .onReceive(NotificationCenter.default.publisher(for: .glyphoneNew)) { _ in newDocument() }
        .onReceive(NotificationCenter.default.publisher(for: .glyphoneEncodeFile)) { _ in encodeAnyFile() }
        .onReceive(NotificationCenter.default.publisher(for: .glyphoneSaveDecoded)) { _ in saveDecodedText() }
        .onReceive(NotificationCenter.default.publisher(for: .glyphoneSalvage)) { _ in salvageMIDI() }
        .onReceive(NotificationCenter.default.publisher(for: .glyphoneProbe)) { _ in probeReliability() }
        .onReceive(NotificationCenter.default.publisher(for: .glyphoneSendToXOR)) { note in
            sendToXOR(intoA: note.object as? Bool ?? true)
        }
        .onChange(of: mode) { newMode in
            if newMode == .decode || newMode == .salvage, let decoded = decodeSession?.song {
                player.load(decoded)
            } else if newMode == .encode || newMode == .roll {
                player.load(song)
            }
        }
        .onChange(of: plainText) { _ in
            guard !suppressLive else { return }
            scheduleRecompute()
        }
        .onChange(of: spec) { newSpec in
            guard !suppressLive else { return }
            if EncodeEngine.canReuseWire(
                of: song,
                pickerCompression: encodedCompressionPreference,
                spec: newSpec
            ) {
                let encoded = song.rebaked(spec: newSpec)
                let restart = EncodeEngine.needsVoiceReset(from: song.spec, to: newSpec)
                    || encoded.spec.scheme != song.spec.scheme
                song = encoded
                player.replace(encoded, restartVoices: restart)
                return
            }
            scheduleRecompute()
        }
        .overlay {
            if windowDropHighlight {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.gold.opacity(0.10))
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.gold, style: StrokeStyle(lineWidth: 2, dash: [8, 4]))
                    Text("Drop .mid to decode · drop .glyph-NNN.mid volumes to reassemble · drop files or a folder to encode")
                        .font(.headline)
                        .foregroundStyle(Theme.gold)
                        .padding(12)
                        .background(Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(0.92)))
                }
                .padding(12)
                .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text("♪")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Theme.gold)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text("Glyphone")
                        .font(.headline)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .layoutPriority(1)
                Spacer(minLength: 12)
                Picker("Mode", selection: $mode) {
                    ForEach(WorkMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 320, idealWidth: 380, maxWidth: 420)
                .layoutPriority(1)
                .labelsHidden()
            }

            if mode == .encode || mode == .roll {
                optionsBar
            } else if mode == .decode || mode == .salvage {
                decodeInfoBar
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var activeSong: EncodedSong {
        if mode == .decode || mode == .salvage, let decoded = decodeSession?.song {
            return decoded
        }
        return song
    }

    /// Offset into the *displayed* string (UTF-8) for playhead highlight and follow-scroll.
    private var playheadByte: Int? {
        guard player.isPlaying || player.currentTime > 0.02 else { return nil }
        if mode == .decode || mode == .salvage {
            guard decodeSession != nil else { return nil }
            return PlayheadMap.offset(
                displayed: decodeText,
                original: decodeSession?.result.payload ?? Data(),
                compressed: decodeSession?.song.isCompressed ?? false,
                column: decodeSession?.song.playheadColumn(at: player.currentTime),
                time: player.currentTime,
                duration: max(player.duration, activeSong.durationSeconds)
            )
        }
        return PlayheadMap.offset(
            displayed: plainText,
            original: song.originalPayload,
            compressed: song.isCompressed,
            column: song.playheadColumn(at: player.currentTime),
            time: player.currentTime,
            duration: max(player.duration, song.durationSeconds)
        )
    }

    private var showsVolumeBanner: Bool {
        if mode == .decode || mode == .salvage {
            return decodeSession?.result.spec.isVolumePart == true
        }
        if song.spec.isVolumePart { return true }
        if song.isTruncated && (fullSource != nil || binaryName == nil) { return true }
        return false
    }

    private var truncationBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("PREFIX ONLY — not a complete recoverable copy")
                    .font(.caption.weight(.bold))
                Text(truncationDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.16))
    }

    private var volumeBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "square.stack.3d.up.fill")
                .foregroundStyle(Theme.gold)
            VStack(alignment: .leading, spacing: 2) {
                Text(volumeBannerTitle)
                    .font(.caption.weight(.bold))
                Text(volumeBannerDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Theme.gold.opacity(0.16))
    }

    private var volumeBannerTitle: String {
        let spec = (mode == .decode || mode == .salvage) ? (decodeSession?.result.spec ?? activeSong.spec) : song.spec
        if spec.isVolumePart {
            let part = spec.volumeIndex ?? 1
            let total = spec.volumeCount ?? 1
            if mode == .decode || mode == .salvage {
                return "Volume \(part) of \(total) — set incomplete"
            }
            return "Volume \(part) of \(total)"
        }
        let total = estimatedVolumeCount
        return total > 1 ? "Exports as \(total) Glyphone volumes" : "Glyphone volumes"
    }

    private var volumeBannerDetail: String {
        let spec = (mode == .decode || mode == .salvage) ? (decodeSession?.result.spec ?? activeSong.spec) : song.spec
        if mode == .decode || mode == .salvage, spec.isVolumePart {
            return decodeSession?.volumeNote
                ?? "Open the remaining .glyph-NNN.mid files in this set to reconstruct the original."
        }
        let total = spec.volumeCount ?? estimatedVolumeCount
        let stem = ExportName.stem(text: plainText, fileName: binaryName ?? spec.originalName)
        let sample = GlyphoneVolume.fileName(stem: stem, index: 1, total: max(1, total))
        return "Previewing the first volume. Export MIDI writes \(sample) … (\(max(1, total)) files). Each volume is compressed independently."
    }

    private var estimatedVolumeCount: Int {
        let originalCount = fullSource?.count
            ?? song.spec.totalSize
            ?? (binaryName == nil ? Data(plainText.utf8).count : (song.spec.sourceByteCount ?? song.originalPayload.count))
        let limit = EncodeEngine.payloadLimit(for: spec)
        guard limit > 0, originalCount > limit else { return max(1, song.spec.volumeCount ?? 1) }
        return (originalCount + limit - 1) / limit
    }

    private var truncationDetail: String {
        let got = activeSong.originalPayload.count.formatted()
        let source = (activeSong.spec.sourceByteCount ?? activeSong.originalPayload.count).formatted()
        let limit = EncodeEngine.payloadLimit(for: activeSong.spec).formatted()
        return "Encoded \(got) of \(source) bytes (limit \(limit)). Restoring this MIDI cannot recover the rest of the original file."
    }

    private var subtitle: String {
        switch mode {
        case .encode: return "Type text → Standard MIDI that round-trips losslessly"
        case .decode: return "Open a Glyphone MIDI → recover the original text or file"
        case .salvage: return "Recover data from damaged, re-exported, or headerless MIDI"
        case .roll: return "Inspect the piano roll, byte map, and decoded payload"
        case .about: return "Glyphs as tones — a musical encoding of data"
        }
    }

    private var optionsBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                LabeledControl("Scheme") {
                    Picker("", selection: $spec.scheme) {
                        ForEach(Scheme.allCases) { s in
                            Text(s.title).tag(s)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(minWidth: 88)
                }
                LabeledControl("Scale") {
                    Picker("", selection: $spec.scale) {
                        ForEach(PitchScale.allCases) { s in
                            Text(s.title).tag(s)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(minWidth: 100)
                }
                LabeledControl("Root") {
                    Picker("", selection: $spec.root) {
                        ForEach(Array(stride(from: 36, through: 72, by: 1)), id: \.self) { pitch in
                            Text(NoteName.label(pitch)).tag(pitch)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(minWidth: 64)
                }
                LabeledControl("Length") {
                    Picker("", selection: Binding(
                        get: { spec.unit },
                        set: {
                            spec.unit = $0
                            spec.rawUnitTicks = nil
                        }
                    )) {
                        ForEach(NoteUnit.allCases) { u in
                            Text(u.title).tag(u)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(minWidth: 136)
                    .help(spec.rawUnitTicks == nil
                        ? "How long each data column lasts. Probe Reliability shows how far a note can move before a byte is lost."
                        : "This file uses \(spec.lengthLabel) per column, which is not a Length menu value.")
                }
                LabeledControl("Compress") {
                    Picker("", selection: $spec.compression) {
                        ForEach(CompressionKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(minWidth: 72)
                    .help(spec.compression.help)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 14) {
                LabeledControl("Instrument") {
                    InstrumentPicker(selection: $spec.program)
                        .frame(minWidth: 160, maxWidth: 240)
                }
                LabeledControl("Tracks") {
                    Picker("", selection: $spec.trackLayout) {
                        ForEach(TrackLayout.allCases) { layout in
                            Text(layout.title).tag(layout)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(minWidth: 96)
                    .help(spec.trackLayout.help)
                }
                if spec.trackLayout == .chunks {
                    LabeledControl("Chunk") {
                        Picker("", selection: Binding(
                            get: { ChunkBytes(rawValue: spec.chunkBytes) ?? .b256 },
                            set: { spec.chunkBytes = $0.rawValue }
                        )) {
                            ForEach(ChunkBytes.allCases) { size in
                                Text(size.title).tag(size)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(minWidth: 72)
                    }
                }
                Toggle(isOn: $spec.performance) {
                    Text("Performance")
                }
                .toggleStyle(.checkbox)
                .help("Optional bass, pad, drums, pan, and phrase markers on separate channels. Channel 0 data notes are unchanged and still decode.")
                .fixedSize()
                if spec.scheme == .cluster || (spec.scheme == .auto && song.spec.scheme == .cluster) {
                    Toggle(isOn: $spec.feedAudible) {
                        Text("Feed pulse")
                    }
                    .toggleStyle(.checkbox)
                    .help("Channel-15 click on every column, including empty bytes (0x00). Off omits it from the MIDI; decode uses the header byte count.")
                    .fixedSize()
                }
                Spacer(minLength: 0)
            }
        }
        .font(.caption)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var decodeInfoBar: some View {
        HStack(spacing: 12) {
            if let session = decodeSession {
                Text(session.fileName)
                    .font(.caption.monospaced())
                    .foregroundStyle(Theme.gold)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(1)
                Text(session.song.spec.scheme.title)
                    .fixedSize()
                Text(session.song.spec.scale.title)
                    .fixedSize()
                Text(NoteName.label(session.song.spec.root))
                    .fixedSize()
                if session.salvaged {
                    Text("Salvaged")
                        .fixedSize()
                        .foregroundStyle(Theme.gold)
                } else {
                    Text(session.result.crcOK ? "CRC OK" : "CRC mismatch")
                        .fixedSize()
                        .foregroundStyle(session.result.crcOK ? Color.green.opacity(0.85) : Color.orange)
                }
                if session.song.spec.performance {
                    Text("Performance")
                        .fixedSize()
                        .foregroundStyle(.secondary)
                }
                if session.song.isCompressed {
                    Text(session.song.spec.compression.title)
                        .fixedSize()
                        .foregroundStyle(.secondary)
                }
                if session.song.spec.trackLayout == .chunks {
                    Text("\(session.song.dataPartCount) tracks")
                        .fixedSize()
                        .foregroundStyle(.secondary)
                }
                if session.result.spec.isVolumePart {
                    let part = session.result.spec.volumeIndex ?? 0
                    let total = session.result.spec.volumeCount ?? 0
                    Text("Volume \(part)/\(total)")
                        .fixedSize()
                        .foregroundStyle(Theme.gold)
                }
            } else {
                Text(
                    mode == .salvage
                        ? "Open or drop a damaged, re-exported, or headerless .mid to salvage its payload"
                        : "Open or drop a Glyphone .mid to recover its payload"
                )
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .font(.caption)
        .fixedSize(horizontal: false, vertical: true)
    }



    // MARK: - Main

    @ViewBuilder
    private var mainPane: some View {
        switch mode {
        case .encode: encodePane
        case .decode, .salvage: decodePane
        case .roll: rollPane
        case .about: aboutPane
        }
    }

    private var encodePane: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(binaryName == nil ? "Text" : "Payload")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if let binaryName {
                        Text(binaryName)
                            .font(.caption.monospaced())
                            .foregroundStyle(Theme.gold)
                    }
                    Spacer()
                    if binaryName != nil, spec.kind != .archive {
                        Button("Edit as text") {
                            let source = song.originalPayload
                            if let text = String(data: source, encoding: .utf8), !text.contains("\0") {
                                suppressLive = true
                                binaryName = nil
                                fullSource = nil
                                spec.kind = .text
                                spec.originalName = nil
                                spec.sourceByteCount = nil
                                spec.fileID = nil
                                spec.volumeIndex = nil
                                spec.volumeCount = nil
                                spec.volumeOffset = nil
                                spec.totalSize = nil
                                spec.fullCRC = nil
                                plainText = text
                                suppressLive = false
                                recomputeNow()
                            } else {
                                statusMessage = "This payload isn’t UTF-8 text."
                            }
                        }
                        .controlSize(.small)
                    }
                }
                PaperTextView(
                    text: $plainText,
                    isEditable: binaryName == nil,
                    playheadByte: playheadByte,
                    followPlayhead: player.isPlaying || player.currentTime > 0.02
                ) {
                    textFocused = true
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
                .opacity(binaryName == nil ? 1 : 0.85)
            }
            .padding(16)

            VStack(alignment: .leading, spacing: 12) {
                statsCard
                Text(spec.scheme.blurb)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                paletteStrip
                Spacer(minLength: 0)
                if let decodeWarning {
                    Text(decodeWarning)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(minWidth: 260, idealWidth: 300, maxWidth: 360)
        }
    }

    private var decodePane: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(decodeSession == nil ? "Decoded text" : (decodeSession?.isBinary == true ? "Payload" : "Decoded text"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if let session = decodeSession {
                        Text(session.fileName)
                            .font(.caption.monospaced())
                            .foregroundStyle(Theme.gold)
                            .lineLimit(1)
                    }
                    Spacer()
                    if decodeSession != nil {
                        Button(decodeCopied ? "Copied" : "Copy") {
                            copyDecodedText()
                        }
                        .controlSize(.small)
                        .disabled(decodeText.isEmpty)
                        Button("Copy to Encode") {
                            copyDecodedToEncode()
                        }
                        .controlSize(.small)
                    }
                }
                if decodeSession == nil {
                    VStack(spacing: 12) {
                        Spacer()
                        Text(mode == .salvage ? "Salvage MIDI" : "Decode MIDI")
                            .font(.title2.weight(.semibold))
                        Text(
                            mode == .salvage
                                ? "Open a MIDI file that lost its Glyphone header, was re-exported from a DAW, or is truncated. Salvage reconstructs the payload from the remaining notes."
                                : "Open a Glyphone Standard MIDI file to recover the original text or file. Select every .glyph-NNN.mid volume in a set to reconstruct the original. Channel 0 is the payload; extra performance tracks are ignored."
                        )
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 420)
                        Button(mode == .salvage ? "Salvage MIDI…" : "Decode MIDI…") {
                            if mode == .salvage { salvageMIDI() } else { openMIDI() }
                        }
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.paper.opacity(0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Theme.gold.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                    )
                } else {
                    PaperTextView(
                        text: $decodeText,
                        isEditable: false,
                        playheadByte: playheadByte,
                        followPlayhead: (player.isPlaying || player.currentTime > 0.02) && (mode == .decode || mode == .salvage)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    )
                }
            }
            .padding(16)

            VStack(alignment: .leading, spacing: 12) {
                if let session = decodeSession {
                    decodeStatsCard(session)
                    Text(session.song.spec.scheme.blurb)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    FlowPitches(pitches: session.song.spec.palette, active: player.activePitches())
                    Spacer(minLength: 0)
                    if let note = session.volumeNote, session.result.warning == nil {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(session.result.spec.isVolumePart ? Color.orange : Theme.gold)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let warning = session.result.warning {
                        Text(warning)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        Button("Save Text…") { saveDecodedText() }
                            .disabled(decodeText.isEmpty)
                        if session.result.spec.kind == .archive {
                            Button("Extract Folder…") { restoreDecodedFile() }
                        } else if session.result.spec.kind == .file || session.isBinary {
                            Button("Restore File…") { restoreDecodedFile() }
                        }
                    }
                } else {
                    Text("No MIDI loaded")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(minWidth: 260, idealWidth: 300, maxWidth: 360)
        }
    }

    private func decodeStatsCard(_ session: DecodeSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            row("Source", session.fileName)
            row("Scheme", session.song.spec.scheme.title)
            row("Length", session.song.spec.lengthLabel)
            row("Scale", "\(session.song.spec.scale.title) \(NoteName.label(session.song.spec.root))")
            if session.song.isTruncated, let source = session.song.spec.sourceByteCount {
                row("Bytes", "\(session.result.payload.count) of \(source)  PREFIX")
            } else {
                row("Bytes", "\(session.result.payload.count)")
            }
            if session.song.isCompressed {
                row("Wire", "\(session.song.payload.count) \(session.song.spec.compression.title)")
            }
            if session.song.spec.trackLayout == .chunks {
                row("Tracks", "\(session.song.dataPartCount) × \(session.song.spec.chunkBytes) B")
            }
            if session.result.spec.isVolumePart, let part = session.result.spec.volumeIndex, let total = session.result.spec.volumeCount {
                row("Volume", "\(part) of \(total)")
                if let offset = session.result.spec.volumeOffset {
                    row("Offset", "\(offset.formatted())")
                }
                if let totalSize = session.result.spec.totalSize {
                    row("Total", "\(totalSize.formatted())")
                }
                if let id = session.result.spec.fileID {
                    row("File ID", id)
                }
            } else if let note = session.volumeNote {
                row("Volumes", note)
            }
            row("CRC-32", CRC32.hex(session.result.actualCRC))
            HStack {
                Text("Integrity")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(session.result.crcOK ? "OK" : "Mismatch")
                    .foregroundStyle(session.result.crcOK ? Color.green.opacity(0.85) : Color.orange)
                    .fontWeight(.semibold)
            }
            row("Kind", session.result.spec.kind.rawValue)
            if session.salvaged {
                row("Salvage", session.salvageDetail ?? "inferred")
            }
            row("Duration", formatDuration(session.song.durationSeconds))
        }
        .font(.system(.caption, design: .monospaced))
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private var statsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if song.isTruncated, let source = song.spec.sourceByteCount {
                row("Bytes", "\(song.originalPayload.count) of \(source)  PREFIX")
            } else {
                row("Bytes", "\(song.originalPayload.count)")
            }
            if song.isCompressed {
                row("Wire", "\(song.payload.count) \(song.spec.compression.title)")
            }
            if song.spec.trackLayout == .chunks {
                row("Tracks", "\(song.dataPartCount) × \(song.spec.chunkBytes) B")
            }
            if song.spec.isVolumePart, let part = song.spec.volumeIndex, let total = song.spec.volumeCount {
                row("Volume", "\(part) of \(total)")
            }
            row("Length", song.spec.lengthLabel)
            row("Notes", "\(song.dataNoteCount)")
            row("Duration", formatDuration(song.durationSeconds))
            row("CRC-32", CRC32.hex(song.crc))
            HStack {
                Text("Integrity")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(crcOK ? "OK" : "Mismatch")
                    .foregroundStyle(crcOK ? Color.green.opacity(0.85) : Color.orange)
                    .fontWeight(.semibold)
            }
            row("Synth", player.engineLabel)
        }
        .font(.system(.caption, design: .monospaced))
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v)
        }
    }

    private var paletteStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Palette")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            FlowPitches(pitches: song.spec.palette, active: player.activePitches())
        }
    }

    private var rollPane: some View {
        VStack(spacing: 0) {
            PianoRollView(song: song, currentTime: player.currentTime) { time in
                player.seek(to: time)
            }
            .frame(minHeight: 220)
            .padding(.horizontal, 16)
            .padding(.top, 12)

            KeyboardView(
                lo: max(0, Int(song.pitchMin) - 2),
                hi: min(127, Int(song.pitchMax) + 2),
                active: player.activePitches().union(player.previewPitch.map { Set([$0]) } ?? []),
                palette: Set(song.spec.palette),
                onDown: { player.noteOnPreview($0) },
                onUp: { player.noteOffPreview($0) }
            )
            .frame(height: 72)
            .padding(.horizontal, 16)
            .padding(.top, 8)

            mappingTable
                .padding(16)
        }
    }

    private var mappingTable: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(song.isCompressed ? "Wire byte → notes" : "Byte → notes")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            let rows = Array(song.payload.enumerated().prefix(48))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(rows, id: \.offset) { item in
                        let notes = song.notes(inColumn: item.offset).filter { $0.role == .data }
                        HStack(spacing: 10) {
                            Text(String(format: "%04d", item.offset))
                                .foregroundStyle(.tertiary)
                                .frame(width: 44, alignment: .leading)
                            Text(String(format: "%02X", item.element))
                                .fontWeight(.semibold)
                                .frame(width: 28, alignment: .leading)
                            Text(byteGlyph(item.element))
                                .frame(width: 18)
                            Text(notes.map { NoteName.label($0.pitch) }.joined(separator: "  "))
                                .foregroundStyle(Theme.gold)
                            Spacer()
                        }
                        .font(.system(.caption, design: .monospaced))
                    }
                    if song.payload.count > 48 {
                        Text("Showing first 48 of \(song.payload.count) bytes")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.card)
            )
        }
    }

    private func byteGlyph(_ b: UInt8) -> String {
        if b == 9 { return "⇥" }
        if b == 10 { return "↵" }
        if b == 13 { return "⏎" }
        if b == 32 { return "·" }
        if (32..<127).contains(b) { return String(UnicodeScalar(b)) }
        return "·"
    }

    private var aboutPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Glyphone encodes arbitrary bytes as Standard MIDI. The files play in any MIDI player and decode back to the original payload.")
                    .fixedSize(horizontal: false, vertical: true)

                Group {
                    Text("Schemes")
                        .font(.headline)
                    aboutRow("Cluster", "Each byte is one column of up to eight simultaneous notes, LSB at the bottom of the palette — the piano-roll analogue of 8-channel paper tape. Bits that stay set are held as one MIDI note (preview and export match). Optional channel-15 feed pulse (off by default) clicks every column; decode does not need it.")
                    aboutRow("Stream", "Each byte is two sequential notes: high nibble, then low nibble, walked across a 16-pitch scale palette. This is the most melody-like lossless mode.")
                    aboutRow("Dyad", "Each byte is a two-note chord. The lower voice carries the high nibble on the first 16 palette pitches; the upper voice carries the low nibble on the next 16.")
                }

                Group {
                    Text("Files")
                        .font(.headline)
                    Text("Export writes a format-1 SMF (`.mid`) with a `GLYPHONE/1` text meta-event, tempo, program change, and CRC-32 of the original payload. Optional compression (Auto / LZFSE / Zlib / LZ4 / LZMA) shrinks the bytes before they become notes; the codec is stored in the header and Decode reverses it. Compression runs on the complete source first; the 512 KB (single) / 1024 KB (multipart) ceiling applies to the compressed wire. If the wire still overflows, Export writes a set of volume files (`Archive.glyph-001.mid`, `Archive.glyph-002.mid`, …) instead of a truncated prefix. Each volume holds a chunk of the original, with `fileid`, `part`, `vols`, `offset`, `totalsize`, `partcrc`, and `fullcrc`. Decode accepts the set, verifies, sorts, and reconstructs the original — and names any missing volume. Multipart tracks keep a single file but put each wire chunk on its own data track (shared timeline). Use Decode (or drop a .mid, or several volume files) to recover the text or original file. Salvage reconstructs a payload from MIDI that lost its header, was re-exported from a DAW, or is truncated — then Copy to Encode writes a healthy Glyphone file.")
                        .fixedSize(horizontal: false, vertical: true)
                }

                Group {
                    Text("Playback")
                        .font(.headline)
                    Text("Uses the macOS General MIDI DLS synth. Space in the Controls menu plays and pauses; ⌘↩ also plays. Click the roll to seek. Click keys to preview pitches.")
                        .fixedSize(horizontal: false, vertical: true)
                }

                Group {
                    Text("Performance layer")
                        .font(.headline)
                    Text("Optional, off by default, and off the data path. Channel 0 (and the cluster feed on 15) still carry the payload. When Performance is on, a separate track adds bass, a slow pad, drums derived from byte classes, pan and instrument changes over sections, phrase markers, and playback dynamics. Decode ignores all of it.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(24)
            .frame(maxWidth: 720, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func aboutRow(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(body)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Transport

    private var transport: some View {
        VStack(spacing: 8) {
            if mode == .encode || mode == .decode || mode == .salvage {
                PianoRollView(song: activeSong, currentTime: player.currentTime) { time in
                    player.seek(to: time)
                }
                .frame(height: 150)
                .padding(.horizontal, 16)
                .padding(.top, 10)
            }

            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    MusicPlayButton(playing: player.isPlaying, shortcut: .return, modifiers: [.command]) { player.togglePlay() }
                        .disabled((mode == .decode || mode == .salvage) && decodeSession == nil)

                    MusicStopButton { player.stop() }
                    MusicLoopToggle(looping: $player.looping)

                    Toggle(isOn: $player.reverbEnabled) {
                        Text("Reverb")
                    }
                    .toggleStyle(.checkbox)
                    .fixedSize()

                    HStack(spacing: 6) {
                        Text("Tempo")
                            .foregroundStyle(.secondary)
                            .fixedSize()
                        Slider(value: Binding(
                            get: { activeSong.spec.tempoBPM },
                            set: { setTempo($0) }
                        ), in: 48...200, step: 1)
                        Text("\(Int(activeSong.spec.tempoBPM.rounded()))")
                            .font(.caption.monospacedDigit())
                            .frame(minWidth: 28, alignment: .trailing)
                            .fixedSize()
                    }
                    .frame(minWidth: 180, maxWidth: 260)

                    MusicVolumeSlider(volume: $player.volume)
                        .frame(minWidth: 140, maxWidth: 200)

                    Spacer(minLength: 0)
                }

                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    if mode == .decode || mode == .salvage {
                        Button(mode == .salvage ? "Salvage MIDI…" : "Decode MIDI…") {
                            if mode == .salvage { salvageMIDI() } else { openMIDI() }
                        }
                        Button("Save Text…") { saveDecodedText() }
                            .disabled(decodeSession == nil || decodeText.isEmpty)
                        if decodeSession?.result.spec.kind == .archive {
                            Button("Extract Folder…") { restoreDecodedFile() }
                        } else if decodeSession?.result.spec.kind == .file || decodeSession?.isBinary == true {
                            Button("Restore File…") { restoreDecodedFile() }
                        }
                    } else {
                        Button("Decode MIDI…") { openMIDI() }
                        Button("Encode File…") { encodeAnyFile() }
                        Button("Export MIDI…") { exportMIDI() }
                            .keyboardShortcut("s", modifiers: [.command])
                        if spec.kind == .archive {
                            Button("Extract Folder…") { extractBytes(fullSource ?? song.originalPayload) }
                        } else if spec.kind == .file {
                            Button("Restore File…") { restoreFile() }
                        }
                    }
                }
            }
            .controlSize(.regular)
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .background(Theme.marble)
    }

    // MARK: - Encode / IO

    private func scheduleRecompute() {
        recomputeWorkItem?.cancel()
        let work = DispatchWorkItem {
            recomputeNow()
        }
        recomputeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    private func recomputeNow() {
        if binaryName != nil {
            if let full = fullSource {
                let prepared = volumePreview(full, spec: spec, skipSlow: false)
                applyPayload(prepared.data, spec: prepared.spec, name: binaryName, skipSlow: false)
                statusMessage = prepared.status
                return
            }
            var next = spec
            next.sourceByteCount = song.spec.sourceByteCount
            next.fileID = song.spec.fileID
            next.volumeIndex = song.spec.volumeIndex
            next.volumeCount = song.spec.volumeCount
            next.volumeOffset = song.spec.volumeOffset
            next.totalSize = song.spec.totalSize
            next.fullCRC = song.spec.fullCRC
            applyPayload(song.originalPayload, spec: next, name: binaryName, skipSlow: false)
            return
        }
        var next = spec
        next.kind = .text
        next.sourceByteCount = nil
        let original = Data(plainText.utf8)
        let prepared = volumePreview(original, spec: next, skipSlow: true)
        applyPayload(prepared.data, spec: prepared.spec, name: nil, skipSlow: true)
        scheduleFullCompress()
        decodeWarning = nil
        crcOK = true
        statusMessage = prepared.status
    }

    private struct VolumePreview {
        var spec: EncodeSpec
        var data: Data
        var count: Int
        var status: String?
    }

    private func volumePreview(_ original: Data, spec: EncodeSpec, skipSlow: Bool = false) -> VolumePreview {
        var next = spec
        next.sourceByteCount = nil
        next.fileID = nil
        next.volumeIndex = nil
        next.volumeCount = nil
        next.volumeOffset = nil
        next.totalSize = nil
        next.fullCRC = nil
        let planned = EncodeEngine.plan(original, spec: next, skipSlowCompression: skipSlow)
        guard planned.isTruncated else {
            return VolumePreview(spec: next, data: original, count: 1, status: nil)
        }
        let limit = EncodeEngine.payloadLimit(for: next)
        let count = max(1, (original.count + limit - 1) / limit)
        let fullCRC = CRC32.hash(original)
        next.fileID = CRC32.hex(fullCRC)
        next.volumeIndex = 1
        next.volumeCount = count
        next.volumeOffset = 0
        next.totalSize = original.count
        next.fullCRC = fullCRC
        let stem = ExportName.stem(text: plainText, fileName: next.originalName ?? binaryName)
        let sample = GlyphoneVolume.fileName(stem: stem, index: 1, total: count)
        return VolumePreview(
            spec: next,
            data: Data(original.prefix(limit)),
            count: count,
            status: "Volume 1 of \(count) — Export MIDI writes \(sample) …"
        )
    }

    /// Live Auto skips LZMA; after typing settles, pick the real winner so the UI matches export.
    private func scheduleFullCompress() {
        fullCompressWorkItem?.cancel()
        guard spec.compression == .auto, binaryName == nil else { return }
        let work = DispatchWorkItem {
            var next = spec
            next.kind = .text
            next.sourceByteCount = nil
            let prepared = volumePreview(Data(plainText.utf8), spec: next, skipSlow: false)
            applyPayload(prepared.data, spec: prepared.spec, name: nil, skipSlow: false)
            statusMessage = prepared.status
        }
        fullCompressWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func applyPayload(
        _ data: Data,
        spec: EncodeSpec,
        name: String?,
        skipSlow: Bool = true,
        immediate: Bool = false
    ) {
        var next = spec
        if let name {
            if next.kind != .archive {
                next.kind = .file
            }
            next.originalName = name
        } else {
            next.kind = .text
            next.originalName = nil
        }
        let preference = next.compression
        encodeGeneration += 1
        let gen = encodeGeneration
        let skipLZMA = skipSlow && name == nil
        let install: (EncodedSong) -> Void = { encoded in
            guard gen == encodeGeneration else { return }
            encodedCompressionPreference = preference
            song = encoded
            player.replace(encoded)
            crcOK = true
        }
        if !immediate, data.count >= 8_192 {
            DispatchQueue.global(qos: .userInitiated).async {
                let encoded = EncodeEngine.encode(payload: data, spec: next, skipSlowCompression: skipLZMA)
                DispatchQueue.main.async { install(encoded) }
            }
        } else {
            install(EncodeEngine.encode(payload: data, spec: next, skipSlowCompression: skipLZMA))
        }
    }

    private func newDocument() {
        recomputeWorkItem?.cancel()
        fullCompressWorkItem?.cancel()
        suppressLive = true
        binaryName = nil
        fullSource = nil
        volumeInbox = []
        decodeWarning = nil
        crcOK = true
        spec = EncodeSpec()
        encodedCompressionPreference = spec.compression
        plainText = ""
        song = EncodeEngine.encode(text: "", spec: spec)
        player.load(song)
        statusMessage = "New document"
        suppressLive = false
        textFocused = true
        mode = .encode
    }

    private func consumePendingOpens() {
        let urls = OpenFileBridge.drain()
        guard !urls.isEmpty else { return }
        if urls.count > 1 {
            let midi = urls.filter { FileSupport.isMIDI($0) }
            if midi.count == urls.count {
                openMIDI(urls: midi)
                return
            }
            encodeURLs(urls)
            return
        }
        loadURL(urls[0])
    }

    private func loadURL(_ url: URL) {
        if isDirectory(url) {
            encodeURLs([url])
            return
        }
        let ext = url.pathExtension.lowercased()
        if FileSupport.isMIDI(url) {
            openMIDI(url: url)
        } else if ["txt", "md", "text"].contains(ext) {
            do {
                let text = try String(contentsOf: url, encoding: .utf8)
                suppressLive = true
                binaryName = nil
                spec.kind = .text
                spec.originalName = nil
                plainText = text
                suppressLive = false
                recomputeNow()
                mode = .encode
                statusMessage = "Loaded \(url.lastPathComponent)"
            } catch {
                statusMessage = error.localizedDescription
            }
        } else {
            encodeFile(url: url)
        }
    }

    private func isDirectory(_ url: URL) -> Bool {
        FileSupport.isDirectory(url)
    }

    private func openMIDI() {
        let panel = FilePanels.open(title: "Decode Glyphone MIDI", multiple: true, types: [.midi])
        panel.begin { result in
            guard result == .OK, !panel.urls.isEmpty else { return }
            if panel.urls.count == 1 {
                openMIDI(url: panel.urls[0])
            } else {
                openMIDI(urls: panel.urls)
            }
        }
    }

    private func openMIDI(urls: [URL]) {
        var results: [(String, DecodeResult)] = []
        var failures: [(String, Error)] = []
        for url in urls {
            do {
                results.append((url.lastPathComponent, try MIDICodec.read(url: url)))
            } catch {
                if urls.count == 1, case GlyphoneError.notGlyphone = error {
                    salvageMIDI(url: url)
                    return
                }
                failures.append((url.lastPathComponent, error))
            }
        }
        guard !results.isEmpty else {
            mode = .decode
            if let first = failures.first {
                statusMessage = "Couldn’t decode \(first.0): \(first.1.localizedDescription)"
            } else {
                statusMessage = "Couldn’t decode the dropped MIDI files."
            }
            return
        }

        // Never silently drop a member of a volume set. A single failed read can
        // otherwise make a complete set look incomplete and makes restoration
        // impossible without telling the user which file caused it.
        if !failures.isEmpty, results.contains(where: { $0.1.spec.isVolumePart }) {
            mode = .decode
            let detail = failures.prefix(4).map { "\($0.0): \($0.1.localizedDescription)" }.joined(separator: " · ")
            let more = failures.count > 4 ? " · +\(failures.count - 4) more" : ""
            statusMessage = "Volume set not assembled — \(failures.count) file(s) failed to decode. \(detail)\(more)"
            return
        }

        presentDecoded(results)
        if !failures.isEmpty {
            let names = failures.prefix(3).map(\.0).joined(separator: ", ")
            statusMessage = "Decoded \(results.count) file(s); skipped \(failures.count): \(names)"
        }
    }

    private func openMIDI(url: URL) {
        do {
            let decoded = try MIDICodec.read(url: url)
            presentDecoded([(url.lastPathComponent, decoded)])
        } catch {
            if case GlyphoneError.notGlyphone = error {
                salvageMIDI(url: url)
                return
            }
            mode = .decode
            statusMessage = error.localizedDescription
        }
    }

    private func presentDecoded(_ items: [(String, DecodeResult)]) {
        let incoming = items.map(\.1)
        let names = items.map(\.0)
        let volumes = incoming.filter(\.spec.isVolumePart)
        if !volumes.isEmpty {
            for part in volumes {
                volumeInbox.removeAll {
                    $0.spec.fileID == part.spec.fileID && $0.spec.volumeIndex == part.spec.volumeIndex
                }
                volumeInbox.append(part)
            }
            let id = volumes[0].spec.fileID
            let group = volumeInbox.filter { $0.spec.fileID == id }
            do {
                let assembled = try GlyphoneVolume.assemble(group)
                volumeInbox.removeAll { $0.spec.fileID == id }
                let playback = group.min(by: { ($0.spec.volumeIndex ?? 0) < ($1.spec.volumeIndex ?? 0) })?.song
                installDecode(
                    assembled,
                    name: names.joined(separator: " + "),
                    note: "Reassembled \(group.count) volumes",
                    playback: playback
                )
                statusMessage = "Reconstructed \(assembled.payload.count.formatted()) bytes from \(group.count) volumes"
                return
            } catch {
                let note = (error as? GlyphoneError).flatMap(GlyphoneVolume.missingDescription) ?? error.localizedDescription
                installDecode(volumes[0], name: names[0], note: note)
                statusMessage = note
                return
            }
        }
        installDecode(incoming[0], name: names[0], note: nil)
        statusMessage = "Decoded \(names[0])" + (incoming[0].crcOK ? "" : " (CRC warning)")
    }

    private func installDecode(_ decoded: DecodeResult, name: String, note: String?, playback: EncodedSong? = nil) {
        let isArchive = decoded.spec.kind == .archive || FolderArchive.isArchive(decoded.payload)
        let text: String
        if isArchive, let packed = try? FolderArchive.unpack(decoded.payload) {
            text = FolderArchive.contentsText(packed)
        } else {
            text = decoded.text ?? MIDISalvage.displayText(decoded.payload)
        }
        decodeText = text
        decodeSession = DecodeSession(
            fileName: name,
            result: decoded,
            song: playback ?? decoded.song,
            isBinary: isArchive || decoded.spec.kind == .file || decoded.text == nil,
            volumeNote: note
        )
        decodeCopied = false
        player.load(decodeSession?.song ?? decoded.song)
        mode = .decode
    }

    private func probeReliability() {
        var probeSpec = spec
        let scheme = song.spec.scheme == .auto ? Scheme.cluster : song.spec.scheme
        probeSpec.scheme = scheme
        probeSpec.compression = .none
        probeSpec.performance = false
        probeSpec.feedAudible = false
        let payload = fullSource ?? (binaryName == nil ? Data(plainText.utf8) : song.originalPayload)
        statusMessage = "Probing reliability…"
        DispatchQueue.global(qos: .userInitiated).async {
            let text = ReliabilityProbe.report(userPayload: payload, spec: probeSpec, schemes: [scheme])
            DispatchQueue.main.async {
                ReliabilityProbe.show(text)
                statusMessage = "Reliability probe — \(scheme.title)"
            }
        }
    }

    private func salvageMIDI() {
        let panel = FilePanels.open(title: "Salvage MIDI", types: [.midi])
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            salvageMIDI(url: url)
        }
    }

    private func salvageMIDI(url: URL) {
        do {
            let report = try MIDISalvage.salvage(url: url)
            let decoded = report.result
            let isArchive = decoded.spec.kind == .archive || FolderArchive.isArchive(decoded.payload)
            decodeText = MIDISalvage.displayText(decoded.payload)
            decodeSession = DecodeSession(
                fileName: url.lastPathComponent,
                result: decoded,
                song: decoded.song,
                isBinary: isArchive || decoded.spec.kind == .file || decoded.text == nil,
                salvaged: report.inferred,
                salvageDetail: report.detail
            )
            decodeCopied = false
            player.load(decoded.song)
            mode = .salvage
            let pct = Int((report.confidence * 100).rounded())
            statusMessage = "Salvaged \(url.lastPathComponent) — \(report.detail) (\(pct)% confidence)"
        } catch {
            mode = .salvage
            statusMessage = error.localizedDescription
        }
    }

    private func setTempo(_ bpm: Double) {
        if (mode == .decode || mode == .salvage), var session = decodeSession {
            var next = session.song.spec
            next.tempoBPM = bpm
            session.song = session.song.rebaked(spec: next)
            decodeSession = session
            player.replace(session.song, restartVoices: false)
        } else {
            spec.tempoBPM = bpm
        }
    }

    private func copyDecodedText() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(decodeText, forType: .string)
        decodeCopied = true
        statusMessage = "Copied decoded text"
    }

    private func copyDecodedToEncode() {
        guard let session = decodeSession else { return }
        suppressLive = true
        spec = session.song.spec
        spec.fileID = nil
        spec.volumeIndex = nil
        spec.volumeCount = nil
        spec.volumeOffset = nil
        spec.totalSize = nil
        spec.fullCRC = nil
        spec.sourceByteCount = session.result.spec.isVolumePart ? nil : spec.sourceByteCount
        encodedCompressionPreference = spec.compression
        if session.isBinary {
            binaryName = session.result.spec.originalName ?? session.fileName
            plainText = decodeText
            song = session.song
            fullSource = session.result.spec.isVolumePart ? nil : session.result.payload
        } else {
            binaryName = nil
            spec.kind = .text
            spec.originalName = nil
            plainText = session.result.text ?? decodeText
            fullSource = nil
        }
        suppressLive = false
        if !session.isBinary {
            recomputeNow()
        } else {
            player.load(song)
        }
        mode = .encode
        statusMessage = "Copied decode into Encode"
        textFocused = true
    }

    private func saveDecodedText() {
        guard decodeSession != nil, !decodeText.isEmpty else { return }
        let panel = FilePanels.save(title: "Save Decoded Text", types: [.plainText])
        let stem = decodeSession.map {
            URL(fileURLWithPath: $0.fileName).deletingPathExtension().lastPathComponent
        } ?? "decoded"
        panel.nameFieldStringValue = "\(stem).txt"
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            do {
                if let session = decodeSession, session.isBinary, session.result.text == nil {
                    try session.result.payload.write(to: url)
                } else {
                    try decodeText.write(to: url, atomically: true, encoding: .utf8)
                }
                statusMessage = "Saved \(url.lastPathComponent)"
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    private func restoreDecodedFile() {
        guard let session = decodeSession else { return }
        if session.result.spec.kind == .archive || FolderArchive.isArchive(session.result.payload) {
            extractBytes(session.result.payload)
        } else {
            restoreBytes(session.result.payload, spec: session.result.spec)
        }
    }

    private func encodeAnyFile() {
        let panel = FilePanels.open(title: "Encode File or Folder", multiple: true, directories: true)
        panel.begin { result in
            guard result == .OK else { return }
            let urls = panel.urls
            if urls.count == 1, !isDirectory(urls[0]) {
                encodeFile(url: urls[0])
            } else if !urls.isEmpty {
                encodeURLs(urls)
            }
        }
    }

    private func encodeURLs(_ urls: [URL]) {
        do {
            let packed = try FolderArchive.collect(fromURLs: urls)
            guard !packed.entries.isEmpty else {
                statusMessage = "No files to encode in the dropped folder."
                return
            }
            let blob = FolderArchive.pack(packed)
            spec.sourceByteCount = nil
            spec.kind = .archive
            spec.originalName = packed.rootName
            suppressLive = true
            binaryName = packed.rootName
            fullSource = blob
            let preview = FolderArchive.contentsText(packed)
            let prepared = volumePreview(blob, spec: spec, skipSlow: false)
            applyPayload(prepared.data, spec: prepared.spec, name: packed.rootName, skipSlow: false, immediate: true)
            spec.kind = .archive
            song.spec.kind = .archive
            plainText = preview
            crcOK = true
            decodeWarning = nil
            suppressLive = false
            if prepared.count > 1 {
                statusMessage = "Packed \(packed.rootName) (\(packed.fileCount.formatted()) files) as \(prepared.count) volumes — \(prepared.status ?? "")"
            } else {
                fullSource = nil
                statusMessage = "Encoded folder \(packed.rootName) — \(packed.fileCount.formatted()) files (\(packed.byteCount.formatted()) bytes)"
            }
            mode = .encode
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func extractArchive(_ encoded: EncodedSong) {
        extractBytes(encoded.originalPayload)
    }

    private func extractBytes(_ payload: Data) {
        do {
            let packed = try FolderArchive.unpack(payload)
            let panel = FilePanels.open(title: "Extract Folder Archive", directories: true, files: false)
            panel.canCreateDirectories = true
            panel.prompt = "Extract"
            panel.message = "Choose a folder to receive “\(packed.rootName)” (\(packed.fileCount.formatted()) files)."
            panel.begin { result in
                guard result == .OK, let dest = panel.url else { return }
                do {
                    try FolderArchive.extract(packed, to: dest)
                    statusMessage = "Extracted \(packed.fileCount.formatted()) files to \(packed.rootName)"
                } catch {
                    statusMessage = error.localizedDescription
                }
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func encodeFile(url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let original = try Data(contentsOf: url)
            spec.sourceByteCount = nil
            spec.kind = .file
            spec.originalName = url.lastPathComponent
            suppressLive = true
            binaryName = url.lastPathComponent
            fullSource = original
            let prepared = volumePreview(original, spec: spec, skipSlow: false)
            applyPayload(prepared.data, spec: prepared.spec, name: url.lastPathComponent, skipSlow: false, immediate: true)
            if let text = String(data: original, encoding: .utf8), !text.contains("\0") {
                plainText = text
            } else {
                plainText = hexPreview(original)
            }
            crcOK = true
            decodeWarning = nil
            suppressLive = false
            if prepared.count > 1 {
                statusMessage = "Encoded \(url.lastPathComponent) as \(prepared.count) volumes — \(prepared.status ?? "")"
            } else {
                fullSource = nil
                statusMessage = "Encoded \(url.lastPathComponent) (\(original.count) bytes)"
            }
            mode = .encode
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    // Transfer the displayed musical preview, not a destructive edit of the payload.
    private func sendToXOR(intoA: Bool) {
        guard let onSendToXOR else { return }
        let current = activeSong
        let title = (mode == .decode || mode == .salvage) ? (decodeSession?.fileName ?? "Glyphone") : (binaryName ?? "Glyphone preview")
        onSendToXOR(MIDICodec.write(song: current), title, intoA)
    }

    private func exportMIDI() {
        var exportSpec = spec
        exportSpec.sourceByteCount = nil
        exportSpec.fileID = nil
        exportSpec.volumeIndex = nil
        exportSpec.volumeCount = nil
        exportSpec.volumeOffset = nil
        exportSpec.totalSize = nil
        exportSpec.fullCRC = nil
        if binaryName != nil {
            exportSpec.kind = spec.kind
            exportSpec.originalName = spec.originalName
        }
        let source = fullSource ?? (binaryName == nil ? Data(plainText.utf8) : song.originalPayload)
        let songs = GlyphoneVolume.encode(source, spec: exportSpec, skipSlowCompression: false)
        if let first = songs.first {
            song = first
            player.replace(first)
        }

        let panel = FilePanels.save(title: songs.count > 1 ? "Export Glyphone Volumes" : "Export MIDI", types: [.midi])
        if songs.count > 1, let first = songs.first {
            panel.nameFieldStringValue = ExportName.volume(
                text: plainText,
                fileName: binaryName ?? spec.originalName,
                spec: first.spec,
                index: 1,
                total: songs.count
            )
            panel.message = "This payload is \(songs.count) volumes. Glyphone will write \(songs.count) files next to the name you choose (\(GlyphoneVolume.fileName(stem: ExportName.stem(text: plainText, fileName: binaryName ?? spec.originalName), index: 1, total: songs.count)) …)."
        } else if let full = songs.first {
            panel.nameFieldStringValue = ExportName.midi(
                text: plainText,
                fileName: binaryName ?? spec.originalName,
                spec: full.spec,
                truncated: full.isTruncated
            )
        }
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            do {
                let written = try GlyphoneVolume.write(songs, chosenURL: url)
                if written.count == 1 {
                    statusMessage = "Saved \(written[0].lastPathComponent)"
                } else {
                    statusMessage = "Saved \(written.count) volumes (\(written[0].lastPathComponent) … \(written.last?.lastPathComponent ?? ""))"
                }
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    private func restoreFile() {
        if let full = fullSource {
            var fullSpec = spec
            fullSpec.sourceByteCount = nil
            fullSpec.volumeIndex = nil
            fullSpec.volumeCount = nil
            restoreBytes(full, spec: fullSpec)
            return
        }
        restorePayload(song)
    }

    private func restorePayload(_ encoded: EncodedSong) {
        restoreBytes(encoded.originalPayload, spec: encoded.spec)
    }

    private func restoreBytes(_ data: Data, spec: EncodeSpec) {
        let panel = FilePanels.save(title: "Restore Original File")
        let truncated = spec.sourceByteCount.map { $0 > data.count } ?? false
        if spec.isVolumePart {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "This is one volume, not the original file"
            let part = spec.volumeIndex ?? 0
            let total = spec.volumeCount ?? 0
            alert.informativeText = "This MIDI is volume \(part) of \(total). Restoring it writes only this chunk. Open every .glyph-NNN.mid in the set to reconstruct the original file. Restore this part anyway?"
            alert.addButton(withTitle: "Restore Volume")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        } else if truncated {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "This MIDI is only a prefix"
            let got = data.count.formatted()
            let source = (spec.sourceByteCount ?? data.count).formatted()
            alert.informativeText = "Encoded \(got) of \(source) bytes. Restoring this MIDI cannot recover the rest of the original file. Restore the encoded prefix anyway?"
            alert.addButton(withTitle: "Restore Prefix")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let restoreName: String
        if let original = spec.originalName {
            let url = URL(fileURLWithPath: original)
            restoreName = truncated
                ? "\(url.deletingPathExtension().lastPathComponent)-prefix.\(url.pathExtension.isEmpty ? "bin" : url.pathExtension)"
                : original
        } else {
            restoreName = truncated ? "payload-prefix.bin" : "payload.bin"
        }
        panel.nameFieldStringValue = restoreName
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url)
                statusMessage = truncated
                    ? "Restored PREFIX \(url.lastPathComponent)"
                    : "Restored \(url.lastPathComponent)"
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    private func hexPreview(_ data: Data) -> String {
        let shown = data.prefix(512)
        let body = shown.map { String(format: "%02x", $0) }.joined(separator: " ")
        if data.count > shown.count {
            return body + "\n… \(data.count - shown.count) more bytes"
        }
        return body
    }

    private func formatDuration(_ t: TimeInterval) -> String {
        if t < 60 { return String(format: "%.1fs", t) }
        let m = Int(t) / 60
        let s = t - Double(m * 60)
        return String(format: "%d:%04.1f", m, s)
    }
}

private struct FlowPitches: View {
    let pitches: [UInt8]
    let active: Set<UInt8>

    var body: some View {
        FlexibleWrap {
            ForEach(Array(pitches.enumerated()), id: \.offset) { _, pitch in
                Text(NoteName.label(pitch))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        Capsule().fill(active.contains(pitch) ? Theme.gold : Theme.goldSoft)
                    )
                    .foregroundStyle(active.contains(pitch) ? Theme.ink : Theme.gold)
            }
        }
    }
}

/// Simple wrapping layout for palette chips (macOS 13-safe).
private struct FlexibleWrap<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 4)], alignment: .leading, spacing: 4) {
            content
        }
    }
}
