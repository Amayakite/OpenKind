import Foundation

/// An application as history and backups remember it. The bundle identifier
/// finds the app again after it moves or on another Mac; the path is the
/// fallback for apps that have none.
public struct AppReference: Codable, Hashable, Sendable {
    public var path: String
    public var bundleIdentifier: String?
    public var name: String

    public init(path: String, bundleIdentifier: String?, name: String) {
        self.path = path
        self.bundleIdentifier = bundleIdentifier
        self.name = name
    }

    public init(url: URL) {
        let standardized = url.standardizedFileURL
        self.init(path: standardized.path,
                  bundleIdentifier: Bundle(url: standardized)?.bundleIdentifier,
                  name: AppReference.displayName(for: standardized))
    }

    public var url: URL { URL(fileURLWithPath: path) }

    /// The name Finder shows, without the `.app` suffix.
    public static func displayName(for url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.lowercased().hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    public static func samePath(_ left: String?, _ right: String?) -> Bool {
        guard let left, let right else { return left == nil && right == nil }
        return URL(fileURLWithPath: left).standardizedFileURL.path == URL(fileURLWithPath: right).standardizedFileURL.path
    }
}
