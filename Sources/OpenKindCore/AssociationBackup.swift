import Foundation

/// A snapshot of the user's defaults that can be restored later or on another Mac.
public struct AssociationBackup: Codable, Equatable, Sendable {
    public static let currentFormat = 1

    public struct Entry: Codable, Hashable, Sendable {
        public var key: String
        public var typeIdentifier: String?
        public var app: AppReference

        public init(key: String, typeIdentifier: String?, app: AppReference) {
            self.key = key
            self.typeIdentifier = typeIdentifier
            self.app = app
        }
    }

    public var format: Int
    public var createdAt: Date
    public var appVersion: String
    public var fileTypes: [Entry]
    public var urlSchemes: [Entry]
    public var customExtensions: [String]
    public var customSchemes: [String]

    public init(createdAt: Date = Date(), appVersion: String, fileTypes: [Entry], urlSchemes: [Entry],
                customExtensions: [String], customSchemes: [String]) {
        self.format = Self.currentFormat
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.fileTypes = fileTypes
        self.urlSchemes = urlSchemes
        self.customExtensions = customExtensions
        self.customSchemes = customSchemes
    }

    public func encoded() throws -> Data {
        try HistoryFile.encoder.encode(self)
    }

    /// Rejects files from a newer OpenKind and drops entries with invalid keys
    /// instead of passing them to Launch Services.
    public static func decode(_ data: Data) throws -> AssociationBackup {
        var backup: AssociationBackup
        do {
            backup = try HistoryFile.decoder.decode(AssociationBackup.self, from: data)
        } catch {
            throw BackupError.unreadable
        }
        guard backup.format <= currentFormat else { throw BackupError.newerFormat(backup.format) }
        backup.fileTypes = unique(backup.fileTypes.compactMap { entry in
            FileCatalog.normalize(entry.key).map { Entry(key: $0, typeIdentifier: entry.typeIdentifier, app: entry.app) }
        })
        backup.urlSchemes = unique(backup.urlSchemes.compactMap { entry in
            URLSchemeCatalog.normalize(entry.key).map { Entry(key: $0, typeIdentifier: nil, app: entry.app) }
        })
        backup.customExtensions = Array(Set(backup.customExtensions.compactMap(FileCatalog.normalize))).sorted()
        backup.customSchemes = Array(Set(backup.customSchemes.compactMap(URLSchemeCatalog.normalize))).sorted()
        return backup
    }

    private static func unique(_ entries: [Entry]) -> [Entry] {
        var seen = Set<String>()
        return entries.filter { seen.insert($0.key).inserted }
    }
}

public enum BackupError: Error, Equatable {
    case unreadable
    case newerFormat(Int)
}

public struct RestoreItem: Identifiable, Hashable, Sendable {
    public enum Status: Hashable, Sendable {
        case change, unchanged, appMissing, typeUnknown
    }

    public var id: String { "\(kind.rawValue):\(key)" }
    public let kind: ChangeKind
    public let key: String
    public let target: AppReference
    /// Where the target app is on this Mac.
    public let resolvedPath: String?
    public let currentPath: String?
    public let status: Status

    public var canApply: Bool { status == .change }
}

public enum RestorePlanner {
    /// - Parameters:
    ///   - currentPath: the app that handles a type or scheme now.
    ///   - resolve: finds the backed-up app on this Mac.
    ///   - recognizes: whether macOS knows a file extension.
    public static func plan(_ backup: AssociationBackup,
                            currentPath: (ChangeKind, String) -> String?,
                            resolve: (AppReference) -> String?,
                            recognizes: (String) -> Bool) -> [RestoreItem] {
        func item(_ kind: ChangeKind, _ entry: AssociationBackup.Entry) -> RestoreItem {
            let current = currentPath(kind, entry.key)
            let resolved = resolve(entry.app)
            let status: RestoreItem.Status
            if kind == .fileType && !recognizes(entry.key) {
                status = .typeUnknown
            } else if resolved == nil {
                status = .appMissing
            } else if AppReference.samePath(resolved, current) {
                status = .unchanged
            } else {
                status = .change
            }
            return RestoreItem(kind: kind, key: entry.key, target: entry.app, resolvedPath: resolved,
                               currentPath: current, status: status)
        }
        return backup.fileTypes.map { item(.fileType, $0) } + backup.urlSchemes.map { item(.urlScheme, $0) }
    }
}
