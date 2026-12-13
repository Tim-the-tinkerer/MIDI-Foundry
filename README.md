# MIDI Foundry — Where sound, data, and music converge.

A native, offline macOS laboratory for turning sound and data into music and exploring MIDI interference. MIDI Foundry unifies Melograph 1.7.0 and Glyphone 1.12.2 in a single Swift application with three workspaces.

## Build

Requires macOS 13 or later and Xcode (Swift 5.9 or later). Double-click **Build MIDI Foundry.command**, or run:

```sh
./build-app.sh
```

Use `./build-app.sh --no-launch` to build without opening. The script compiles the application, executes the shared-library tests and the existing Glyphone, Melograph XOR/scale and transcription self-tests, copies the offline Basic Pitch model and its WebAssembly resources, then ad-hoc signs `MIDI Foundry.app`. No npm install is needed for normal builds. The original worker rebuild tools remain in `Scripts/`.

## Window sizing (1.0.1)

The native window opens at 1300 × 800 points by default, with a minimum content size of 1140 × 680. A new window-frame autosave key avoids restoring collapsed frames from 1.0.0. The window fix was confirmed working by the user in 1.0.1; the window shell is unchanged in 1.0.2 and 1.0.3.

## Workspaces

- **Melograph** — transcribe audio, video and microphone recordings using offline Basic Pitch. Edit notes, snap to scales, audition with General MIDI or the in-app Theremin, and export single or separated tracks.
- **Glyphone** — encode/decode text, files and folders as Standard MIDI using Cluster, Stream or Dyad, including compression, CRC, multipart volumes, performance layers, recovery and reliability probes. Existing Glyphone files retain their format.
- **MIDI XOR** — compare two MIDI files through velocity XOR, audition the two sources and residual, and export the residual or layered trio.

Switch using the sidebar or Command+1/2/3. Both workspace views remain mounted so edits and worker state survive switching. Switching stops the previous transport; finish an active microphone recording before switching. File and Controls menus follow the active workspace. Glyphone uses Command+Shift+P for play/pause to leave the spacebar available for text entry.

In Melograph, use **File → Send Transcription to XOR Voice A/B** to transfer the current transcription using its selected export layout. In Glyphone, use **File → Send Preview to XOR Voice A/B** to transfer the currently displayed musical preview. No intermediate file is created. A Glyphone preview may be truncated or represent only one volume; use Glyphone's ordinary export for complete archival encoding. The original Glyphone data is never edited by the transfer. XOR results must not be treated as intact Glyphone payloads.

Finder opens route Glyphone-marked MIDI to Glyphone (conductor marker sniff), ordinary MIDI to XOR, audio/video to Melograph, and other files to Glyphone. When Glyphone is selected, incoming files are handled there. Drag-and-drop inside a workspace retains the original tool behavior. Use the workspace-specific Open/Decode commands for explicit routing.

## Architecture

| Target | Responsibility |
| --- | --- |
| `MIDIFoundry` | Single native window, workspace sidebar, menus and transfer routing |
| `Melograph` | Transcription, editing, multitrack exports, MIDI XOR and Theremin |
| `Glyphone` | Lossless payload mapping, compression, volumes, salvage, playback and probe |
| `MusicCore` | Pitch scales, note names/parser, General MIDI catalog, favorites and instrument families |
| `MIDICore` | Shared big-endian I/O, bounded byte cursor, VLQ policies, SMF framing, track serialization, event ordering and tempo metadata |
| `AudioCore` | DLS synth setup and MIDI output, reusable audio graph, playback clock, level conversions and timer lifecycle |
| `MusicUI` | Shared piano keyboard, instrument picker, labeled controls, transport widgets, piano-roll surface and geometry |
| `AppCore` | Native file-panel factories, file classification, scoped reads and export-stem policies |

The 1.0.2 interface refactor keeps the original workspace layout and distinct visual styles, but shares the interactive keyboard, instrument menus, labeled settings, play/pause, stop, loop and volume controls. Both instrument menus now group the 128 General MIDI programs by family with the same favorites; only Melograph and MIDI XOR offer the in-app Theremin. Piano rolls share their drawing surface, viewport calculations, note rectangles, playhead and seeking behavior while retaining the original note-role colors, time-grid styles, editing and ghost-note overlays. Each workspace keeps its own playback scheduler, audio graph instance and MIDI parsing policy. Melograph's strict parser/tempo/SMPTE handling and Glyphone's lenient parser/format recovery serve different purposes. The shared libraries are SwiftPM targets, linked into one executable; no helper apps are launched.

In 1.0.3 both workspaces use `MIDIByteCursor`, `MIDITrackWriter`, `MIDITimedEvent` and `MIDIFile` from MIDICore. Melograph continues to write explicit status bytes and interpret tempo maps and SMPTE time; Glyphone continues to write running-status compressed MIDI, preserve payload track layout and recover partially damaged files. The legacy malformed-VLQ behavior is explicitly selected by each parser. The encoding, compression, CRC and note-pairing algorithms remain workspace-specific.

In 1.0.5, Melograph/MIDI XOR and Glyphone both use `PlaybackAudioGraph`, `PlaybackClock`, `PlaybackLevel`, `SynthMessage` and `PlaybackTicker` from AudioCore. They share graph construction, DLS channel messages and controller handling, gain math and timer lifecycle, but not one global audio engine. The original routing, effect levels, timer callback mechanisms, program-change policies and note scheduling are preserved. The Theremin bypasses reverb as before; Glyphone retains its performance layers, feed mute, velocity scaling and deferred note-offs. The prior XOR export fix is unchanged.

In 1.0.6, `AppCore` centralizes the configuration of all eleven native open/save panels, file and directory classification, synchronous security-scoped reads, and Melograph/XOR export-stem cleanup. Each workspace retains its own presentation callbacks, filters, filename conventions, and export behavior. In particular, XOR still uses its working window-attached sheet and modal fallback, captures export data before presentation, and writes atomically. Glyphone continues to use its existing multipart/archive naming and recovery policies. Long-lived access for audio loading and folder enumeration remains workspace-specific.

## Command line

From the source directory after building:

```sh
.build/release/MIDIFoundry --self-test
.build/release/MIDIFoundry --xor-self-test
.build/release/MIDIFoundry --transcribe-self-test
.build/release/MIDIFoundry --encode Examples/hello.txt /tmp/hello.mid
.build/release/MIDIFoundry --decode /tmp/hello.mid
```

The existing Glyphone `--probe`, `--salvage`, and encode/decode options remain available. See the original documentation in `Documentation/Glyphone/` (substitute the `MIDIFoundry` binary for the old executable). The original format specification, examples, changelogs, license and Melograph third-party notice are included. The original Melograph documentation is in `Documentation/Melograph/`.

## Validation status

For 1.0.6, all 18 portable tests passed on Swift 6.2.1 Linux, including three new tests covering MIDI extension policies (including the KAR distinction), directory and file reads/errors, and legacy export-stem equivalence with long Unicode inputs. The portable XOR self-test, including disk export checks, also passed with the existing Linux harness (native audio rendering excluded). All Swift sources were syntax parsed and the package manifest and build script validated. Apple security-scope acquisition and native file dialogs were not exercised on Linux. Source count: 14,272 to 14,288 Swift lines (excluding tests). Audio engines, MIDI readers/writers, encoding algorithms, resources and shared music UI files remain byte-identical; only file-related call sites, library additions, tests and build/version/documentation files changed.

For 1.0.5, all 15 portable core tests passed on Swift 6.2.1 Linux. The four new tests cover playback-clock position and rate, equivalence with the original gain/CC/velocity calculations across 1,009 volume inputs and all 128 velocities, MIDI message encoding across all 16 channels and 128 pitches/programs, and timer replacement/invalidation. Native AVFoundation/AudioToolbox files were excluded from the portable test target; all shipped Swift sources were syntax parsed, and the SwiftPM manifest and build script validated. No native audio output or macOS compilation was tested in this environment. Only the two playback engines, AudioCore additions, tests and build/version/documentation files changed.

For 1.0.3, 11 portable core tests passed. In a separate Linux test harness using actual baseline and refactored reader/writer sources, 29 generated MIDI files matched byte-for-byte with `SWIFT_DETERMINISTIC_HASHING=1` (5 Melograph exports and 24 Glyphone configurations across Cluster/Stream/Dyad, performance on/off, chunked/single tracks and feed on/off). The refactored Glyphone codec passed 48 uncompressed payload/CRC round trips and 24 truncated-file checks; Melograph passed tempo-map, running-status, SMPTE and truncated-track checks. The temporary harness replaced unavailable Apple compression APIs with guards permitting only uncompressed data, stubbed security-scoped URL access, and excluded the reliability probe display panel. None of those changes are shipped. Native macOS compilation, playback and Apple compression tests still need to run via the normal build script. The Swift source count (excluding tests) decreased from 14,143 to 14,111.

For 1.0.2, eight portable core tests passed on Swift 6.2.1 Linux, including new instrument-menu coverage, keyboard-range and piano-roll viewport tests. SwiftUI-specific sources were syntax checked, not type-checked or run against the macOS SDK. The native build and UI interactions require verification on macOS. In the initial integration, all Swift files were syntax parsed, and the package manifest and build script checked. The five shared core tests passed in a portable Swift 6.2.1 Linux test package, as did the existing Melograph XOR and scale self-tests (for the Linux test copy only, the AVFoundation-specific audio-buffer adapter was removed from ThereminOscillator; the oscillator math and all self-test assertions were retained). The shipped macOS sources retain the original adapter. macOS-specific compilation, playback, transcription, Glyphone compression/round trips and native window interaction still require validation on macOS; the build script runs the original self-tests there.

### 1.0.4 XOR export

Load both sources, choose Interference or With Sources, then use Export MIDI or Command-S. The save panel attaches to the active window; long source names are shortened in the proposed filename. The header reports a successful save and write failures show an alert. The MIDI writer and XOR calculation are unchanged.
Portable XOR self-tests passed, including both export modes, overwrites, long Unicode filenames, failure propagation and silent output. The AppKit save dialog still requires native macOS verification.
