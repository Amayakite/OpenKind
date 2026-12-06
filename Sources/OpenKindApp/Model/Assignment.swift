import AppKit
import OpenKindCore
import UniformTypeIdentifiers

/// One line in a sheet that moves defaults: a file type (with any listed
/// extensions that share its system type) or a URL scheme.
struct AssignmentRow: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable { case fileType, urlScheme }

    let id: String
    let kind: Kind
    /// Extensions that change together, or one scheme name.
    let keys: [String]
    let type: UTType?
    let detail: String
    let current: URL?
    /// Apps macOS lists as able to open this, by name, without the app being replaced.
    let candidates: [URL]
    /// Where the row goes unless the user picks another app.
    let suggestion: URL?

    var label: String {
        kind == .fileType ? keys.map { ".\($0)" }.joined(separator: " ") : "\(keys[0]):"
    }

    func declares(_ app: URL?) -> Bool {
        guard let app else { return false }
        return candidates.contains { Associations.sameApp($0, app) }
    }
}

/// What a row needs from the main actor before Launch Services is asked about it.
private struct RowSeed: Sendable {
    let id: String
    let kind: AssignmentRow.Kind
    let keys: [String]
    let type: UTType?
    let detail: String
    let current: URL?
    let previous: AppReference?
}

extension AppModel {
    /// Rows for every type and link `app` opens by default, each with a
    /// suggested replacement.
    func reassignmentRows(from app: URL) async -> [AssignmentRow] {
        let rowSeeds = seeds(types: defaultTypes(of: app), schemes: defaultSchemes(of: app), replacing: app)
        return await Self.resolve(rowSeeds, replacing: app)
    }

    /// Rows for the types and links a guide app suits, all going to `app`.
    func presetRows(for guide: GuideApp) async -> [AssignmentRow] {
        let wanted = Set(guide.extensions)
        let types = items.filter { wanted.contains($0.ext) }
        let links = schemes.filter { guide.schemes.contains($0.scheme) }
        return await Self.resolve(seeds(types: types, schemes: links, replacing: nil), replacing: nil)
    }

    private func seeds(types: [FileAssociation], schemes links: [SchemeAssociation], replacing source: URL?) -> [RowSeed] {
        // Extensions that share a system type change together, so they share a row.
        var order: [String] = []
        var groups: [String: [FileAssociation]] = [:]
        for item in types {
            let key = item.type?.identifier ?? "ext:\(item.ext)"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(item)
        }
        let typeSeeds = order.compactMap { key -> RowSeed? in
            guard let members = groups[key], let first = members.first else { return nil }
            return RowSeed(id: "type:\(key)", kind: .fileType, keys: members.map(\.ext), type: first.type, detail: first.detail,
                           current: first.appURL, previous: source.flatMap { previousApp(kind: .fileType, keys: members.map(\.ext), replacing: $0) })
        }
        let schemeSeeds = links.map { item in
            RowSeed(id: "scheme:\(item.scheme)", kind: .urlScheme, keys: [item.scheme], type: nil, detail: item.detail,
                    current: item.appURL, previous: source.flatMap { previousApp(kind: .urlScheme, keys: [item.scheme], replacing: $0) })
        }
        return typeSeeds + schemeSeeds
    }

    /// The app a key used before `source` took it over in OpenKind, if it is
    /// still on this Mac.
    private func previousApp(kind: AssignmentRow.Kind, keys: [String], replacing source: URL) -> AppReference? {
        let changeKind: ChangeKind = kind == .fileType ? .fileType : .urlScheme
        let record = history.records.first { record in
            record.kind == changeKind && !record.isUndone && (keys.contains(record.key) || record.aliases.contains { keys.contains($0) })
                && Associations.sameApp(record.new.url, source)
        }
        guard let previous = record?.previous, let url = Associations.resolve(previous) else { return nil }
        return AppReference(url: url)
    }

    /// Asks Launch Services for each row's apps off the main thread.
    private nonisolated static func resolve(_ seeds: [RowSeed], replacing source: URL?) async -> [AssignmentRow] {
        await Task.detached(priority: .userInitiated) {
            let sourceReference = source.map(AppReference.init(url:))
            return seeds.map { seed -> AssignmentRow in
                var candidates: [URL]
                switch seed.kind {
                case .fileType: candidates = seed.type.map(Associations.candidates(for:)) ?? []
                case .urlScheme: candidates = Associations.candidates(forScheme: seed.keys[0])
                }
                let references = candidates.map(AppReference.init(url:))
                var suggestion: URL?
                if let sourceReference {
                    suggestion = Reassignment.suggestion(from: references, replacing: sourceReference, previous: seed.previous)?.url
                    candidates.removeAll { Associations.sameApp($0, source) }
                }
                candidates.sort { left, right in
                    let a = AppReference.displayName(for: left), b = AppReference.displayName(for: right)
                    return a.localizedStandardCompare(b) == .orderedAscending
                }
                return AssignmentRow(id: seed.id, kind: seed.kind, keys: seed.keys, type: seed.type, detail: seed.detail,
                                     current: seed.current, candidates: candidates, suggestion: suggestion)
            }
        }.value
    }
}
