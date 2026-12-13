import MusicCore

extension PitchScale {
    func applied(to notes: [NoteEvent], root: Int) -> [NoteEvent] {
        guard self != .chromatic else { return notes }
        return notes.map { note in
            var next = note
            next.pitch = snap(note.pitch, root: root)
            return next
        }
    }
}
