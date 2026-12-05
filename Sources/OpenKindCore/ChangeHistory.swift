import Foundation

public enum ChangeKind: String, Codable, Sendable {
    case fileType, urlScheme
}

/// Where a change came from. Undoing creates a change of its own.
public enum ChangeSource: String, Codable, Sendable {
    case single, batch, restore, undo
}

/// One write to Launch Services that OpenKind made and verified.
public struct ChangeRecord: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    /// Changes made by one action share a batch, so they can be undone together.
    public let batchID: UUID
    public let date: Date
    public let kind: ChangeKind
    /// The extension or URL scheme the user chose.
    public let key: String
    /// Other listed extensions that share the same system type and changed with it.
    public let aliases: [String]
    public let typeIdentifier: String?
    public let previous: AppReference?
    public let new: AppReference
    public let source: ChangeSource
    public var undoneAt: Date?

    public init(id: UUID = UUID(), batchID: UUID, date: Date = Date(), kind: ChangeKind, key: String,
                aliases: [String] = [], typeIdentifier: String?, previous: AppReference?, new: AppReference,
                source: ChangeSource, undoneAt: Date? = nil) {
        self.id = id
        self.batchID = batchID
        self.date = date
        self.kind = kind
        self.key = key
        self.aliases = aliases
        self.typeIdentifier = typeIdentifier
        self.previous = previous
        self.new = new
        self.source = source
        self.undoneAt = undoneAt
    }

    public var isUndone: Bool { undoneAt != nil }
    public var canUndo: Bool { undoneAt == nil && previous != nil }
}

public struct ChangeBatch: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let records: [ChangeRecord]

    public init(id: UUID, records: [ChangeRecord]) {
        self.id = id
        self.records = records
    }

    public var date: Date { records.first?.date ?? .distantPast }
    public var source: ChangeSource { records.first?.source ?? .single }
    public var undoable: [ChangeRecord] { records.filter(\.canUndo) }
}

/// Newest first. Within a batch, the last write comes first, which is also
/// the order in which a batch is undone.
public struct ChangeHistory: Codable, Sendable, Equatable {
    public static let limit = 1000
    public private(set) var records: [ChangeRecord]

    public init(records: [ChangeRecord] = []) {
        self.records = records
    }

    /// `applied` is in the order the writes happened.
    public mutating func record(_ applied: [ChangeRecord], limit: Int = ChangeHistory.limit) {
        guard !applied.isEmpty else { return }
        records.insert(contentsOf: applied.reversed(), at: 0)
        if records.count > limit { records.removeLast(records.count - limit) }
    }

    public mutating func markUndone(_ id: UUID, at date: Date = Date()) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].undoneAt = date
    }

    public mutating func removeAll() {
        records.removeAll()
    }

    public var batches: [ChangeBatch] {
        var result: [ChangeBatch] = []
        var current: [ChangeRecord] = []
        for record in records {
            if let first = current.first, first.batchID != record.batchID {
                result.append(ChangeBatch(id: first.batchID, records: current))
                current.removeAll()
            }
            current.append(record)
        }
        if let first = current.first { result.append(ChangeBatch(id: first.batchID, records: current)) }
        return result
    }

    /// The most recent batch that still has something to undo.
    public var latestUndoableBatch: ChangeBatch? {
        batches.first { !$0.undoable.isEmpty }
    }
}

public enum UndoDecision: Equatable, Sendable {
    case ready
    case alreadyUndone
    /// macOS cannot clear a default, so a change from "none" cannot be reverted.
    case noPrevious
    /// Something else changed the default after OpenKind did.
    case changedSince
    case previousMissing
}

public enum UndoPlanner {
    public static func decide(_ record: ChangeRecord, currentPath: String?, previousResolvedPath: String?) -> UndoDecision {
        if record.isUndone { return .alreadyUndone }
        guard record.previous != nil else { return .noPrevious }
        guard AppReference.samePath(currentPath, record.new.path) else { return .changedSince }
        guard previousResolvedPath != nil else { return .previousMissing }
        return .ready
    }
}

/// Reads and writes the history as JSON. A damaged file is set aside rather
/// than overwritten, so the user can still recover it.
public enum HistoryFile {
    public static func load(from url: URL) -> ChangeHistory {
        guard let data = try? Data(contentsOf: url) else { return ChangeHistory() }
        do {
            return try decoder.decode(ChangeHistory.self, from: data)
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            let aside = url.deletingPathExtension().appendingPathExtension("damaged-\(stamp).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            return ChangeHistory()
        }
    }

    public static func save(_ history: ChangeHistory, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(history).write(to: url, options: .atomic)
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
