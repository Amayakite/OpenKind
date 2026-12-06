import AppKit
import CryptoKit
import Foundation
import Observation
import OpenKindCore

/// Checks GitHub for new releases and hands a verified installer the job of
/// replacing this copy of OpenKind.
@MainActor @Observable
final class UpdateController {
    enum Phase: Equatable {
        case idle
        case checking
        case upToDate
        case available(ReleaseInfo)
        case downloading(ReleaseInfo)
        case installing(ReleaseInfo)
        case failed(String)
    }

    enum Keys {
        static let automatic = "openkind.update.automatic"
        static let lastCheck = "openkind.update.lastCheck"
        static let skippedVersion = "openkind.update.skippedVersion"
        static let includeBetas = "openkind.update.includeBetas"
    }

    /// How long an automatic check waits after the last one.
    static let interval: TimeInterval = 20 * 60 * 60

    private(set) var phase: Phase = .idle
    /// A newer release found by any check, unless the user skipped it.
    private(set) var pendingRelease: ReleaseInfo?
    var isPresenting = false

    var automatic = true {
        didSet { defaults.set(automatic, forKey: Keys.automatic) }
    }
    /// Also offer prereleases, such as 0.8.0-beta.1.
    var includeBetas = false {
        didSet {
            guard includeBetas != oldValue else { return }
            defaults.set(includeBetas, forKey: Keys.includeBetas)
            // A beta found earlier no longer counts once betas are off.
            if !includeBetas, let pending = pendingRelease, pending.version.contains("-") {
                pendingRelease = nil
                if !isBusy { phase = .idle }
            }
        }
    }
    private(set) var lastCheck: Date? = nil
    private(set) var skippedVersion: String? = nil

    let currentVersion: String
    private let defaults = UserDefaults.standard
    private var checkTask: Task<Void, Never>?
    private var scheduler: Task<Void, Never>?

    init() {
        currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
        automatic = defaults.object(forKey: Keys.automatic) as? Bool ?? true
        includeBetas = defaults.bool(forKey: Keys.includeBetas)
        lastCheck = defaults.object(forKey: Keys.lastCheck) as? Date
        skippedVersion = defaults.string(forKey: Keys.skippedVersion)
    }

    var isBusy: Bool {
        switch phase {
        case .checking, .downloading, .installing: true
        default: false
        }
    }

    /// Checks now if automatic checks are on and the last one is old enough,
    /// then keeps checking while OpenKind stays open.
    func checkAutomaticallyIfDue() {
        if scheduler == nil {
            scheduler = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60 * 60))
                    self?.runAutomaticCheck()
                }
            }
        }
        runAutomaticCheck()
    }

    private func runAutomaticCheck() {
        guard automatic, !isBusy, !isPresenting, Bundle.main.bundleURL.pathExtension == "app" else { return }
        if let lastCheck, Date().timeIntervalSince(lastCheck) < Self.interval { return }
        check(userInitiated: false)
    }

    /// A check the user asked for. `present` shows the result in the main window.
    func checkNow(present: Bool = true) {
        if present { isPresenting = true }
        guard !isBusy else { return }
        check(userInitiated: true)
    }

    private func check(userInitiated: Bool) {
        checkTask?.cancel()
        if userInitiated { phase = .checking }
        checkTask = Task { [weak self] in
            do {
                let release = try await UpdateFeedClient.latest(currentVersion: self?.currentVersion ?? "0.0.0",
                                                                includePrereleases: self?.includeBetas ?? false)
                self?.finishCheck(release: release, userInitiated: userInitiated)
            } catch is CancellationError {
                return
            } catch {
                self?.failCheck(error, userInitiated: userInitiated)
            }
        }
    }

    private func finishCheck(release: ReleaseInfo, userInitiated: Bool) {
        lastCheck = Date()
        defaults.set(lastCheck, forKey: Keys.lastCheck)
        guard ReleaseFeed.isNewer(release.version, than: currentVersion) else {
            pendingRelease = nil
            if userInitiated { phase = .upToDate }
            return
        }
        // Skipping only hides automatic notices; asking again shows the release.
        if userInitiated || release.version != skippedVersion {
            pendingRelease = release
            phase = .available(release)
        }
    }

    private func failCheck(_ error: Error, userInitiated: Bool) {
        // Automatic checks stay quiet: being offline is not worth an alert.
        if userInitiated {
            phase = .failed(error.localizedDescription)
        }
    }

    func skip(_ release: ReleaseInfo) {
        skippedVersion = release.version
        defaults.set(release.version, forKey: Keys.skippedVersion)
        pendingRelease = nil
        phase = .idle
        isPresenting = false
    }

    func clearSkippedVersion() {
        skippedVersion = nil
        defaults.removeObject(forKey: Keys.skippedVersion)
    }

    func dismiss() {
        isPresenting = false
        if case .failed = phase { phase = pendingRelease.map(Phase.available) ?? .idle }
        if phase == .upToDate { phase = .idle }
    }

    func install(_ release: ReleaseInfo) {
        guard !isBusy else { return }
        phase = .downloading(release)
        Task { [weak self] in
            do {
                let prepared = try await UpdateInstaller.prepare(release)
                self?.phase = .installing(release)
                try await UpdateInstaller.launch(prepared)
                // The installer quits OpenKind once the new copy is ready.
            } catch {
                self?.phase = .failed(error.localizedDescription)
            }
        }
    }

    func openReleasePage(_ release: ReleaseInfo? = nil) {
        NSWorkspace.shared.open(release?.pageURL ?? ReleaseFeed.releasesPage)
    }
}

// MARK: - Feed

enum UpdateFeedClient {
    /// `OPENKIND_UPDATE_FEED` points at another feed URL or a local JSON file, for testing.
    static func feedURL(includePrereleases: Bool) -> URL {
        if let override = ProcessInfo.processInfo.environment["OPENKIND_UPDATE_FEED"], !override.isEmpty {
            if override.hasPrefix("/") { return URL(fileURLWithPath: override) }
            if let url = URL(string: override) { return url }
        }
        // GitHub's "latest" never points at a prerelease, so betas read the list.
        return includePrereleases ? ReleaseFeed.listURL : ReleaseFeed.latestURL
    }

    static func latest(currentVersion: String, includePrereleases: Bool) async throws -> ReleaseInfo {
        let url = feedURL(includePrereleases: includePrereleases)
        let data: Data
        if url.isFileURL {
            data = try Data(contentsOf: url)
        } else {
            var request = URLRequest(url: url)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("OpenKind/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 20
            let (body, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse {
                if http.statusCode == 404 { throw UpdateError.noRelease }
                if http.statusCode == 403 || http.statusCode == 429 { throw UpdateError.rateLimited }
                guard (200..<300).contains(http.statusCode) else { throw UpdateError.server(http.statusCode) }
            }
            data = body
        }
        do {
            return try ReleaseFeed.parseAny(data, includePrereleases: includePrereleases)
        } catch let error as ReleaseFeedError {
            throw UpdateError.feed(error)
        }
    }
}

// MARK: - Installing

enum UpdateInstaller {
    static let appIdentifier = "local.default-app-manager"
    static let installerIdentifier = "local.default-app-manager.installer"
    static let workspacePrefix = "OpenKind-update-"

    struct Prepared {
        let workspace: URL
        let mount: URL
        let installer: URL
    }

    /// Downloads the disk image, checks it against the published SHA-256,
    /// mounts it and confirms it holds OpenKind's installer and app.
    static func prepare(_ release: ReleaseInfo) async throws -> Prepared {
        guard let checksums = release.checksums else { throw UpdateError.noChecksums }
        let manager = FileManager.default
        let workspace = manager.temporaryDirectory.appendingPathComponent(workspacePrefix + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: workspace, withIntermediateDirectories: true)
        do {
            let expected = try await expectedChecksum(for: release.diskImage.name, from: checksums)
            let (downloaded, response) = try await URLSession.shared.download(from: release.diskImage.url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw UpdateError.server(http.statusCode)
            }
            let image = workspace.appendingPathComponent(release.diskImage.name)
            try manager.moveItem(at: downloaded, to: image)
            let actual = try await Task.detached(priority: .userInitiated) { try UpdateInstaller.sha256(of: image) }.value
            guard actual == expected else { throw UpdateError.checksumMismatch }

            let mount = workspace.appendingPathComponent("mount", isDirectory: true)
            try manager.createDirectory(at: mount, withIntermediateDirectories: true)
            let attached = await run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, image.path])
            guard attached.status == 0 else { throw UpdateError.mountFailed(attached.message) }
            do {
                let installer = try findInstaller(in: mount, expectedVersion: release.version)
                return Prepared(workspace: workspace, mount: mount, installer: installer)
            } catch {
                _ = await run("/usr/bin/hdiutil", ["detach", mount.path, "-quiet", "-force"])
                throw error
            }
        } catch {
            try? manager.removeItem(at: workspace)
            throw error
        }
    }

    @MainActor
    static func launch(_ prepared: Prepared) async throws {
        var environment = [
            "OPENKIND_INSTALL_AUTOSTART": "1",
            "OPENKIND_INSTALL_MOUNT": prepared.mount.path,
            "OPENKIND_INSTALL_ARTIFACT": prepared.workspace.path,
            "OPENKIND_INSTALL_LANGUAGE": AppLanguage.usesChinese ? "zh-Hans" : "en",
        ]
        if let target = ProcessInfo.processInfo.environment["OPENKIND_INSTALL_TARGET"] {
            environment["OPENKIND_INSTALL_TARGET"] = target
        } else if let running = replaceableRunningCopy() {
            environment["OPENKIND_INSTALL_TARGET"] = running.path
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.environment = environment
        do {
            _ = try await NSWorkspace.shared.openApplication(at: prepared.installer, configuration: configuration)
        } catch {
            _ = await run("/usr/bin/hdiutil", ["detach", prepared.mount.path, "-quiet", "-force"])
            try? FileManager.default.removeItem(at: prepared.workspace)
            throw UpdateError.installerFailed(error.localizedDescription)
        }
    }

    /// The copy that is running, when it can be replaced in place. A copy
    /// run from a disk image or App Translocation goes to the default place.
    private static func replaceableRunningCopy() -> URL? {
        let app = Bundle.main.bundleURL.standardizedFileURL
        guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"), !app.path.hasPrefix("/Volumes/"),
              FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else { return nil }
        return app
    }

    private static func expectedChecksum(for name: String, from url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw UpdateError.server(http.statusCode)
        }
        guard let hash = ReleaseFeed.checksum(for: name, in: String(decoding: data, as: UTF8.self)) else {
            throw UpdateError.noChecksums
        }
        return hash
    }

    private static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func findInstaller(in mount: URL, expectedVersion: String) throws -> URL {
        let contents = (try? FileManager.default.contentsOfDirectory(at: mount, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        guard let installer = contents.first(where: {
            $0.pathExtension == "app" && Bundle(url: $0)?.bundleIdentifier == installerIdentifier
        }) else { throw UpdateError.installerMissing }
        let payload = installer.appendingPathComponent("Contents/Resources/Payload/OpenKind.app")
        guard let bundle = Bundle(url: payload), bundle.bundleIdentifier == appIdentifier,
              let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              ReleaseFeed.compare(version, expectedVersion.split(separator: "-").first.map(String.init) ?? expectedVersion) == .orderedSame
        else { throw UpdateError.payloadInvalid }
        return installer
    }

    static func run(_ executable: String, _ arguments: [String]) async -> (status: Int32, message: String) {
        await Task.detached { () -> (status: Int32, message: String) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let errors = Pipe()
            process.standardOutput = FileHandle.nullDevice
            process.standardError = errors
            do {
                try process.run()
                let data = errors.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                return (process.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
            } catch {
                return (-1, error.localizedDescription)
            }
        }.value
    }
}

enum UpdateError: LocalizedError {
    case rateLimited
    case noRelease
    case server(Int)
    case feed(ReleaseFeedError)
    case noChecksums
    case checksumMismatch
    case mountFailed(String)
    case installerMissing
    case payloadInvalid
    case installerFailed(String)

    var errorDescription: String? { message }

    private var message: String {
        switch self {
        case .rateLimited:
            L("GitHub 暂时限制了查询次数，请稍后再试。", "GitHub is limiting requests right now. Try again later.")
        case .noRelease:
            L("还没有发布的版本。", "No release has been published yet.")
        case .server(let status):
            L("更新服务器返回了错误（\(status)）。", "The update server returned an error (\(status)).")
        case .feed(.noDiskImage):
            L("这个版本没有提供安装包，请在发布页手动下载。", "This release has no disk image. Download it from the release page.")
        case .feed:
            L("无法读取更新信息。", "The update information could not be read.")
        case .noChecksums:
            L("这个版本缺少校验文件，为安全起见没有自动安装。请在发布页手动下载。", "This release has no checksum file, so it was not installed automatically. Download it from the release page.")
        case .checksumMismatch:
            L("下载的安装包校验失败，可能已损坏或被篡改。请重试或在发布页手动下载。", "The download failed its checksum and may be damaged. Try again or download it from the release page.")
        case .mountFailed(let message):
            L("无法打开下载的磁盘映像。\(message)", "The downloaded disk image could not be opened. \(message)")
        case .installerMissing:
            L("磁盘映像中没有 OpenKind 安装程序。", "The disk image does not contain the OpenKind installer.")
        case .payloadInvalid:
            L("安装程序中的 OpenKind 与发布信息不符，已停止安装。", "The app inside the installer does not match the release, so installation stopped.")
        case .installerFailed(let message):
            L("无法打开安装程序：\(message)", "The installer could not be opened: \(message)")
        }
    }
}
