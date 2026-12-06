import AppKit
import OpenKindCore

/// Light, dark, or whatever macOS uses.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    static let key = "openkind.appearance"
    var id: Self { self }

    static var selected: AppearanceMode {
        UserDefaults.standard.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .system
    }

    var title: String {
        switch self {
        case .system: L("跟随系统", "System")
        case .light: L("浅色", "Light")
        case .dark: L("深色", "Dark")
        }
    }

    var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    /// Set on the application, so every window, sheet, alert and panel follows.
    @MainActor func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// The page the main window shows when OpenKind opens.
enum StartPage: String, CaseIterable, Identifiable {
    case last, types, apps, schemes, guide, history

    static let key = "openkind.startPage"
    var id: Self { self }

    var title: String {
        switch self {
        case .last: L("上次查看的页面", "Last Viewed Page")
        case .types: L("文件类型", "File Types")
        case .apps: L("应用", "Applications")
        case .schemes: L("链接协议", "URL Schemes")
        case .guide: L("应用指南", "App Guide")
        case .history: L("变更记录", "Change History")
        }
    }

    var route: Route? {
        switch self {
        case .last: nil
        case .types: .types(nil)
        case .apps: .apps
        case .schemes: .schemes
        case .guide: .guide
        case .history: .history
        }
    }
}

extension Route {
    /// How the last viewed page is remembered between launches.
    var storageValue: String {
        switch self {
        case .types(let category): category.map { "types:\($0.rawValue)" } ?? "types"
        case .apps: "apps"
        case .schemes: "schemes"
        case .guide: "guide"
        case .history: "history"
        }
    }

    init?(storageValue: String) {
        switch storageValue {
        case "types": self = .types(nil)
        case "apps": self = .apps
        case "schemes": self = .schemes
        case "guide": self = .guide
        case "history": self = .history
        default:
            guard storageValue.hasPrefix("types:"),
                  let category = FileCategory(rawValue: String(storageValue.dropFirst("types:".count))) else { return nil }
            self = .types(category)
        }
    }
}

/// Settings that apply to the whole app, and what resetting them clears.
enum Preferences {
    /// Every preference "Reset Settings" returns to its default. Custom types,
    /// added apps, history and update state are left alone.
    static let resettableKeys = [
        AppLanguage.preferenceKey, AppearanceMode.key, StartPage.key,
        AppModel.Keys.refreshOnActivate, AppModel.Keys.sidebarCounts, AppModel.Keys.hideAppsWithoutDocuments,
        AppModel.Keys.chooserShowsAll, AppModel.Keys.scanFolders,
        GuidePreferences.installedOnly, GuidePreferences.hideTips,
    ]

    @MainActor static func applyAtLaunch() {
        // Read now, so the value reflects how OpenKind started.
        _ = AppLanguage.atLaunch
        AppLanguage.applyToSystemMenus(AppLanguage.selected)
        AppearanceMode.selected.apply()
    }
}

enum GuidePreferences {
    static let installedOnly = "openkind.guide.installedOnly"
    static let hideTips = "openkind.guide.hideTips"
}

/// Quits and opens OpenKind again, for changes macOS only picks up at launch.
enum Relauncher {
    static var canRelaunch: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    @MainActor static func relaunch() {
        guard canRelaunch else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Wait for this process to end, then open the bundle again. The path
        // is passed as $1 so it needs no quoting.
        process.arguments = ["-c", "while /bin/kill -0 \"$0\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$1\"",
                             String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundleURL.path]
        do {
            try process.run()
            NSApp.terminate(nil)
        } catch {
            NSSound.beep()
        }
    }
}
