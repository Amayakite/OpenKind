import Foundation

extension AppReference {
    /// The same app at the same place, or the same app by bundle identifier
    /// after it moved or when Launch Services reports another path for it.
    public func isSameApp(as other: AppReference) -> Bool {
        if AppReference.samePath(path, other.path) { return true }
        guard let id = bundleIdentifier, let otherID = other.bundleIdentifier else { return false }
        return id.caseInsensitiveCompare(otherID) == .orderedSame
    }
}

/// Picks the app a file type or link should move to when the user stops
/// using its current app. macOS cannot leave a type without a default, so
/// removing an app means choosing another one.
public enum Reassignment {
    /// Apps that ship with macOS (or come from Apple), in the order they make
    /// good fallbacks for the files they open.
    public static let systemFallbacks = [
        "com.apple.preview", "com.apple.textedit", "com.apple.quicktimeplayerx", "com.apple.safari",
        "com.apple.archiveutility", "com.apple.music", "com.apple.ibooksx", "com.apple.mail", "com.apple.terminal",
        "com.apple.iwork.pages", "com.apple.iwork.numbers", "com.apple.iwork.keynote", "com.apple.dt.xcode",
    ]

    /// The suggested new app among `candidates`, never `source` itself.
    /// The app used before `source` took over comes first, if it is still
    /// installed; then the system's own apps; then the rest by name.
    public static func suggestion(from candidates: [AppReference], replacing source: AppReference,
                                  previous: AppReference? = nil) -> AppReference? {
        if let previous, !previous.isSameApp(as: source) {
            return candidates.first { $0.isSameApp(as: previous) } ?? previous
        }
        let others = candidates.filter { !$0.isSameApp(as: source) }
        return others.min { (rank($0), $0.name.lowercased()) < (rank($1), $1.name.lowercased()) }
    }

    static func rank(_ app: AppReference) -> Int {
        let id = app.bundleIdentifier?.lowercased() ?? ""
        if let index = systemFallbacks.firstIndex(of: id) { return index }
        return id.hasPrefix("com.apple.") ? systemFallbacks.count : systemFallbacks.count + 1
    }
}
