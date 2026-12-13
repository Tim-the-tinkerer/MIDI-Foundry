import SwiftUI

enum Theme {
    static let gold = Color(red: 0.90, green: 0.72, blue: 0.32)
    static let goldSoft = Color(red: 0.90, green: 0.72, blue: 0.32).opacity(0.14)
    static let note = Color(red: 0.72, green: 0.58, blue: 0.92)
    static let ink = Color(red: 0.10, green: 0.11, blue: 0.16)
    static let roll = Color(red: 0.13, green: 0.14, blue: 0.20)
    static let paper = Color(red: 0.97, green: 0.96, blue: 0.92)
    static let card = Color(nsColor: .controlBackgroundColor)
    static let marble = Color(nsColor: .windowBackgroundColor)
    static let accent = gold
}
