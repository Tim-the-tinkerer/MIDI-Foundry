# Changelog

All notable changes to **Glyphone** are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project aims to follow [Semantic Versioning](https://semver.org/).

## [1.12.2] - 2026-11-28

### Fixed

- Playback pairs note-offs with the note that started, so a drum and a data note that share an id no longer cut each other off
- Live performance expression follows the same 16-column steps written into the MIDI file
- A pad at the end of a short song ends with the song
- The palette and keyboard show the pitches of the scheme Auto actually chose
- Probe Reliability on a binary file probes those bytes, not the hex preview
- Multipart track counts use the 64-byte chunk floor the writer already uses

## [1.12.1] - 2026-11-28

### Fixed

- Stream and dyad playback and the piano roll hold a pitch that stays the same, matching the MIDI file. Performance bass does the same
- Scheme Auto counts note events at multipart track boundaries, so it no longer underestimates Stream and Dyad
- Editing a file payload as text uses the original bytes. Export follows that text
- A long document edited in the middle updates the editor. The old compare only checked the ends
- An unsafe path inside a folder archive no longer desynchronizes the files after it. Two dropped files with the same name stay as separate relative paths
- MIDI parsing stays inside each track chunk. System exclusive and system common messages cancel running status
- A tempo below the 24-bit MIDI limit is clamped instead of writing a wrong tempo
- The 64-column performance accent plays. Expression includes the first byte of the file
- Opening a stream or dyad file no longer turns the cluster feed on. Legacy cluster files that omit `feed` still do
- Volume reassembly rejects a declared size larger than the bytes on hand before allocating that buffer
- The reliability probe runs off the main thread. Edge black keys on the keyboard are drawn. Holding a key does not retrigger it

## [1.12.0] - 2026-11-23

### Added

- **Probe Reliability** (Controls menu, ⇧⌘R, and `Glyphone --probe [file]`) writes a MIDI file and reports how many ticks the notes can shift, shrink, or be quantized before a byte is lost
- `--ticks N` encodes a column length of 1...9600 ticks. Counts that are not in the Length menu are stored exactly and decode on that grid

## [1.11.0] - 2026-11-23

### Added

- Length menu and `--unit` accept nine more grids, each a whole number of ticks at 480 per quarter: `128th` (15), `64th` (30), `16th triplet` (80), `8th triplet` (160), `dotted 16th` (180), `dotted 8th` (360), `dotted quarter` (720), `half` (960), and `whole` (1920). The original `32nd`, `16th`, `8th`, and `quarter` files still decode on those exact tick counts.

## [1.10.0] - 2026-11-23

### Added

- CLI `--unit` (alias `--length`) selects the note grid: `32nd`, `16th` (default), `8th`, or `quarter`. The same names the Length menu uses, plus `1/32` and the tick counts `60` / `120` / `240` / `480`. An unknown value fails the encode instead of silently writing 16ths.

## [1.9.0] - 2026-08-31

### Added

- Segmented **Glyphone volumes** when the compressed wire still exceeds the 512 KB (single) / 1024 KB (multipart) ceiling. Export writes `Archive.glyph-001.mid`, `Archive.glyph-002.mid`, … instead of a truncated prefix
- Each volume header carries `fileid`, `part`, `vols`, `offset`, `totalsize`, `partcrc`, and `fullcrc`. Decode accepts the set, verifies, sorts, reconstructs, and names missing parts
- CLI `--encode` writes the volume set next to the chosen name; `--decode` accepts several `.mid` files and assembles them

### Changed

- Live encode previews the first volume of a large source; **Export MIDI** writes the complete set
- Restore of a single volume warns that it is only one chunk of the original

## [1.8.0] - 2026-08-30

### Added

- Scheme **Auto** picks Cluster, Stream, or Dyad by estimated MIDI note-on/off count on the compressed wire (Cluster bit-transitions included)

### Changed

- Stream and Dyad skip redundant retriggers when consecutive pitches stay the same
- Data-track default volume CC omitted; performance expression CC only when it changes

## [1.7.6] - 2026-08-30

### Changed

- **Performance** layer is off by default (smaller MIDI; turn it on when you want accompaniment)

## [1.7.5] - 2026-08-30

### Changed

- Cluster **playback and piano roll** use the same held-note runs as export, so the preview matches the MIDI
- Runs still break at multipart track boundaries, matching the file

## [1.7.4] - 2026-08-30

### Changed

- **Cluster** MIDI holds pitches whose bits stay set instead of retriggering every column, so Cluster files are much closer in size to Stream and Dyad. Decode still reads both old retriggered files and new held notes.

## [1.7.3] - 2026-08-30

### Changed

- Cluster **Feed pulse** is off by default and is not written into the MIDI when off
- Help / About text no longer claims a muted feed stays in the file

## [1.7.2] - 2026-08-30

### Fixed

- Auto compression no longer labels the song **zlib** and then writes **LZMA**. The UI, suggested filename, and `comp=` header now use the same codec
- File / folder encode and Export always include LZMA in Auto; live typing still skips it until a short pause

## [1.7.1] - 2026-08-30

### Changed

- **Compress** defaults to **Auto**, so text and folder archives encode to far fewer notes
- MIDI is written with running status and note-off as velocity 0
- Muted Cluster feed is omitted from the file (decode uses the header byte count)
- Conductor markers keep only `section` / `block`; expression CC is written less often

Turn **Performance** off for roughly half the remaining size. The codec is unchanged.

## [1.7.0] - 2026-08-29

### Added

- **Salvage** mode recovers a payload from MIDI that lost its `GLYPHONE/1` header, was re-exported from a DAW, or is truncated
- Infers scheme, scale, root, and note length from remaining channel-0 notes; skips empty columns and leading silence
- Dropping a headerless `.mid` on Decode automatically switches to Salvage
- CLI `--salvage file.mid [out.bin]`
- File menu **Salvage MIDI…** (⌘L)

## [1.6.3] - 2026-08-29

### Changed

- Folder / multi-file encode preview shows each file’s **contents** (text or hex), not a name listing

## [1.6.2] - 2026-08-29

### Changed

- UI stays responsive on large payloads: playback no longer redraws the whole window at 120 Hz, scheme/tempo changes reuse the compressed bytes, and the text playhead updates in place

## [1.6.1] - 2026-08-29

### Changed

- Payload ceiling is **512 KB** single-track and **1024 KB** multipart (wire bytes after compression)

## [1.6.0] - 2026-08-28

### Added

- Drop a **folder** (or several files) to pack them into one Glyphone archive MIDI (`kind=archive`)
- **Extract Folder…** restores the tree from a decoded archive
- Encode File panel accepts folders and multiple selection
- Hidden / junk paths skipped; `.app` bundles included

## [1.5.2] - 2026-08-28

### Changed

- Size ceiling applies to the **compressed wire** payload. Glyphone compresses the complete source first; prefix mode is used only if that still exceeds 256 KB (single) or 512 KB (multipart)

## [1.5.1] - 2026-08-28

### Changed

- Payload ceiling is **512 KB when Tracks is Multipart**; single-track remains **256 KB**

## [1.5.0] - 2026-08-28

### Added

- **Multipart tracks**: one Standard MIDI file with each wire chunk on its own data track (64 B–4 KiB), shared timeline so Decode still round-trips
- Header `multi=` / `parts=`; export names include `multi256` (etc.)
- CLI `--chunk N`

## [1.4.2] - 2026-08-28

### Fixed

- Text preview scrolls and highlights the playhead for compressed payloads, hex dumps, binary files, Unicode, and Decode view — not only raw UTF-8
- Preview wraps to the pane width so long lines stay reachable by scrolling

## [1.4.1] - 2026-08-28

### Fixed

- Header, option pickers, and transport no longer squeeze labels into fragments; encoding options wrap to two rows and playback vs. file actions sit on separate rows

## [1.4.0] - 2026-08-28

### Added

- Optional **compression** of the payload before it becomes notes: Off, Auto, LZFSE, Zlib, LZ4, LZMA
- Header `comp=` / `raw=`; CRC-32 is of the uncompressed original; Decode decompresses then verifies
- Export names include the codec when compression was used (`…-lzfse.mid`)
- CLI `--compress auto|none|lzfse|zlib|lz4|lzma`

## [1.3.0] - 2026-08-28

### Added

- **Decode** mode: open or drop a Glyphone MIDI, view the recovered text, copy, save `.txt`, restore the original file, and play the sequence
- File menu **Decode MIDI…** (⌘O) and **Save Decoded Text…** (⇧⌘S)
- **Copy to Encode** sends a decoded payload back to the encoder without losing the decode session

## [1.2.2] - 2026-08-28

### Changed

- Export MIDI suggests descriptive names: `{title}-[prefix-]{scheme}-{scale}-{root}-{length}-{instrument}[-perf][-silentfeed].mid`

## [1.2.1] - 2026-08-28

### Fixed

- Playback now fires every recorded note-on and note-off (including same-pitch retriggers at column boundaries) instead of tying held pitches and skipping slots when the UI hitches

## [1.2.0] - 2026-08-28

### Added

- Optional **Performance** layer on a separate MIDI track (channels 1, 2, 9): bass, pad, percussion from byte classes, accents at line/block boundaries, pan and bass-program changes over sections, phrase markers, and expression dynamics
- Header `perf=1` / `perf=off`; decode still uses only channel 0
- Performance checkbox in the encode toolbar (on by default for new files)

## [1.1.1] - 2026-08-28

### Added

- Noted (superseded in 1.2.0) that an accompaniment layer would live on a separate track

## [1.1.0] - 2026-08-28

### Added

- **Feed pulse** checkbox (Cluster): mute channel 15 without removing the pulse from the MIDI (`feed=audible|mute`)
- **Prefix-only** handling for sources over 256 KB: confirmation alert, orange banner, `truncated=1` / `source=` in the header, `prefix` in the suggested filename, restore warning

### Changed

- Playback, piano roll, and MIDI write no longer scan or materialize the full note list — columns are generated on demand (long files stay responsive)
- Decode buckets notes by slot instead of scanning the whole collection per byte

## [1.0.2] - 2026-08-28

### Added

- Playback **follows the text**: the sounding character is highlighted and the editor auto-scrolls to keep it in view

## [1.0.1] - 2026-08-28

### Fixed

- Text in the encode editor is **dark ink on cream paper** in Dark Mode (it was drawing white-on-cream and unreadable)

## [1.0.0] - 2026-08-28

### Added

- Encode text as Standard MIDI (SMF format 1) with a `GLYPHONE/1` header
- Lossless schemes: **Cluster** (bit chords), **Stream** (nibble melody), **Dyad** (interval pairs)
- Scales: chromatic, major, minor, pentatonic, blues, whole tone
- Live piano roll, palette keyboard, byte → note map
- Playback through the macOS DLS General MIDI synth (play/pause/stop/loop/reverb/tempo)
- Export / open `.mid`; encode and restore arbitrary files
- Drag-and-drop; Finder open for MIDI
- CRC-32 integrity of the payload
- CLI: `--encode`, `--decode`, `--self-test`

### Decoder restoration fix
- Fixed **Restore File** writing compressed MIDI wire bytes instead of the recovered original payload.
- Fixed decoded tempo changes re-encoding the compressed wire payload rather than the recovered original data.
