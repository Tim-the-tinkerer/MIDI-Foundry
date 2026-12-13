# Glyphone

A native macOS app that **encodes text as Standard MIDI**. Type or paste, hear it through the system General MIDI synth, export a `.mid` that any player can open — and decode it back to the original bytes.

The encoding is lossless. MIDI is the container; the notes *are* the data.

Optional **Performance** layer (off by default): bass, pad, drums from byte classes, pan and instrument changes, phrase markers, and dynamics. It is a separate MIDI track. Channel 0 data notes are untouched and still decode without it.

## Features

- **Three lossless schemes** plus **Auto** (picks the smallest MIDI by estimated note events)
  - **Cluster** — eight simultaneous pitches, one per bit (a piano-roll analogue of 8-channel paper tape)
  - **Stream** — two sequential scale notes per byte (high nibble, then low)
  - **Dyad** — two stacked notes per byte on a 32-pitch palette
- **Scales** — chromatic, major, minor, pentatonic, blues, whole tone
- Live piano roll and clickable keyboard
- Play / pause / stop / loop / tempo / reverb via the macOS DLS synth
- Export and open Standard MIDI (`.mid`)
- Encode any file as MIDI and restore the original
- Drag-and-drop `.mid`, `.txt`, files, or a **folder** of files (packed as one archive MIDI)
- **Salvage** recovers text or files from damaged, truncated, or DAW-re-exported MIDI that lost its Glyphone header
- CRC-32 integrity check stored in the file header
- Optional Cluster **feed pulse** (off by default). When off it is omitted from the MIDI; decode uses the header byte count
- Wire payload over **512 KB** (single) or **1024 KB** (multipart) exports as **volume files** (`Archive.glyph-001.mid`, `Archive.glyph-002.mid`, …) instead of one truncated MIDI. Compression is tried on the full source first, so a large but compressible document still encodes as a single file. Decode accepts the set, verifies each part, and names any missing volume.
- Optional **Performance** track (off by default): accompaniment, percussion, pan, phrase markers — not required for decode
- Optional **compression** (Off / Auto / LZFSE / Zlib / LZ4 / LZMA) before the bytes become notes. **Auto is the default** — compressible text and folders make much smaller `.mid` files. **Performance** and Cluster **Feed pulse** stay off unless you turn them on.
- Optional **multipart tracks**: one MIDI file, each payload chunk on its own track

## Build & run

```bash
./build-app.sh
```

Creates and opens `Glyphone.app`. Use `--no-launch` to build only.

```bash
swift build -c release   # binary only → .build/release/Glyphone
.build/release/Glyphone --self-test
```

Requires macOS 13+, Xcode command-line tools.

## Usage

1. Launch Glyphone — a sample phrase is already encoded.
2. Type. The piano roll updates as you go.
3. Press **Play** (or ⌘↩). Space play/pauses from the Controls menu.
4. **Export MIDI…** writes a `.mid`. Suggested names look like `Hello-MIDI-cluster-pentatonic-C3-16th-acoustic-grand-piano-silentfeed.mid` so scheme, scale, root, and options are visible in the Finder.
5. **Decode** (or drop a `.mid`, or several `.glyph-NNN.mid` volumes) recovers the original text or file. CRC is checked; extra performance tracks are ignored.

Keyboard: **⌘N** new · **⌘O** decode MIDI · **⌘L** salvage MIDI · **⌘E** encode file or folder · **⌘S** export · **⇧⌘S** save decoded text · **⌘↩** play/pause · **⌘.** stop.

### Command line

```bash
Glyphone --encode message.txt message.mid --scheme auto --scale pentatonic --compress auto --chunk 256
Glyphone --encode message.txt message.mid --scheme cluster --unit 64th   # named lengths, or --ticks N for 1...9600 ticks per column
Glyphone --probe                                 # how far notes can move before a byte is lost
Glyphone --probe message.txt --scheme cluster    # same test on a file
Glyphone --encode Photos/ photos.mid --compress auto --chunk 256   # folder → one archive MIDI (or .glyph-NNN.mid volumes if over the wire ceiling)
Glyphone --decode message.mid                 # prints text
Glyphone --decode photo.mid photo.png         # restores a file
Glyphone --decode Archive.glyph-001.mid Archive.glyph-002.mid out.bin
Glyphone --salvage damaged.mid recovered.bin  # headerless / truncated MIDI
```

`--unit` sets the same grid as the Length menu. `--ticks N` sets any column length from 1 to 9600 ticks, including lengths the menu does not name. The bytes do not change. A 32nd file is eight times denser in time than a quarter-note file of the same payload. Decode reads the exact `unit=` count from the header.

**Probe Reliability** (⇧⌘R, or `--probe`) shifts, trims, and quantizes the notes of a written MIDI file until the bytes no longer come back. A clean file still round-trips at 1 tick per column. That length survives no movement at all.

## Encoding

Each scheme maps every payload byte onto pitches from a scale palette that starts at the chosen root. A `GLYPHONE/1` text meta-event in the MIDI file records the scheme, scale, root, note length, instrument, byte count, and CRC-32.

Details: **[FORMAT.md](FORMAT.md)**.

## Tech

SwiftUI + AppKit shell. MIDI is written and parsed locally (SMF format 1). Playback uses the macOS DLS General MIDI synth via `AVAudioEngine`. SwiftPM package; same layout as PaperTape / Pianola.
