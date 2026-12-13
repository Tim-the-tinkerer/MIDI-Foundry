# Glyphone MIDI format

Glyphone writes **Standard MIDI Files** (SMF format 1) that any General MIDI player can play. Decode requires the `GLYPHONE/1` header; the sounding notes are the payload.

## File layout

```
MThd  format=1  tracks=2+  division=480
MTrk  conductor     — track name, text header, tempo, 4/4, markers, end
MTrk  data 1…N      — one track (default) or one per wire chunk (multipart)
MTrk  performance   — optional bass / pad / drums
```

Ticks per quarter note are **480**. Default column length is a **16th note** (120 ticks). Tempo is a MIDI set-tempo meta-event and does not affect decode.

`unit=` is a tick count. Named lengths use the table below. Any other positive count is stored and decoded exactly. Older files use 60, 120, 240, or 480.

| Length | Ticks |
|--------|------:|
| 128th | 15 |
| 64th | 30 |
| 32nd | 60 |
| 16th triplet | 80 |
| 16th | 120 |
| 8th triplet | 160 |
| Dotted 16th | 180 |
| 8th | 240 |
| Dotted 8th | 360 |
| Quarter | 480 |
| Dotted quarter | 720 |
| Half | 960 |
| Whole | 1920 |

Data tracks use **running status**. Note-off is written as note-on velocity 0 so a single `9x` status can cover a run of events. Cluster feed pulses are omitted when `feed=mute` (the default; decode uses `bytes=`). Compress **Auto** is the default: the wire payload is the compressed form when it actually shrinks.

## Header

A MIDI **Text** event (`FF 01`) at tick 0 of the conductor track:

```
GLYPHONE/1;scheme=cluster;scale=pentatonic;root=48;unit=120;program=0;bytes=42;crc=a1b2c3d4;kind=text;feed=audible
```

| Field | Meaning |
|-------|---------|
| `scheme` | `cluster` · `stream` · `dyad` (never `auto` — Auto is resolved at encode) |
| `scale` | `chromatic` · `major` · `minor` · `pentatonic` · `blues` · `wholeTone` |
| `root` | MIDI note 0–127; start of the pitch palette |
| `unit` | ticks per column (or per nibble, in stream). Named lengths use 15, 30, 60, 80, 120, 160, 180, 240, 360, 480, 720, 960, or 1920. Any other positive count is kept exactly |
| `program` | General MIDI program 0–127 |
| `bytes` | length of the **wire** payload on the notes (after compression, if any) |
| `crc` | CRC-32 (ISO 3309 / PNG / ZIP) of the **original uncompressed** payload |
| `comp` | `lzfse` · `zlib` · `lz4` · `lzma` — omitted or absent means raw |
| `raw` | uncompressed byte count; present when `comp` is set |
| `kind` | `text` · `file` · `archive` (packed folder) |
| `name` | original filename when `kind=file` (percent-encoded) |
| `feed` | cluster only: `audible` or `mute`. New files default to `mute`. If the field is omitted (older files), treat as `audible` |
| `perf` | `1` = performance track present; `off` or omitted = data only |
| `multi` | wire bytes per data track; omitted = one data track |
| `parts` | number of data tracks when `multi` is set |
| `truncated` | `1` when this file holds a prefix, not the whole original (older files; new overflow uses volumes) |
| `source` | original byte count when `truncated=1` |
| `fileid` | volume set id: CRC-32 hex of the **complete original** (present when this MIDI is one of several files) |
| `part` | 1-based volume index |
| `vols` | total volumes in the set (`parts=` is accepted as an alias when `fileid` is set and `multi` is not) |
| `offset` | byte offset of this volume into the complete original |
| `totalsize` | complete original size |
| `partcrc` | CRC-32 of this volume’s uncompressed chunk (same value as `crc=`) |
| `fullcrc` | CRC-32 of the complete original |

The same line is also the source of truth if a DAW preserves text meta-events. Track name is `Glyphone`.

## Palettes

A palette is `count` **unique** MIDI pitches built by walking the scale intervals from `root`, then downward if the range runs out, then filling chromatically.

| Scale | Intervals (semitones) | Cluster (8) | Stream (16) | Dyad (32) |
|-------|------------------------|-------------|-------------|-----------|
| chromatic | 1 | 8 semitones | 16 semitones | 32 semitones |
| major | 2 2 1 2 2 2 1 | ~1 octave | ~2 octaves | ~4.5 octaves |
| minor | 2 1 2 2 1 2 2 | ~1 octave | ~2 octaves | ~4.5 octaves |
| pentatonic | 2 2 3 2 3 | ~1.5 octaves | ~3 octaves | ~6 octaves |
| blues | 3 2 1 1 3 2 | ~1.5 octaves | ~3 octaves | ~6 octaves |
| wholeTone | 2 | ~1.3 octaves | ~2.5 octaves | 4 octaves |

Default root is **C3 (48)** so a 32-pitch dyad palette stays on a piano keyboard.

## Schemes

### Cluster

One column per byte, duration `unit`.

- Channel 0: for each bit `i` in 0…7 (LSB = lowest palette pitch), play `palette[i]` if the bit is set. Pitches that stay on from one column to the next are **held** (no retrigger). Decode treats a note as covering every column whose midpoint lies in `[start, end)`.
- Channel 15: a short **feed** pulse (`palette[0] − 12`) every column so empty bytes (`0x00`) still mark time.

`feed=audible` writes a channel-15 click (volume 64, velocity 32). `feed=mute` (the current default) omits the pulse from the MIDI; decode uses `bytes=` for column count. Older files that omit `feed` are treated as audible. Decode ignores channel 15 in all cases.

Sounds like changing clusters. The piano roll looks like punched tape.

### Stream

Two successive notes per byte, each duration `unit`.

- Note 1: `palette16[high nibble]`
- Note 2: `palette16[low nibble]`

Most melody-like lossless mode. `0x00` is two copies of the root pitch.

### Dyad

One column per byte, two simultaneous notes.

- Lower voice: `palette32[high nibble]`
- Upper voice: `palette32[16 + low nibble]`

The two banks never share a pitch, so identical nibbles still produce a two-note chord.

## Decode

1. Parse SMF; find a text/marker/track-name event starting with `GLYPHONE/1`.
2. Collect channel-0 notes (ignore channel 15).
3. For each payload index `i`, look at notes sounding at the midpoint of that column (cluster/dyad) or of each nibble slot (stream).
4. Map sounding pitches back through the palette to bits or nibbles.
5. Compare CRC-32 (`crc=` / `partcrc=`). A mismatch is reported; the bytes are still returned.
6. If `fileid` / `vols` mark a volume set, accept every part, verify, sort by `part` (then `offset`), concatenate, and check `fullcrc`. Report missing `part` numbers instead of silently prefixing.

## Volumes

A volume is a complete Glyphone MIDI whose payload is one chunk of a larger original. Compression is per volume, so a missing file can be named without needing the rest of a compressed stream. Suggested names are `{stem}.glyph-{nnn}.mid` with at least three digits (`Archive.glyph-001.mid`). Choosing `Archive.mid` or `Archive.glyph-001.mid` in the save panel both write the set next to that stem.

## Channels

| Channel | Role |
|---------|------|
| 0 | Data notes (the payload — never altered by the performance layer) |
| 1 | Performance bass (ignored on decode) |
| 2 | Performance pad (ignored on decode) |
| 9 | Performance percussion / accents (GM drum map, ignored on decode) |
| 15 | Cluster feed pulse when `feed=audible` (ignored on decode). Omitted from the file when `feed=mute`. |

When `perf=1`, Glyphone writes a **third track** (“performance”) plus conductor **marker** events (`FF 06`) at newlines (`line`), sentences (`phrase`), 64-byte blocks (`block`), and 256-byte / blank-line sections (`section`). Pan (CC10) and expression (CC11) ride the bass/pad; bass program cycles every 256 bytes. None of this is required to recover the payload.

When `perf=off` (or the field is omitted), only the conductor and data tracks are written.

## Limits

The **wire** payload (after optional compression) is at most **512,000 bytes** for a single data track, or **1,024,000 bytes** when **multipart tracks** are on. Compression is attempted on the **complete** source first. If the compressed form fits the ceiling, the whole original is stored as one MIDI — even when the uncompressed file is larger than 512/1024 KB.

If the compressed representation still exceeds the limit, Glyphone splits the **original** into volume-sized chunks (the same 512,000 / 1,024,000 byte ceiling) and writes one MIDI per chunk:

```
Archive.glyph-001.mid
Archive.glyph-002.mid
Archive.glyph-003.mid
```

Each volume is compressed independently and carries `fileid`, `part`, `vols`, `offset`, `totalsize`, `partcrc`, and `fullcrc`. `vols=` is the volume count; `parts=` remains the data-track count when `multi=` is set. Decode accepts the set, verifies each part CRC, sorts by `part` / `offset`, concatenates, and checks `fullcrc`. Missing volumes are reported by number (`Missing Glyphone volumes 2, 5 of 6`). Older files may still use `truncated=1` for a prefix; CRC-32 then covers only the bytes that were encoded.

Live preview encodes the first volume so the UI stays responsive; **Export MIDI** writes the full set.

## Compression

Optional. Applied to the original bytes **before** they become notes, so a compressible source makes a shorter MIDI file.

```
original bytes → [compress] → wire bytes → notes
notes → wire bytes → [decompress] → original bytes
```

`Compress: Auto` trials LZFSE, zlib, LZ4, and LZMA and keeps the smallest result that actually shrinks (any 1-byte saving under 1 KiB; ≥16 bytes and ≥5% for larger inputs). If nothing wins, the file is stored raw (`comp` omitted). Forced codecs that expand the payload are skipped.

Decode ignores compression on the data path except to reverse it. Channel 0 still carries the wire bytes.

## Multipart tracks

Optional. One Standard MIDI file; the **wire** payload is sliced into chunks (64–4096 bytes). Each slice is a separate data track named `Glyphone data k/N`. Notes keep **global ticks** (chunk 2 continues the timeline; they do not overlay at tick 0). Decode merges channel-0 notes from every data track in tick order, so the payload is unchanged.

A DAW can mute or solo a chunk without splitting the file. The conductor and optional performance tracks are not sliced.

## Folder archives

Dropping a folder (or several files) packs them into a **GPAR** payload (`kind=archive`) and encodes that as one MIDI. The paper preview shows each file’s contents (UTF-8 text, or a hex dump if the file is binary), not a name listing. Hidden items and `node_modules` / `.git` / `.build` are skipped; `.app` bundles are included. Decode → **Extract Folder…** writes the tree next to a folder you choose.

Binary layout (big-endian):

```
GPAR  version=1  nameLen  rootName  fileCount
  pathLen  relativePath  size  bytes
  …
```

Relative paths cannot contain `..` or start with `/`.

## Timing margin

Decode keeps a channel-0 note when the column midpoint `column * unit + unit / 2` lies inside the note, start included and end excluded. A note that fills one column survives a late move of `unit / 2` ticks and an early move of `unit - unit / 2 - 1` ticks. Those two counts match when the length is odd, and the early move is one tick shorter when the length is even. A 1-tick column has no slack: any shift, or cutting that single tick, loses the byte. `--probe` measures this on a written MIDI file. Compression does not widen the margin: the first wrong wire byte fails the CRC.

## Salvage

If the `GLYPHONE/1` header is missing (DAW re-export, a stripped conductor track) or the file is truncated, **Salvage** infers scheme, scale, root, and unit from channel-0 notes, quantizes timing, and reconstructs the wire payload. Empty columns and leading silence are skipped when that yields a better recovery. CRC cannot be verified without the header; Copy to Encode writes a complete Glyphone MIDI from the recovered bytes.

## Example

Text `Hi` (bytes `48 69`) · cluster · chromatic · root 60 · unit 120:

```
column 0  0x48 = 01001000  → pitches 60+3 and 60+6
column 1  0x69 = 01101001  → pitches 60+0, 60+3, 60+5, 60+6
+ feed on channel 15 each column
```
