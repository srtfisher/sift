import Foundation

/// A meeting Sift moved to the Trash.
nonisolated struct TrashedMeeting: Codable, Identifiable, Equatable {
    struct Move: Codable, Equatable {
        let from: URL
        let to: URL
    }

    var id = UUID()
    let title: String
    let startedAt: Int64?
    let folder: String
    var trashedAt = Date.now
    /// The notes come first, then any recording and earlier versions.
    let moves: [Move]

    var notes: URL { moves[0].to }

    /// Puts the notes at `destination`, and everything else back where it was.
    func putBack(at destination: URL) throws {
        let files = FileManager.default
        try files.createDirectory(
            at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.moveItem(at: notes, to: destination)
        for move in moves.dropFirst() { try? files.moveItem(at: move.to, to: move.from) }
    }

    func deletePermanently() throws {
        for move in moves.reversed() where FileManager.default.fileExists(atPath: move.to.path) {
            try FileManager.default.removeItem(at: move.to)
        }
    }
}

/// Remembers what Sift moved to the Trash, because macOS doesn't let apps list what is in there.
/// They can still open what they put there themselves.
nonisolated struct TrashLog {
    let file: URL

    /// Newest first, without meetings that have since left the Trash.
    func load() -> [TrashedMeeting] {
        guard let data = try? Data(contentsOf: file),
            let all = try? JSONDecoder().decode([TrashedMeeting].self, from: data)
        else { return [] }
        let files = FileManager.default
        // The Trash of a drive that isn't connected is missing altogether, so those are kept.
        let kept = all.filter {
            !$0.moves.isEmpty
                && (files.fileExists(atPath: $0.notes.path)
                    || !files.fileExists(atPath: $0.notes.deletingLastPathComponent().path))
        }
        if kept != all { try? save(kept) }
        return kept.filter { files.fileExists(atPath: $0.notes.path) }
            .sorted { $0.trashedAt > $1.trashedAt }
    }

    func add(_ meeting: TrashedMeeting) throws {
        let data = try? Data(contentsOf: file)
        let all = data.flatMap { try? JSONDecoder().decode([TrashedMeeting].self, from: $0) } ?? []
        try save(all + [meeting])
    }

    private func save(_ meetings: [TrashedMeeting]) throws {
        try JSONEncoder().encode(meetings).write(to: file, options: .atomic)
    }
}
