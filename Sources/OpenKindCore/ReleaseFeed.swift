import Foundation

/// A published OpenKind release, as read from GitHub.
public struct ReleaseInfo: Equatable, Sendable {
    public struct Asset: Equatable, Sendable {
        public let name: String
        public let url: URL
        public let size: Int64
    }

    public let version: String
    public let tag: String
    public let notes: String
    public let pageURL: URL
    public let publishedAt: Date?
    public let diskImage: Asset
    public let checksums: URL?
}

public enum ReleaseFeedError: Error, Equatable {
    case unreadable
    case notPublished
    case noDiskImage
}

public enum ReleaseFeed {
    public static let latestURL = URL(string: "https://api.github.com/repos/Amayakite/OpenKind/releases/latest")!
    /// Recent releases, prereleases included, for the beta channel.
    public static let listURL = URL(string: "https://api.github.com/repos/Amayakite/OpenKind/releases?per_page=20")!
    public static let releasesPage = URL(string: "https://github.com/Amayakite/OpenKind/releases")!

    private struct Release: Decodable {
        let tagName: String
        let pageURL: URL
        let body: String?
        let draft: Bool?
        let prerelease: Bool?
        let publishedAt: String?
        let assets: [Asset]

        struct Asset: Decodable {
            let name: String
            let downloadURL: URL
            let size: Int64?

            enum CodingKeys: String, CodingKey {
                case name, size
                case downloadURL = "browser_download_url"
            }
        }

        enum CodingKeys: String, CodingKey {
            case body, draft, prerelease, assets
            case tagName = "tag_name"
            case pageURL = "html_url"
            case publishedAt = "published_at"
        }
    }

    /// Parses GitHub's `releases/latest` response. Prefers the universal disk
    /// image, then one built for this CPU.
    public static func parse(_ data: Data, architecture: String = currentArchitecture) throws -> ReleaseInfo {
        let release: Release
        do {
            release = try JSONDecoder().decode(Release.self, from: data)
        } catch {
            throw ReleaseFeedError.unreadable
        }
        guard release.draft != true, release.prerelease != true else { throw ReleaseFeedError.notPublished }
        return try info(from: release, architecture: architecture)
    }

    /// Parses GitHub's release list and returns the newest published release
    /// that has a disk image; prereleases count only when `includePrereleases`.
    public static func parseList(_ data: Data, includePrereleases: Bool, architecture: String = currentArchitecture) throws -> ReleaseInfo {
        let releases: [Release]
        do {
            releases = try JSONDecoder().decode([Release].self, from: data)
        } catch {
            throw ReleaseFeedError.unreadable
        }
        let usable = releases
            .filter { $0.draft != true && (includePrereleases || $0.prerelease != true) }
            .compactMap { try? info(from: $0, architecture: architecture) }
        guard let newest = usable.max(by: { compare($0.version, $1.version) == .orderedAscending }) else {
            throw releases.isEmpty ? ReleaseFeedError.notPublished : ReleaseFeedError.noDiskImage
        }
        return newest
    }

    /// Parses either a single release or a release list, as a test feed may hold either.
    public static func parseAny(_ data: Data, includePrereleases: Bool, architecture: String = currentArchitecture) throws -> ReleaseInfo {
        // Skip leading whitespace: tab, line feed, carriage return and space.
        let first = data.first { ![9, 10, 13, 32].contains($0) }
        return first == UInt8(ascii: "[")
            ? try parseList(data, includePrereleases: includePrereleases, architecture: architecture)
            : try parse(data, architecture: architecture)
    }

    private static func info(from release: Release, architecture: String) throws -> ReleaseInfo {
        let images = release.assets.filter { $0.name.lowercased().hasSuffix(".dmg") }
        guard let image = images.first(where: { $0.name.lowercased().contains("universal") })
                ?? images.first(where: { $0.name.lowercased().contains(architecture) })
                ?? images.first else { throw ReleaseFeedError.noDiskImage }
        let sums = release.assets.first { $0.name.lowercased() == "sha256sums.txt" }
        let tag = release.tagName
        let version = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        return ReleaseInfo(version: version, tag: tag, notes: release.body ?? "", pageURL: release.pageURL,
                           publishedAt: release.publishedAt.flatMap { ISO8601DateFormatter().date(from: $0) },
                           diskImage: .init(name: image.name, url: image.downloadURL, size: image.size ?? 0),
                           checksums: sums?.downloadURL)
    }

    /// Finds a file's SHA-256 in `shasum -a 256` output.
    public static func checksum(for fileName: String, in text: String) -> String? {
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count == 2 else { continue }
            var name = parts[1].trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            let hash = parts[0].lowercased()
            if name == fileName, hash.count == 64, hash.allSatisfy(\.isHexDigit) { return hash }
        }
        return nil
    }

    /// Semantic version comparison: `0.7.0` is newer than `0.7.0-beta.2`,
    /// which is newer than `0.7.0-beta.1`.
    public static func isNewer(_ remote: String, than local: String) -> Bool {
        compare(remote, local) == .orderedDescending
    }

    public static func compare(_ left: String, _ right: String) -> ComparisonResult {
        let (leftCore, leftPre) = split(left)
        let (rightCore, rightPre) = split(right)
        for index in 0..<max(leftCore.count, rightCore.count) {
            let a = index < leftCore.count ? leftCore[index] : 0
            let b = index < rightCore.count ? rightCore[index] : 0
            if a != b { return a < b ? .orderedAscending : .orderedDescending }
        }
        switch (leftPre, rightPre) {
        case (nil, nil): return .orderedSame
        case (nil, _): return .orderedDescending
        case (_, nil): return .orderedAscending
        case let (a?, b?):
            let leftIDs = a.split(separator: ".")
            let rightIDs = b.split(separator: ".")
            for index in 0..<max(leftIDs.count, rightIDs.count) {
                guard index < leftIDs.count else { return .orderedAscending }
                guard index < rightIDs.count else { return .orderedDescending }
                let x = leftIDs[index], y = rightIDs[index]
                if x == y { continue }
                if let i = Int(x), let j = Int(y) { return i < j ? .orderedAscending : .orderedDescending }
                return x < y ? .orderedAscending : .orderedDescending
            }
            return .orderedSame
        }
    }

    private static func split(_ version: String) -> ([Int], String?) {
        var value = version.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("v") || value.hasPrefix("V") { value.removeFirst() }
        let pieces = value.split(separator: "-", maxSplits: 1)
        let core = pieces.first.map { $0.split(separator: ".").map { Int($0) ?? 0 } } ?? []
        return (core, pieces.count > 1 ? String(pieces[1]) : nil)
    }

    public static var currentArchitecture: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }
}
