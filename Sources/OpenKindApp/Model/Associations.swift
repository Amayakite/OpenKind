import AppKit
import OpenKindCore
import UniformTypeIdentifiers

struct FileAssociation: Identifiable, Hashable, Sendable {
    let ext: String
    let type: UTType?
    let appURL: URL?
    let isCustom: Bool

    var id: String { ext }
    var label: String { ".\(ext)" }
    var category: FileCategory { FileCatalog.category(for: ext) }
    /// Dynamic types are made up on the spot for extensions macOS does not know.
    var isRegistered: Bool { type.map { !$0.isDynamic } ?? false }
    var appName: String { appURL.map(AppReference.displayName(for:)) ?? L("未设置", "Not set") }
    var detail: String {
        guard let type else { return L("系统未识别此类型", "Not recognized by macOS") }
        if type.isDynamic { return L("系统未登记的类型", "Not registered with macOS") }
        return type.localizedDescription ?? L("\(ext.uppercased()) 文件", "\(ext.uppercased()) file")
    }

    func isHandled(by app: URL) -> Bool { Associations.sameApp(appURL, app) }

    func matches(_ term: String) -> Bool {
        let bare = term.hasPrefix(".") ? String(term.dropFirst()) : term
        return ext.localizedCaseInsensitiveContains(bare) || appName.localizedCaseInsensitiveContains(term)
            || detail.localizedCaseInsensitiveContains(term)
    }

    /// Reads the current default from Launch Services.
    static func current(_ ext: String, isCustom: Bool) -> FileAssociation {
        let type = UTType(filenameExtension: ext)
        return FileAssociation(ext: ext, type: type, appURL: type.flatMap(Associations.defaultApp(for:)), isCustom: isCustom)
    }
}

struct SchemeAssociation: Identifiable, Hashable, Sendable {
    let scheme: String
    let appURL: URL?
    let isCustom: Bool

    var id: String { scheme }
    var label: String { "\(scheme):" }
    var appName: String { appURL.map(AppReference.displayName(for:)) ?? L("未设置", "Not set") }
    var detail: String { URLSchemeCatalog.description(for: scheme) ?? L("自定义协议", "Custom scheme") }

    func matches(_ term: String) -> Bool {
        let bare = term.hasSuffix(":") ? String(term.dropLast()) : term
        return scheme.localizedCaseInsensitiveContains(bare) || appName.localizedCaseInsensitiveContains(term)
            || detail.localizedCaseInsensitiveContains(term)
    }

    static func current(_ scheme: String, isCustom: Bool) -> SchemeAssociation {
        SchemeAssociation(scheme: scheme, appURL: Associations.defaultApp(forScheme: scheme), isCustom: isCustom)
    }
}

/// Thin wrappers around Launch Services, so every read and write normalizes
/// application URLs the same way.
enum Associations {
    static func defaultApp(for type: UTType) -> URL? {
        NSWorkspace.shared.urlForApplication(toOpen: type)?.standardizedFileURL
    }

    static func candidates(for type: UTType) -> [URL] {
        unique(NSWorkspace.shared.urlsForApplications(toOpen: type))
    }

    static func schemeURL(_ scheme: String) -> URL? { URL(string: "\(scheme):") }

    static func defaultApp(forScheme scheme: String) -> URL? {
        schemeURL(scheme).flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }?.standardizedFileURL
    }

    static func candidates(forScheme scheme: String) -> [URL] {
        schemeURL(scheme).map { unique(NSWorkspace.shared.urlsForApplications(toOpen: $0)) } ?? []
    }

    static func setDefault(_ app: URL, for type: UTType) async -> Error? {
        await withCheckedContinuation { continuation in
            NSWorkspace.shared.setDefaultApplication(at: app, toOpen: type) { continuation.resume(returning: $0) }
        }
    }

    static func setDefault(_ app: URL, forScheme scheme: String) async -> Error? {
        await withCheckedContinuation { continuation in
            NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: scheme) { continuation.resume(returning: $0) }
        }
    }

    /// Launch Services may report the same app through another path, such as
    /// Safari inside the system cryptex, so fall back to the bundle identifier.
    static func sameApp(_ left: URL?, _ right: URL?) -> Bool {
        guard let left, let right else { return left == nil && right == nil }
        let a = left.standardizedFileURL, b = right.standardizedFileURL
        if a.path == b.path || a.resolvingSymlinksInPath().path == b.resolvingSymlinksInPath().path { return true }
        guard let id = Bundle(url: a)?.bundleIdentifier else { return false }
        return id == Bundle(url: b)?.bundleIdentifier
    }

    static func unique(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.map(\.standardizedFileURL).filter { seen.insert($0.path).inserted }
    }

    /// Finds a remembered app on this Mac: the same path when it still holds
    /// the same app, otherwise wherever its bundle identifier now lives.
    static func resolve(_ reference: AppReference) -> URL? {
        let url = reference.url.standardizedFileURL
        if FileManager.default.fileExists(atPath: url.path) {
            let identifier = Bundle(url: url)?.bundleIdentifier
            if reference.bundleIdentifier == nil || identifier == reference.bundleIdentifier { return url }
        }
        if let identifier = reference.bundleIdentifier,
           let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) {
            return found.standardizedFileURL
        }
        return nil
    }

    static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

extension ChangeRecord {
    var displayKey: String { kind == .fileType ? ".\(key)" : "\(key):" }
}
