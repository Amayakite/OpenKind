import Foundation
import OpenKindCore

private func ensure(_ condition: @autoclosure () -> Bool, _ text: String) {
    if !condition() { fputs("FAIL: \(text)\n", stderr); exit(1) }
}

private func app(_ name: String, _ id: String? = nil) -> AppReference {
    AppReference(path: "/Applications/\(name).app", bundleIdentifier: id ?? "test.\(name.lowercased())", name: name)
}

func runHistoryChecks() throws {
    let preview = app("Preview"), acrobat = app("Acrobat"), code = app("Code")
    let first = UUID(), second = UUID()
    // Whole seconds, because the history file stores ISO 8601 dates.
    let when = Date(timeIntervalSince1970: 1_800_000_000)
    var history = ChangeHistory()
    history.record([
        ChangeRecord(batchID: first, date: when, kind: .fileType, key: "pdf", typeIdentifier: "com.adobe.pdf", previous: preview, new: acrobat, source: .single),
    ])
    history.record([
        ChangeRecord(batchID: second, date: when, kind: .fileType, key: "md", typeIdentifier: "net.daringfireball.markdown", previous: nil, new: code, source: .batch),
        ChangeRecord(batchID: second, date: when, kind: .fileType, key: "json", aliases: ["jsonc"], typeIdentifier: "public.json", previous: preview, new: code, source: .batch),
    ])
    ensure(history.records.map(\.key) == ["json", "md", "pdf"], "history is newest first, and a batch is stored in undo order")
    ensure(history.batches.map(\.id) == [second, first], "history groups records into batches")
    ensure(history.batches[0].records.count == 2 && history.batches[0].source == .batch, "batch keeps its records and source")
    ensure(history.batches[0].undoable.map(\.key) == ["json"], "a change from no default cannot be undone")
    ensure(history.latestUndoableBatch?.id == second, "latest undoable batch is the newest")
    history.markUndone(history.records[0].id, at: when)
    ensure(history.records[0].isUndone && !history.records[0].canUndo, "undone record cannot be undone again")
    ensure(history.latestUndoableBatch?.id == first, "fully undone batch is skipped")

    var trimmed = ChangeHistory()
    for index in 0..<5 {
        trimmed.record([ChangeRecord(batchID: UUID(), kind: .urlScheme, key: "s\(index)", typeIdentifier: nil, previous: preview, new: code, source: .single)], limit: 3)
    }
    ensure(trimmed.records.map(\.key) == ["s4", "s3", "s2"], "history keeps only the newest records")

    let json = history.records[0], record = history.records[1]
    ensure(json.key == "json" && record.key == "md", "fixture order")
    ensure(UndoPlanner.decide(json, currentPath: code.path, previousResolvedPath: preview.path) == .alreadyUndone, "undo: already undone")
    ensure(UndoPlanner.decide(record, currentPath: code.path, previousResolvedPath: nil) == .noPrevious, "undo: nothing to go back to")
    let pdf = history.records[2]
    ensure(UndoPlanner.decide(pdf, currentPath: acrobat.path + "/", previousResolvedPath: preview.path) == .ready, "undo: ready when nothing changed since")
    ensure(UndoPlanner.decide(pdf, currentPath: "/Applications/Other.app", previousResolvedPath: preview.path) == .changedSince, "undo: refuse after a later change")
    ensure(UndoPlanner.decide(pdf, currentPath: acrobat.path, previousResolvedPath: nil) == .previousMissing, "undo: refuse when the old app is gone")

    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent("openkind-history-\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: folder) }
    let file = folder.appendingPathComponent("history.json")
    ensure(HistoryFile.load(from: file).records.isEmpty, "missing history file loads as empty")
    try HistoryFile.save(history, to: file)
    ensure(HistoryFile.load(from: file) == history, "history survives a save and load")
    try Data("{ not json".utf8).write(to: file)
    ensure(HistoryFile.load(from: file).records.isEmpty, "damaged history loads as empty")
    let aside = try fm.contentsOfDirectory(atPath: folder.path).filter { $0.contains("damaged") }
    ensure(aside.count == 1 && !fm.fileExists(atPath: file.path), "damaged history is kept aside, not overwritten")
    print("History and undo checks passed")
}

func runBackupChecks() throws {
    let preview = app("Preview", "com.apple.Preview"), mail = app("Mail", "com.apple.mail")
    let backup = AssociationBackup(
        createdAt: Date(timeIntervalSince1970: 1_800_000_000),
        appVersion: "0.7.0",
        fileTypes: [.init(key: "pdf", typeIdentifier: "com.adobe.pdf", app: preview), .init(key: "heic", typeIdentifier: "public.heic", app: preview)],
        urlSchemes: [.init(key: "mailto", typeIdentifier: nil, app: mail)],
        customExtensions: ["heic"], customSchemes: [])
    let decoded = try AssociationBackup.decode(backup.encoded())
    ensure(decoded == backup, "backup survives encoding")

    var newer = backup
    newer.format = AssociationBackup.currentFormat + 1
    do {
        _ = try AssociationBackup.decode(newer.encoded())
        ensure(false, "backup from a newer format is rejected")
    } catch BackupError.newerFormat(let format) {
        ensure(format == AssociationBackup.currentFormat + 1, "newer format is reported")
    }
    do {
        _ = try AssociationBackup.decode(Data("[]".utf8))
        ensure(false, "unreadable backup is rejected")
    } catch BackupError.unreadable {}

    var messy = backup
    messy.fileTypes += [.init(key: ".PDF", typeIdentifier: nil, app: mail), .init(key: "bad/key", typeIdentifier: nil, app: mail)]
    messy.urlSchemes += [.init(key: "MAILTO:", typeIdentifier: nil, app: preview), .init(key: "file", typeIdentifier: nil, app: preview)]
    messy.customExtensions = ["HEIC", "heic", "a b"]
    let cleaned = try AssociationBackup.decode(messy.encoded())
    ensure(cleaned.fileTypes.map(\.key) == ["pdf", "heic"] && cleaned.fileTypes[0].app == preview, "backup drops invalid and repeated extensions, keeping the first")
    ensure(cleaned.urlSchemes.map(\.key) == ["mailto"], "backup drops invalid and repeated schemes")
    ensure(cleaned.customExtensions == ["heic"], "backup normalizes custom extensions")

    let current: [String: String] = ["pdf": preview.path, "heic": "/Applications/Photos.app", "mailto": "/Applications/Outlook.app"]
    let items = RestorePlanner.plan(
        backup,
        currentPath: { _, key in current[key] },
        resolve: { $0.bundleIdentifier == "com.apple.mail" ? nil : $0.path },
        recognizes: { $0 != "zzz" })
    let status = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.status) })
    ensure(status["fileType:pdf"] == .unchanged, "restore skips matching defaults")
    ensure(status["fileType:heic"] == .change, "restore changes differing defaults")
    ensure(status["urlScheme:mailto"] == .appMissing, "restore skips apps missing on this Mac")
    ensure(items.filter(\.canApply).map(\.key) == ["heic"], "only changes can be applied")
    let unknown = RestorePlanner.plan(
        AssociationBackup(appVersion: "0.7.0", fileTypes: [.init(key: "zzz", typeIdentifier: nil, app: preview)], urlSchemes: [], customExtensions: [], customSchemes: []),
        currentPath: { _, _ in nil }, resolve: { $0.path }, recognizes: { $0 != "zzz" })
    ensure(unknown.first?.status == .typeUnknown, "restore skips extensions macOS does not know")
    print("Backup and restore checks passed")
}

func runReleaseChecks() throws {
    let feed = """
    {
      "tag_name": "v0.7.1",
      "html_url": "https://github.com/Amayakite/OpenKind/releases/tag/v0.7.1",
      "body": "## Changes\\n- Faster",
      "draft": false,
      "prerelease": false,
      "published_at": "2026-12-01T08:00:00Z",
      "assets": [
        {"name": "OpenKind-v0.7.1-macOS-universal.zip", "size": 10, "browser_download_url": "https://example.com/a.zip"},
        {"name": "OpenKind-v0.7.1-macOS-arm64.dmg", "size": 20, "browser_download_url": "https://example.com/arm.dmg"},
        {"name": "OpenKind-v0.7.1-macOS-universal.dmg", "size": 30, "browser_download_url": "https://example.com/universal.dmg"},
        {"name": "SHA256SUMS.txt", "size": 1, "browser_download_url": "https://example.com/SHA256SUMS.txt"}
      ]
    }
    """
    let release = try ReleaseFeed.parse(Data(feed.utf8), architecture: "arm64")
    ensure(release.version == "0.7.1" && release.tag == "v0.7.1", "release version drops the v prefix")
    ensure(release.diskImage.name == "OpenKind-v0.7.1-macOS-universal.dmg" && release.diskImage.size == 30, "release prefers the universal disk image")
    ensure(release.checksums?.lastPathComponent == "SHA256SUMS.txt", "release finds the checksum file")
    ensure(release.publishedAt != nil && release.notes.contains("Faster"), "release keeps date and notes")

    let perCPU = feed.replacingOccurrences(of: "OpenKind-v0.7.1-macOS-universal.dmg", with: "OpenKind-v0.7.1-macOS-x86_64.dmg")
    let native = try ReleaseFeed.parse(Data(perCPU.utf8), architecture: "arm64")
    ensure(native.diskImage.name.contains("arm64"), "release falls back to this CPU's disk image")
    do {
        _ = try ReleaseFeed.parse(Data(feed.replacingOccurrences(of: "\"prerelease\": false", with: "\"prerelease\": true").utf8))
        ensure(false, "prereleases are not offered")
    } catch ReleaseFeedError.notPublished {}
    do {
        _ = try ReleaseFeed.parse(Data(feed.replacingOccurrences(of: ".dmg", with: ".pkg").utf8))
        ensure(false, "a release without a disk image is refused")
    } catch ReleaseFeedError.noDiskImage {}
    do {
        _ = try ReleaseFeed.parse(Data("<html>".utf8))
        ensure(false, "an unreadable feed is refused")
    } catch ReleaseFeedError.unreadable {}

    let hash = String(repeating: "ab", count: 32)
    let sums = """
    \(String(repeating: "cd", count: 32))  OpenKind-v0.7.1-macOS-universal.zip
    \(hash.uppercased()) *OpenKind-v0.7.1-macOS-universal.dmg
    nothex  other.dmg
    """
    ensure(ReleaseFeed.checksum(for: "OpenKind-v0.7.1-macOS-universal.dmg", in: sums) == hash, "checksum parses binary-mode lines and lowercases")
    ensure(ReleaseFeed.checksum(for: "other.dmg", in: sums) == nil, "checksum ignores malformed hashes")
    ensure(ReleaseFeed.checksum(for: "missing.dmg", in: sums) == nil, "checksum is nil for a missing file")

    ensure(ReleaseFeed.isNewer("0.7.0", than: "0.6.0"), "minor version is newer")
    ensure(ReleaseFeed.isNewer("0.10.0", than: "0.9.9"), "versions compare numerically")
    ensure(ReleaseFeed.isNewer("v1.0.0", than: "0.99.0"), "a v prefix is ignored")
    ensure(!ReleaseFeed.isNewer("0.7.0", than: "0.7.0"), "the same version is not newer")
    ensure(!ReleaseFeed.isNewer("0.6.9", than: "0.7.0"), "an older version is not newer")
    ensure(ReleaseFeed.isNewer("0.7.0", than: "0.7.0-beta.2"), "a release is newer than its prerelease")
    ensure(ReleaseFeed.isNewer("0.7.0-beta.2", than: "0.7.0-beta.1"), "prerelease numbers compare")
    ensure(ReleaseFeed.isNewer("0.7.0-beta.10", than: "0.7.0-beta.9"), "prerelease numbers compare numerically")
    ensure(ReleaseFeed.compare("0.7", "0.7.0") == .orderedSame, "missing parts count as zero")
    print("Release feed checks passed")
}

func runSchemeChecks() {
    ensure(URLSchemeCatalog.normalize("MAILTO://") == "mailto", "scheme drops :// and lowercases")
    ensure(URLSchemeCatalog.normalize(" zoommtg: ") == "zoommtg", "scheme drops a trailing colon")
    ensure(URLSchemeCatalog.normalize("x-apple.systempreferences") == "x-apple.systempreferences", "scheme allows dots and dashes")
    ensure(URLSchemeCatalog.normalize("file") == nil, "file scheme is refused")
    ensure(URLSchemeCatalog.normalize("1abc") == nil, "scheme must start with a letter")
    ensure(URLSchemeCatalog.normalize("a b") == nil && URLSchemeCatalog.normalize("") == nil, "invalid schemes are refused")
    let all = URLSchemeCatalog.all(custom: ["zoommtg", "ZOOMMTG:", "https", "slack"])
    ensure(Array(all.prefix(2)) == ["http", "https"], "built-in schemes come first")
    ensure(all.filter { $0 == "https" }.count == 1 && all.filter { $0 == "zoommtg" }.count == 1, "schemes are not repeated")
    ensure(Array(all.suffix(2)) == ["slack", "zoommtg"], "custom schemes follow alphabetically")
    ensure(URLSchemeCatalog.isBuiltIn("mailto") && !URLSchemeCatalog.isBuiltIn("slack"), "built-in schemes are recognized")
    ensure(FileCatalog.isBuiltIn("pdf") && !FileCatalog.isBuiltIn("zzz"), "built-in extensions are recognized")
    ensure(AppReference.samePath("/Applications/A.app/", "/Applications/A.app") && AppReference.samePath(nil, nil)
           && !AppReference.samePath("/Applications/A.app", nil), "app paths compare after standardizing")
    ensure(AppReference.displayName(for: URL(fileURLWithPath: "/Applications/Not Here.app")) == "Not Here", "display name drops .app")
    print("URL scheme checks passed")
}
