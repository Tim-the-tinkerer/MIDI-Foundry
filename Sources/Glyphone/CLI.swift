import AppCore
import MusicCore
import AppKit
import SwiftUI

public enum GlyphoneCLI {
    @MainActor public static func runIfRequested() -> Bool {
        let args = CommandLine.arguments

        if args.contains("--self-test") {
            let result = EncodeEngine.runSelfTest()
            print(result)
            exit(result.hasPrefix("Self-test passed") ? 0 : 1)
        }

        if args.contains("--probe") {
            var spec = EncodeSpec()
            spec.compression = .none
            spec.performance = false
            spec.feedAudible = false
            if let sidx = args.firstIndex(of: "--scheme"), args.count > sidx + 1,
               let scheme = Scheme(rawValue: args[sidx + 1]), scheme != .auto {
                spec.scheme = scheme
            }
            if let sidx = args.firstIndex(of: "--scale"), args.count > sidx + 1,
               let scale = PitchScale(rawValue: args[sidx + 1]) {
                spec.scale = scale
            }
            var payload: Data?
            if let idx = args.firstIndex(of: "--probe"), args.count > idx + 1, !args[idx + 1].hasPrefix("-") {
                let url = URL(fileURLWithPath: args[idx + 1])
                do {
                    payload = try Data(contentsOf: url)
                } catch {
                    print("PROBE FAILED: \(error)")
                    exit(1)
                }
            }
            let schemes = spec.scheme == .auto ? Scheme.mappingCases : [spec.scheme]
            print(ReliabilityProbe.report(userPayload: payload, spec: spec, schemes: schemes))
            exit(0)
        }

        if let idx = args.firstIndex(of: "--encode"), args.count > idx + 2 {
            let src = URL(fileURLWithPath: args[idx + 1])
            let dest = URL(fileURLWithPath: args[idx + 2])
            var spec = EncodeSpec()
            if let sidx = args.firstIndex(of: "--scheme"), args.count > sidx + 1,
               let scheme = Scheme(rawValue: args[sidx + 1]) {
                spec.scheme = scheme
            }
            if let sidx = args.firstIndex(of: "--scale"), args.count > sidx + 1,
               let scale = PitchScale(rawValue: args[sidx + 1]) {
                spec.scale = scale
            }
            if let cidx = args.firstIndex(of: "--compress"), args.count > cidx + 1 {
                spec.compression = CompressionKind.parse(args[cidx + 1])
                if args[cidx + 1].lowercased() == "auto" {
                    spec.compression = .auto
                }
            }
            if let kidx = args.firstIndex(of: "--chunk"), args.count > kidx + 1,
               let n = Int(args[kidx + 1]), n > 0 {
                spec.trackLayout = .chunks
                spec.chunkBytes = max(64, n)
            }
            if let uidx = args.firstIndex(of: "--unit") ?? args.firstIndex(of: "--length") {
                let raw = args.count > uidx + 1 ? args[uidx + 1] : ""
                guard let unit = NoteUnit.parse(raw) else {
                    print("ENCODE FAILED: unknown unit '\(raw)'. Use \(NoteUnit.acceptedNames).")
                    exit(1)
                }
                spec.unit = unit
                spec.rawUnitTicks = nil
            }
            if let tidx = args.firstIndex(of: "--ticks") {
                let raw = args.count > tidx + 1 ? args[tidx + 1] : ""
                guard let ticks = Int(raw), ticks > 0 else {
                    print("ENCODE FAILED: --ticks needs a whole number of ticks, 1...9600.")
                    exit(1)
                }
                guard ticks <= 9_600 else {
                    print("ENCODE FAILED: --ticks \(ticks) is above 9600.")
                    exit(1)
                }
                spec.setUnitTicks(ticks)
            }
            do {
                var original: Data
                if FileSupport.isDirectory(src) {
                    let packed = try FolderArchive.collect(from: src)
                    guard !packed.entries.isEmpty else {
                        throw GlyphoneError.empty
                    }
                    original = FolderArchive.pack(packed)
                    spec.kind = .archive
                    spec.originalName = packed.rootName
                    fputs("archive \(packed.rootName): \(packed.fileCount) files, \(packed.byteCount) bytes\n", stderr)
                } else {
                    original = try Data(contentsOf: src)
                    if (try? src.resourceValues(forKeys: [.contentTypeKey])) != nil {
                        spec.kind = .file
                        spec.originalName = src.lastPathComponent
                    }
                    if String(data: original, encoding: .utf8) != nil, src.pathExtension.lowercased() == "txt" {
                        spec.kind = .text
                        spec.originalName = nil
                    }
                }
                let songs = GlyphoneVolume.encode(original, spec: spec)
                let written = try GlyphoneVolume.write(songs, chosenURL: dest)
                if songs.count > 1 {
                    fputs(
                        "volumes: \(songs.count) files, original \(original.count) bytes, fileid \(songs[0].spec.fileID ?? "")\n",
                        stderr
                    )
                }
                let names = written.map(\.lastPathComponent).joined(separator: ", ")
                let first = songs[0]
                let comp = first.isCompressed ? " comp=\(first.spec.compression.rawValue) wire=\(first.payload.count)" : ""
                print("encoded bytes=\(original.count) notes=\(songs.reduce(0) { $0 + $1.dataNoteCount }) scheme=\(first.spec.scheme.rawValue) unit=\(first.spec.lengthLabel)\(comp) -> \(names)")
                exit(0)
            } catch {
                print("ENCODE FAILED: \(error)")
                exit(1)
            }
        }

        if let idx = args.firstIndex(of: "--salvage"), args.count > idx + 1 {
            let src = URL(fileURLWithPath: args[idx + 1])
            do {
                let report = try MIDISalvage.salvage(url: src)
                if args.count > idx + 2 {
                    try report.result.payload.write(to: URL(fileURLWithPath: args[idx + 2]))
                } else {
                    let text = MIDISalvage.displayText(report.result.payload)
                    print(text)
                }
                fputs(
                    "salvaged bytes=\(report.result.payload.count) confidence=\(Int((report.confidence * 100).rounded())) \(report.detail)\n",
                    stderr
                )
                exit(0)
            } catch {
                print("SALVAGE FAILED: \(error)")
                exit(1)
            }
        }

        if let idx = args.firstIndex(of: "--decode"), args.count > idx + 1 {
            let rest = Array(args[(idx + 1)...])
            var midiURLs: [URL] = []
            var dest: URL?
            for (i, arg) in rest.enumerated() {
                let url = URL(fileURLWithPath: arg)
                if FileSupport.isMIDI(url) {
                    midiURLs.append(url)
                } else if i == rest.count - 1 {
                    dest = url
                } else {
                    midiURLs.append(url)
                }
            }
            do {
                guard !midiURLs.isEmpty else {
                    throw GlyphoneError.empty
                }
                var parts: [DecodeResult] = []
                for url in midiURLs {
                    parts.append(try MIDICodec.read(url: url))
                }
                let decoded: DecodeResult
                if parts.contains(where: { $0.spec.isVolumePart }) {
                    decoded = try GlyphoneVolume.assemble(parts)
                } else {
                    decoded = parts[0]
                }
                if let dest {
                    try decoded.payload.write(to: dest)
                } else if let text = decoded.text {
                    print(text)
                } else {
                    FileHandle.standardOutput.write(decoded.payload)
                }
                var extra = ""
                if decoded.spec.isVolumePart {
                    extra = " volume \(decoded.spec.volumeIndex ?? 0)/\(decoded.spec.volumeCount ?? 0)"
                } else if let source = decoded.spec.sourceByteCount, source > decoded.payload.count {
                    extra = " PREFIX \(decoded.payload.count)/\(source)"
                } else if midiURLs.count > 1 {
                    extra = " volumes=\(midiURLs.count)"
                }
                fputs("decoded bytes=\(decoded.payload.count) crc=\(decoded.crcOK ? "ok" : "FAIL") scheme=\(decoded.spec.scheme.rawValue)\(extra)\n", stderr)
                exit(decoded.crcOK ? 0 : 2)
            } catch {
                if let gp = error as? GlyphoneError, let missing = GlyphoneVolume.missingDescription(gp) {
                    print("DECODE FAILED: \(missing)")
                } else {
                    print("DECODE FAILED: \(error)")
                }
                exit(1)
            }
        }

        return false
    }
}
