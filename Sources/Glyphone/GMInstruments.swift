import MusicCore
import Foundation

enum GMInstruments {
    static let names = GMInstrumentCatalog.names

    static let favorites: [UInt8] = [0, 4, 6, 10, 11, 12, 19, 24, 40, 46, 48, 52, 68, 73, 79, 88, 108]

    static func name(for program: UInt8) -> String {
        return GMInstrumentCatalog.name(for: program)
    }

    static func shortName(for program: UInt8) -> String {
        GMInstrumentCatalog.shortName(name(for: program))
    }
}
