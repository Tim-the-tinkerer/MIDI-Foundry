import XCTest
import Foundation
import MusicCore
import MIDICore
import MusicUI
import AudioCore

final class CoreTests: XCTestCase {
    func testPlaybackClock() {
        var clock = PlaybackClock()
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        XCTAssertNil(clock.position(at: start))
        clock.time = 4
        clock.anchor = start
        XCTAssertEqual(clock.position(at: start.addingTimeInterval(2)), 6)
        XCTAssertEqual(clock.position(at: start.addingTimeInterval(2), rate: 0.25), 4.5)
        XCTAssertEqual(clock.position(at: start.addingTimeInterval(2), rate: 2), 8)
        clock.time = 12
        clock.anchor = start.addingTimeInterval(2)
        XCTAssertEqual(clock.position(at: start.addingTimeInterval(3)), 13)
        clock.anchor = nil
        XCTAssertNil(clock.position(at: start))
    }
    func testPlaybackLevelsMatchLegacy() {
        let volumes = [-1.0, 0, 0.0009, 0.001, 0.0011, 0.85, 1, 2] + (0...1000).map { Double($0) / 1000 }
        for volume in volumes {
            let level = PlaybackLevel(volume)
            let amp = Float(max(0, min(1, volume)))
            XCTAssertEqual(level.gain, amp * amp)
            XCTAssertEqual(level.controller, UInt32((amp * 127).rounded()))
            let precise = max(0, min(1, volume))
            for velocity in UInt8(0)...127 {
                let expected: UInt32 = precise <= 0.001 ? 0 : UInt32(max(1, min(127, (Double(velocity) * precise).rounded())))
                XCTAssertEqual(level.scaledVelocity(velocity), expected)
            }
        }
    }
    func testSynthMessageEncoding() {
        for channel in UInt8(0)...15 {
            for pitch in UInt8(0)...127 {
                let on = SynthMessage.noteOn(channel, pitch, 96)
                XCTAssertEqual([on.status, on.data1, on.data2], [UInt32(0x90 | channel), UInt32(pitch), 96])
                let off = SynthMessage.noteOff(channel, pitch)
                XCTAssertEqual([off.status, off.data1, off.data2], [UInt32(0x80 | channel), UInt32(pitch), 0])
                let program = SynthMessage.program(channel, pitch)
                XCTAssertEqual([program.status, program.data1, program.data2], [UInt32(0xC0 | channel), UInt32(pitch), 0])
            }
            for controller in [UInt8(0), 7, 10, 11, 32, 120, 123] {
                let cc = SynthMessage.control(channel, controller, 127)
                XCTAssertEqual([cc.status, cc.data1, cc.data2], [UInt32(0xB0 | channel), UInt32(controller), 127])
            }
        }
    }
    func testPlaybackTickerReplacement() async {
        await MainActor.run {
            let ticker = PlaybackTicker()
            XCTAssertEqual(PlaybackTicker.interval, 1.0 / 120.0)
            let first = Timer(timeInterval: 60, repeats: true) { _ in }
            let second = Timer(timeInterval: 60, repeats: true) { _ in }
            ticker.start(first)
            XCTAssertTrue(first.isValid)
            ticker.start(second)
            XCTAssertFalse(first.isValid)
            XCTAssertTrue(second.isValid)
            ticker.stop()
            XCTAssertFalse(second.isValid)
            ticker.stop()
        }
    }
    func testScales() {
        XCTAssertEqual(PitchScale.allCases.count, 6)
        XCTAssertEqual(PitchScale.major.pitchClasses(root: 0), Set([0, 2, 4, 5, 7, 9, 11]))
        XCTAssertEqual(PitchScale.major.snap(61, root: 0), 60)
        XCTAssertEqual(PitchScale.pentatonic.palette(root: 60, count: 8), [60, 62, 64, 67, 69, 72, 74, 76])
        for scale in PitchScale.allCases {
            for root in 0...127 {
                let palette = scale.palette(root: root, count: 16)
                XCTAssertEqual(palette.count, 16)
                XCTAssertEqual(Set(palette).count, 16)
            }
        }
    }
    func testNoteNames() {
        for pitch in UInt8(0)...UInt8(127) { XCTAssertEqual(NoteNames.parse(NoteNames.name(pitch)), Int(pitch)) }
        XCTAssertEqual(NoteNames.parse("Db4"), 61)
        XCTAssertEqual(NoteNames.name(60), "C4")
    }
    func testCatalog() {
        XCTAssertEqual(GMInstrumentCatalog.names.count, 128)
        XCTAssertEqual(GMInstrumentCatalog.name(for: 0), "Acoustic Grand Piano")
        XCTAssertEqual(GMInstrumentCatalog.name(for: 127), "Gunshot")
    }
    func testWireFormat() {
        XCTAssertEqual(MIDIBytes.vlq(0), [0]); XCTAssertEqual(MIDIBytes.vlq(127), [127])
        XCTAssertEqual(MIDIBytes.vlq(128), [0x81, 0]); XCTAssertEqual(MIDIBytes.vlq(0x0fffffff), [0xff, 0xff, 0xff, 0x7f])
        XCTAssertEqual(MIDIBytes.readU16(MIDIBytes.u16(0xfefe), at: 0), 0xfefe)
        XCTAssertEqual(MIDIBytes.readU32(MIDIBytes.u32(0x89abcdef), at: 0), 0x89abcdef)
        XCTAssertNil(MIDIBytes.readU32(Data([1, 2, 3]), at: 0)); XCTAssertNil(MIDIBytes.readU16(Data([1, 2]), at: -1))
    }
    func testMIDIFileFraming() {
        var data = MIDIFile.header(format: 1, trackCount: 1, division: 480)
        MIDIFile.appendTrack([UInt8(0), 0xFF, 0x2F, 0], to: &data)
        XCTAssertEqual(Array(data), [77,84,104,100,0,0,0,6,0,1,0,1,1,224,77,84,114,107,0,0,0,4,0,255,47,0])
        XCTAssertEqual(MIDIFile.meta(1, Array(repeating: 65, count: 128)).prefix(4), [255,1,129,0])
        XCTAssertEqual(MIDIFile.tempoValue(MIDIFile.tempoPayload(500_000)), 500_000)
    }
    func testMIDIWriterStatusAndOrder() {
        let events = [MIDITimedEvent(tick: 128, order: 2, bytes: [0x90, 62, 100]),
                      MIDITimedEvent(tick: 0, order: 1, bytes: [0x90, 60, 100]),
                      MIDITimedEvent(tick: 128, order: 1, bytes: [0x90, 60, 0])]
        var explicit = MIDITrackWriter(encoding: .explicit)
        explicit.emitSorted(events); explicit.endTrack()
        XCTAssertEqual(explicit.bytes, [0,0x90,60,100,0x81,0,0x90,60,0,0,0x90,62,100,0,0xFF,0x2F,0])
        var running = MIDITrackWriter(encoding: .running)
        running.emitSorted(events)
        running.emit(128, MIDIFile.meta(1, [65]))
        running.noteOff(129, channel: 0, pitch: 62)
        running.endTrack()
        XCTAssertEqual(running.bytes, [0,0x90,60,100,0x81,0,60,0,0,62,100,0,0xFF,1,1,65,1,0x90,62,0,0,0xFF,0x2F,0])
    }
    func testMIDIReaderBoundsAndPolicies() {
        var strict = MIDIByteCursor(data: Data([0x81,0x80,0x80,0x80,0,0xAA]))
        XCTAssertEqual(strict.vlq(.melograph), 0x10000000)
        XCTAssertEqual(strict.u8(), 0xAA)
        XCTAssertNil(strict.u8())
        var recovery = MIDIByteCursor(data: strict.data)
        XCTAssertEqual(recovery.vlq(.glyphoneRecovery), 0x200000)
        XCTAssertEqual(recovery.offset, 4)
        var cut = MIDIByteCursor(data: Data([0x81,0x02,0xAA]))
        cut.end = 1
        XCTAssertNil(cut.vlq(.melograph)); XCTAssertEqual(cut.offset, 1)
        XCTAssertEqual(cut.bytes(99), [])
        cut.end = 3
        XCTAssertEqual(cut.bytes(99), [2,0xAA])
        var bad = MIDIByteCursor(data: Data(repeating: 0x80, count: 5))
        XCTAssertNil(bad.vlq(.melograph)); XCTAssertEqual(bad.offset, 5)
    }
    func testKeyboard() {
        XCTAssertEqual(KeyboardGeometry.whitePitches(in: 60...72), [60, 62, 64, 65, 67, 69, 71, 72])
        XCTAssertEqual(KeyboardGeometry.blackPitches(in: 60...72), [61, 63, 66, 68, 70])
        XCTAssertEqual(KeyboardGeometry.whitesBefore(66, in: [60, 62, 64, 65, 67]), 4)
    }
    func testInstrumentMenuCoverage() {
        let programs = GMInstrumentCatalog.favorites + GMInstrumentCatalog.families.flatMap(\.menuPrograms)
        XCTAssertEqual(programs.count, 128)
        XCTAssertEqual(Set(programs), Set((0...127).map(UInt8.init)))
        XCTAssertEqual(GMInstrumentCatalog.families.count, 16)
        XCTAssertEqual(GMInstrumentCatalog.families.first(where: { $0.name == "Pad" })?.menuPrograms, Array(UInt8(88)...UInt8(95)))
    }
    func testKeyboardDisplayRange() {
        XCTAssertEqual(KeyboardGeometry.displayRange(low: 60, high: 72, bounds: 21...108, padding: 2, minimumSpan: 16), 57...74)
        XCTAssertEqual(KeyboardGeometry.displayRange(low: 61, high: 63, bounds: 0...127), 60...64)
        XCTAssertEqual(KeyboardGeometry.displayRange(low: 127, high: 127, bounds: 21...108, padding: 2, minimumSpan: 16), 91...108)
        XCTAssertEqual(KeyboardGeometry.displayRange(low: 0, high: 0, bounds: 0...127), 0...0)
    }
    func testPianoRollGeometry() {
        let size = CGSize(width: 1040, height: 208)
        let roll = PianoRollGeometry(size: size, pitchMin: 60, pitchMax: 72, bounds: 21...108,
                        padding: 2, minimumSpan: 12, duration: 60, currentTime: 30,
                        minimumDuration: 0.01, fullWindowLimit: 24, scrollingWindow: 16, lookBehind: 0.25)
        XCTAssertEqual(roll.windowStart, 26)
        XCTAssertEqual(roll.window, 16)
        XCTAssertEqual(roll.pitchCount, 17)
        XCTAssertEqual(roll.x(at: 34, width: size.width), 540, accuracy: 0.0001)
        XCTAssertEqual(roll.time(at: 540, width: size.width), 34, accuracy: 0.0001)
        let rect = roll.noteRect(pitch: 60, start: 30, end: 31, width: size.width, inset: 1, minimumWidth: 3)
        XCTAssertEqual(rect?.width ?? 0, 62.5, accuracy: 0.0001)
        XCTAssertNil(roll.noteRect(pitch: 10, start: 30, end: 31, width: size.width, inset: 1))
        XCTAssertNil(roll.noteRect(pitch: 60, start: 1, end: 2, width: size.width, inset: 1))
        let short = PianoRollGeometry(size: size, pitchMin: 127, pitchMax: 127, bounds: 0...127,
                        padding: 1, minimumSpan: 8, duration: 0.1, currentTime: 0,
                        minimumDuration: 0.25, fullWindowLimit: 12, scrollingWindow: 10, lookBehind: 0.2)
        XCTAssertEqual(short.pitchCount, 9)
        XCTAssertEqual(short.window, 0.25)
        XCTAssertEqual(short.time(at: 1040, width: size.width), 0.1, accuracy: 0.0001)
    }
}
