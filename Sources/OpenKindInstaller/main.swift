import AppKit
import Foundation

/// "Install OpenKind.app": copies the OpenKind inside it to Applications, or
/// over the copy that started an update, then opens it again.
///
/// Environment, set by OpenKind's updater:
/// - OPENKIND_INSTALL_AUTOSTART=1   install without waiting for a click
/// - OPENKIND_INSTALL_TARGET        the OpenKind.app to replace
/// - OPENKIND_INSTALL_MOUNT         the disk image to detach afterwards
/// - OPENKIND_INSTALL_ARTIFACT      the update's temporary folder to delete afterwards
/// - OPENKIND_INSTALL_LANGUAGE      zh-Hans or en
/// - OPENKIND_INSTALL_OPEN=0        don't open OpenKind afterwards

private let environment = ProcessInfo.processInfo.environment

private enum Text {
    static let chinese: Bool = {
        let choice = environment["OPENKIND_INSTALL_LANGUAGE"]
            ?? UserDefaults(suiteName: Installer.identifier)?.string(forKey: "openkind.language")
        switch choice {
        case "zh-Hans": return true
        case "en": return false
        default: return Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") ?? false
        }
    }()

    static func get(_ chinese: String, _ english: String) -> String {
        self.chinese ? chinese : english
    }
}

private struct InstallerFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private enum Installer {
    static let identifier = "local.default-app-manager"
    static let appName = "OpenKind.app"
    static let updatePrefix = "OpenKind-update-"

    static func version(of app: URL) -> String? {
        Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    static func bundleIdentifier(of app: URL) -> String? {
        Bundle(url: app)?.bundleIdentifier
    }

    static func runningCopies() -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
    }

    static func isReplaceable(_ app: URL) -> Bool {
        let path = app.standardizedFileURL.path
        return app.pathExtension == "app" && !path.hasPrefix("/Volumes/") && !path.contains("/AppTranslocation/")
            && FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    /// The updater names the copy to replace. Otherwise replace a running
    /// copy, then the one in Applications, then install for this user only.
    static func target() -> URL {
        if let named = environment["OPENKIND_INSTALL_TARGET"], named.hasPrefix("/") {
            return URL(fileURLWithPath: named).standardizedFileURL
        }
        if let running = runningCopies().compactMap(\.bundleURL).first(where: isReplaceable) {
            return running.standardizedFileURL
        }
        let manager = FileManager.default
        let applications = URL(fileURLWithPath: "/Applications", isDirectory: true)
        if manager.isWritableFile(atPath: applications.path) {
            return applications.appendingPathComponent(appName)
        }
        return manager.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true).appendingPathComponent(appName)
    }

    static func source() -> URL {
        let bundle = Bundle.main
        let packaged = bundle.resourceURL?.appendingPathComponent("Payload/\(appName)")
        if let packaged, FileManager.default.fileExists(atPath: packaged.path) { return packaged }
        return bundle.bundleURL.deletingLastPathComponent().appendingPathComponent(appName)
    }

    static func validate(source: URL, target: URL) throws {
        guard FileManager.default.isExecutableFile(atPath: source.appendingPathComponent("Contents/MacOS/OpenKind").path),
              bundleIdentifier(of: source) == identifier else {
            throw InstallerFailure(message: Text.get("安装程序中的 OpenKind 缺失或已损坏，请重新下载。",
                                                     "The OpenKind inside this installer is missing or damaged. Download it again."))
        }
        guard target.pathExtension == "app" else {
            throw InstallerFailure(message: Text.get("安装位置无效。", "The install location is not valid."))
        }
        // Never replace some other app that happens to sit at the target path.
        if FileManager.default.fileExists(atPath: target.path), bundleIdentifier(of: target) != identifier {
            throw InstallerFailure(message: Text.get("\(target.path) 不是 OpenKind，已停止安装。",
                                                     "\(target.path) is not OpenKind, so nothing was installed."))
        }
    }

    static func quitRunningCopies() {
        let running = runningCopies()
        guard !running.isEmpty else { return }
        running.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline && running.contains(where: { !$0.isTerminated }) {
            Thread.sleep(forTimeInterval: 0.1)
        }
        for app in running where !app.isTerminated { app.forceTerminate() }
        Thread.sleep(forTimeInterval: 0.4)
    }

    static func install(source: URL, target: URL) throws -> String {
        try validate(source: source, target: target)
        let manager = FileManager.default
        let directory = target.deletingLastPathComponent()
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw InstallerFailure(message: Text.get("无法写入 \(directory.path)。请手动把 OpenKind 拖入“应用程序”文件夹。",
                                                     "OpenKind could not write to \(directory.path). Drag OpenKind into Applications instead."))
        }
        // Copy the new app first, so a failed copy leaves the running app alone.
        let staged = directory.appendingPathComponent(".OpenKind.install-\(UUID().uuidString)")
        guard run("/usr/bin/ditto", [source.path, staged.path]) else {
            try? manager.removeItem(at: staged)
            throw InstallerFailure(message: Text.get("无法复制新版本。", "The new version could not be copied."))
        }
        run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staged.path])

        quitRunningCopies()

        let backup = directory.appendingPathComponent(".OpenKind.backup-\(UUID().uuidString)")
        var movedOld = false
        if manager.fileExists(atPath: target.path) {
            do {
                try manager.moveItem(at: target, to: backup)
                movedOld = true
            } catch {
                try? manager.removeItem(at: staged)
                throw InstallerFailure(message: Text.get("无法替换旧版本：\(error.localizedDescription)",
                                                         "The old version could not be replaced: \(error.localizedDescription)"))
            }
        }
        do {
            try manager.moveItem(at: staged, to: target)
        } catch {
            if movedOld { try? manager.moveItem(at: backup, to: target) }
            try? manager.removeItem(at: staged)
            throw InstallerFailure(message: Text.get("无法放入新版本：\(error.localizedDescription)",
                                                     "The new version could not be moved into place: \(error.localizedDescription)"))
        }
        if movedOld { try? manager.removeItem(at: backup) }
        return version(of: target) ?? version(of: source) ?? ""
    }

    @discardableResult
    static func run(_ executable: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    /// Detaches the disk image and removes the update's download after this
    /// installer has quit. Only a folder the updater made in the temporary
    /// directory is ever deleted.
    static func cleanUpAfterExit() {
        let mount: String
        if let named = environment["OPENKIND_INSTALL_MOUNT"], named.hasPrefix("/") {
            mount = named
        } else {
            let path = Bundle.main.bundleURL.path
            let parts = path.split(separator: "/")
            guard path.hasPrefix("/Volumes/"), parts.count >= 2 else { return }
            mount = "/" + parts.prefix(2).joined(separator: "/")
        }
        var command = "sleep 3; /usr/bin/hdiutil detach '\(quoted(mount))' -quiet >/dev/null 2>&1 || /usr/bin/hdiutil detach '\(quoted(mount))' -force -quiet >/dev/null 2>&1 || true"
        if let artifact = environment["OPENKIND_INSTALL_ARTIFACT"].map({ URL(fileURLWithPath: $0) }), isUpdateFolder(artifact) {
            command += "; /bin/rm -rf '\(quoted(artifact.path))'"
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        try? process.run()
    }

    static func isUpdateFolder(_ url: URL) -> Bool {
        let folder = url.standardizedFileURL.resolvingSymlinksInPath()
        let temporary = FileManager.default.temporaryDirectory.standardizedFileURL.resolvingSymlinksInPath()
        return folder.deletingLastPathComponent().path == temporary.path && folder.lastPathComponent.hasPrefix(updatePrefix)
    }

    private static func quoted(_ value: String) -> String {
        value.replacingOccurrences(of: "'", with: "'\\''")
    }
}

@MainActor
final class InstallerController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var detailLabel: NSTextField!
    private var statusLabel: NSTextField!
    private var spinner: NSProgressIndicator!
    private var installButton: NSButton!
    private var cancelButton: NSButton!
    private var openCheckbox: NSButton!
    private var installing = false
    private var cleanupStarted = false
    private let source = Installer.source()
    private let target = Installer.target()

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildWindow()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        do {
            try Installer.validate(source: source, target: target)
            if environment["OPENKIND_INSTALL_AUTOSTART"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.install() }
            }
        } catch {
            setStatus(error.localizedDescription, error: true)
            installButton.isEnabled = false
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        scheduleCleanup()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !installing }

    private func scheduleCleanup() {
        guard !cleanupStarted else { return }
        cleanupStarted = true
        Installer.cleanUpAfterExit()
    }

    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = Text.get("安装 OpenKind", "Install OpenKind")
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        let icon = NSImageView()
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true

        let titleLabel = NSTextField(labelWithString: Text.get("安装 OpenKind", "Install OpenKind"))
        titleLabel.font = .systemFont(ofSize: 20, weight: .bold)

        detailLabel = NSTextField(wrappingLabelWithString: details())
        detailLabel.font = .systemFont(ofSize: 11.5)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.maximumNumberOfLines = 4

        let text = NSStackView(views: [titleLabel, detailLabel])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 5
        let header = NSStackView(views: [icon, text])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 16

        statusLabel = NSTextField(labelWithString: Text.get("准备安装。", "Ready to install."))
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail

        spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        let status = NSStackView(views: [spinner, statusLabel])
        status.orientation = .horizontal
        status.spacing = 8

        openCheckbox = NSButton(checkboxWithTitle: Text.get("安装后打开 OpenKind", "Open OpenKind after installing"), target: nil, action: nil)
        openCheckbox.state = environment["OPENKIND_INSTALL_OPEN"] == "0" ? .off : .on

        installButton = NSButton(title: Installer.runningCopies().isEmpty ? Text.get("安装", "Install") : Text.get("退出 OpenKind 并安装", "Quit OpenKind and Install"),
                                 target: self, action: #selector(install))
        installButton.bezelStyle = .rounded
        installButton.keyEquivalent = "\r"
        installButton.controlSize = .large
        cancelButton = NSButton(title: Text.get("取消", "Cancel"), target: self, action: #selector(cancel))
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.controlSize = .large

        let buttons = NSStackView(views: [openCheckbox, NSView(), cancelButton, installButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let stack = NSStackView(views: [header, status, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        guard let content = window.contentView else { return }
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 26),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -26),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 26),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -22),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            status.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    private func details() -> String {
        let incoming = Installer.version(of: source).map { Text.get("将安装 OpenKind \($0)", "Installs OpenKind \($0)") } ?? ""
        let installed = Installer.version(of: target).map { Text.get("替换 \($0)", "replacing \($0)") }
        let place = Text.get("位置：\(target.deletingLastPathComponent().path)", "Location: \(target.deletingLastPathComponent().path)")
        let first = [incoming, installed].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: Text.get("，", ", "))
        return first + Text.get("。", ".") + "\n" + place
    }

    private func setStatus(_ text: String, error: Bool = false) {
        statusLabel.stringValue = text
        statusLabel.textColor = error ? .systemRed : .secondaryLabelColor
        statusLabel.toolTip = text
    }

    private func setControls(enabled: Bool) {
        installButton.isEnabled = enabled
        cancelButton.isEnabled = enabled
        openCheckbox.isEnabled = enabled
        window.standardWindowButton(.closeButton)?.isEnabled = enabled
    }

    @objc private func install() {
        guard !installing else { return }
        installing = true
        setControls(enabled: false)
        spinner.startAnimation(nil)
        setStatus(Installer.runningCopies().isEmpty ? Text.get("正在安装…", "Installing…")
                                                    : Text.get("正在退出旧版本并安装…", "Quitting the old version and installing…"))
        let source = self.source, target = self.target
        let openAfter = openCheckbox.state == .on
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let version = try Installer.install(source: source, target: target)
                DispatchQueue.main.async { [weak self] in self?.finished(version: version, openAfter: openAfter) }
            } catch {
                let message = error.localizedDescription
                DispatchQueue.main.async { [weak self] in self?.failed(message) }
            }
        }
    }

    private func finished(version: String, openAfter: Bool) {
        spinner.stopAnimation(nil)
        setStatus(Text.get("OpenKind \(version) 已安装。", "OpenKind \(version) is installed."))
        guard openAfter else {
            NSApp.terminate(nil)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: target, configuration: configuration) { _, error in
            DispatchQueue.main.async { [weak self] in
                if let error {
                    self?.failed(error.localizedDescription)
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    private func failed(_ message: String) {
        installing = false
        spinner.stopAnimation(nil)
        setControls(enabled: true)
        setStatus(message, error: true)
    }

    @objc private func cancel() {
        NSApp.terminate(nil)
    }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let controller = InstallerController()
    application.delegate = controller
    application.setActivationPolicy(.regular)
    application.run()
}
