# Changelog

## 1.0.6 — Shared file handling

- Add `AppCore` as the fifth shared Swift package library. Centralize native open/save panel configuration, extension and directory checks, scoped synchronous reads and export-stem cleanup.
- Keep the original dialog presentation policies, file filters, Glyphone archive and volume naming, XOR atomic export and errors, and long-lived audio/folder security scopes.
- Keep the audio, MIDI processing and shared music UI implementations unchanged.
- All 18 portable core tests and the portable XOR self-test passed. Native AppKit dialogs and macOS security-scope behavior still require macOS validation. Source count: 14,272 to 14,288 Swift lines (excluding tests).

## 1.0.5 — Shared audio playback infrastructure

- Expanded AudioCore with `PlaybackAudioGraph`, `PlaybackClock`, `PlaybackLevel`, `SynthMessage` and `PlaybackTicker`. Both playback engines now use the shared DLS output, effect chain, timing math, volume conversion and timer lifecycle.
- Keep separate audio-engine instances, workspace note schedulers, program selection policies and transport semantics. Preserve Melograph’s dry Theremin routing, multivoice audition and overlapping-pitch handling, plus Glyphone’s muted feed channel, performance controllers, velocity scaling, reverb toggle and deferred note-offs.
- Preserve the native audio initialization/connect order and original 120 Hz timer callbacks; Glyphone continues its 24 Hz UI publishing cadence.
- Added four core tests for clock timing, legacy gain/velocity equivalence, channel-message encoding and timer replacement. All 15 portable tests passed; native audio graph and playback require macOS testing.
- No changes to MIDI I/O, XOR export, file formats, UI or transcription. Source count: 14,194 to 14,272 Swift lines (excluding tests); the shared abstractions add 78 net lines.

## 1.0.4 — MIDI XOR export fix

- Attach the XOR save panel to the active window; use a modal fallback if no suitable window is available.
- Capture the selected export mode, instrument, sources and mix before opening the dialog; prevent duplicate exports and report success or failure.
- Limit suggested filenames by UTF-8 byte length, sanitize invalid characters, and write atomically.
- Use the native File menu as the sole Command-S shortcut; keep the Export MIDI button visible.
- Preserve MIDI encoding, XOR calculation, playback and other workspaces.
- Added disk export regressions for both modes, overwrite, long Unicode filenames, write errors and silent output. Portable XOR self-test passed (excluding Apple audio rendering); native save dialog requires macOS verification.

## 1.0.3 — Shared MIDI processing

- Expanded MIDICore with bounded byte reading, explicit legacy/recovery VLQ policies, shared SMF framing, event ordering, track writing and tempo metadata.
- Melograph and Glyphone share serialization while preserving their explicit-status and running-status output, respectively, and their distinct end-of-track timing.
- Retained separate musical timing/note-pairing and recovery policies; no change to Glyphone mapping, compression, CRC, salvage logic or MIDI XOR.
- Added three core regression tests. Portable validation: 11 core tests, 29 byte-identical baseline fixtures (with deterministic Swift hashing), 48 uncompressed Glyphone CRC round trips, 24 truncated-file checks and Melograph tempo-map, running-status, SMPTE and strict truncation checks.
- UI, native window, playback and transcription resources unchanged. Native macOS build and compression tests remain to be run.

## 1.0.2 — Shared interface

- Shared `PianoKeyboard` renderer and note-preview gesture handling across all workspaces; preserve workspace scale/palette styling.
- Centralized General MIDI favorites and instrument families; both instrument menus now use the same grouped picker. Theremin remains exclusive to Melograph and MIDI XOR.
- Shared labeled controls and play/pause, stop, loop and volume widgets without changing the workspace playback engines.
- Shared piano-roll viewport math, note rectangle geometry, drawing surface, playhead and seeking gestures; keep each workspace’s grid and note-role styling, Melograph editing and XOR ghost notes.
- Clamp visual pitch ranges safely at the keyboard limits and release preview notes when the keyboard disappears or its range changes.
- Added portable regression tests for instrument coverage, keyboard ranges and piano-roll geometry.
- Retained the 1.0.1 native window shell, MIDI processing, audio engines and transcription resources unchanged.

## 1.0.1

- Fixed the startup window layout using explicit native pane frames and autoresizing.
- Disabled SwiftUI fitting-size constraints for embedded workspace hosts.
- Retired the original window-frame autosave key and reject saved frames below the minimum content size.
- No changes to MIDI, encoding, transcription or audio algorithms.

## 1.0.0

- Unified Melograph and Glyphone in a native MIDI Foundry shell.
- Promoted MIDI XOR to a separate top-level workspace.
- Added in-memory transcription and Glyphone preview transfers to XOR Voice A or B.
- Extracted MusicCore, MIDICore, AudioCore and MusicUI library targets.
- Retained the original file formats, transcription resources, CLI options and existing self-tests.
- Added a shared core regression suite and unified build/packaging script.
- Preserved upstream documentation, licensing and notices under Documentation/.
