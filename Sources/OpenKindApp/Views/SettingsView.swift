import AppKit
import OpenKindCore
import SwiftUI

struct SettingsView: View {
    @AppStorage(AppLanguage.preferenceKey) private var language = AppLanguage.system.rawValue

    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label(L("通用", "General"), systemImage: "gearshape") }
            AppSettings()
                .tabItem { Label(L("应用", "Apps"), systemImage: "square.stack.3d.up") }
            UpdateSettings()
                .tabItem { Label(L("更新", "Updates"), systemImage: "arrow.down.circle") }
            DataSettings()
                .tabItem { Label(L("数据", "Data"), systemImage: "externaldrive") }
        }
        .frame(width: 540)
        .environment(\.locale, AppLanguage.locale)
        .id(language)
    }
}

private struct GeneralSettings: View {
    @AppStorage(AppLanguage.preferenceKey) private var language = AppLanguage.system.rawValue
    @AppStorage(AppearanceMode.key) private var appearance = AppearanceMode.system.rawValue
    @AppStorage(StartPage.key) private var startPage = StartPage.last.rawValue
    @AppStorage(AppModel.Keys.refreshOnActivate) private var refreshOnActivate = true
    @AppStorage(AppModel.Keys.sidebarCounts) private var sidebarCounts = true

    var body: some View {
        Form {
            Section {
                Picker(L("外观", "Appearance"), selection: $appearance) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.title).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                // The settings window rebuilds when the language changes, so the
                // system menus are told here rather than in onChange.
                Picker(L("语言", "Language"), selection: Binding(get: { language }, set: { value in
                    language = value
                    AppLanguage.applyToSystemMenus(AppLanguage(rawValue: value) ?? .system)
                })) {
                    Text(L("跟随系统", "System")).tag(AppLanguage.system.rawValue)
                    Text("简体中文").tag(AppLanguage.simplifiedChinese.rawValue)
                    Text("English").tag(AppLanguage.english.rawValue)
                }
                if language != AppLanguage.atLaunch.rawValue {
                    HStack(spacing: 8) {
                        Text(L("菜单栏和系统面板将在 OpenKind 重新打开后切换语言。", "Menus and system panels switch after OpenKind reopens."))
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if Relauncher.canRelaunch {
                            Button(L("立即重新打开", "Relaunch Now")) { Relauncher.relaunch() }
                                .controlSize(.small)
                        }
                    }
                }
            }
            Section {
                Picker(L("打开时显示", "Open to"), selection: $startPage) {
                    ForEach(StartPage.allCases) { page in
                        Text(page.title).tag(page.rawValue)
                    }
                }
                Toggle(L("在侧边栏显示数量", "Show counts in the sidebar"), isOn: $sidebarCounts)
            }
            Section {
                Toggle(L("回到 OpenKind 时重新读取默认应用", "Read defaults again when returning to OpenKind"), isOn: $refreshOnActivate)
            } footer: {
                Text(L("在访达的“显示简介”或其他工具中更改后，列表会自动更新。", "Keeps the list current after changes made in Finder’s Get Info or other tools."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(height: 390)
        .onChange(of: appearance) { _, value in
            (AppearanceMode(rawValue: value) ?? .system).apply()
        }
    }
}

private struct AppSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AppModel.Keys.hideAppsWithoutDocuments) private var hideAppsWithoutDocuments = false
    @AppStorage(AppModel.Keys.chooserShowsAll) private var chooserShowsAll = false
    @State private var folders: [URL] = []

    private var standardFolders: [URL] {
        ApplicationDiscovery.standardRoots.filter { FileManager.default.fileExists(atPath: $0.path) && !$0.path.contains("/Cryptexes/") }
    }

    var body: some View {
        Form {
            Section {
                ForEach(standardFolders, id: \.self) { folder in
                    folderRow(folder, removable: false)
                }
                ForEach(folders, id: \.self) { folder in
                    folderRow(folder, removable: true)
                }
                HStack(spacing: 8) {
                    Button(L("添加文件夹…", "Add Folder…")) {
                        model.addScanFolder()
                        folders = model.scanFolders
                    }
                    Spacer()
                    if model.loadingApps {
                        ProgressView().controlSize(.small)
                    }
                    Text(L("找到 \(model.apps.count) 个应用", "\(model.apps.count) apps found"))
                        .foregroundStyle(.secondary).monospacedDigit()
                }
            } header: {
                Text(L("查找应用的位置", "Where OpenKind Looks for Apps"))
            } footer: {
                Text(L("子文件夹也会被查找。单个应用可以直接拖进主窗口，或使用“添加应用…”。",
                       "Folders inside these are searched too. To add a single app, drag it into the main window or use Add Application…."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle(L("隐藏不能打开文件的应用", "Hide apps that can’t open files"), isOn: $hideAppsWithoutDocuments)
                Toggle(L("选择应用时默认显示全部应用", "Show every app when choosing an app"), isOn: $chooserShowsAll)
            } footer: {
                Text(L("隐藏的是没有声明任何文件类型、也不是任何项目默认应用的应用。选择应用时，默认只列出 macOS 认为能打开所选类型的应用。",
                       "Hidden apps declare no file types and open nothing by default. When choosing an app, OpenKind normally lists only apps macOS says can open the selection."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(height: 420)
        .onAppear { folders = model.scanFolders }
    }

    private func folderRow(_ folder: URL, removable: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "folder").foregroundStyle(.secondary)
            Text((folder.path as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1).truncationMode(.middle)
                .help(folder.path)
            Spacer()
            if removable {
                Button {
                    model.removeScanFolder(folder)
                    folders = model.scanFolders
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
                .help(L("不再查找此文件夹", "Stop looking in this folder"))
            } else {
                Text(L("默认", "Standard")).font(.caption).foregroundStyle(.tertiary)
            }
        }
    }
}

private struct UpdateSettings: View {
    @Environment(UpdateController.self) private var updater
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var updater = updater
        Form {
            Section {
                LabeledContent(L("当前版本", "Current version"), value: updater.currentVersion)
                Toggle(L("自动检查更新", "Check for updates automatically"), isOn: $updater.automatic)
                Toggle(L("接收测试版", "Include beta versions"), isOn: $updater.includeBetas)
                LabeledContent(L("上次检查", "Last checked")) {
                    Text(updater.lastCheck.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? L("从未", "Never"))
                }
                if let skipped = updater.skippedVersion {
                    LabeledContent(L("已跳过", "Skipped")) {
                        HStack {
                            Text(skipped)
                            Button(L("恢复提醒", "Remind Me")) { updater.clearSkippedVersion() }.controlSize(.small)
                        }
                    }
                }
            } footer: {
                Text(L("每天最多检查一次 GitHub 上的新版本；打开“接收测试版”后也会提示预发布版本。下载的安装包会先校验 SHA-256，再由安装程序替换 OpenKind。",
                       "OpenKind checks GitHub for new releases at most once a day; with betas on, it also offers prereleases. Downloads are verified against their SHA-256 before the installer replaces OpenKind."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                HStack(spacing: 8) {
                    Button(L("立即检查", "Check Now")) { updater.checkNow(present: false) }
                        .disabled(updater.isBusy)
                    Button(L("打开发布页", "Open Releases")) { updater.openReleasePage() }
                    Spacer()
                    status
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: 360)
    }

    @ViewBuilder private var status: some View {
        switch updater.phase {
        case .checking:
            ProgressView().controlSize(.small)
        case .upToDate:
            Label(L("已是最新版本", "Up to date"), systemImage: "checkmark.circle.fill")
                .foregroundStyle(Theme.green)
        case .available(let release), .downloading(let release), .installing(let release):
            Button(L("查看 \(release.version)…", "View \(release.version)…")) {
                // Updates are shown in the main window, which the installer relaunches.
                openWindow(id: "main")
                updater.isPresenting = true
            }
            .buttonStyle(.borderedProminent)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.orange)
                .lineLimit(2)
                .help(message)
        case .idle:
            EmptyView()
        }
    }
}

private struct DataSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var confirmClear = false
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                LabeledContent(L("备份", "Backup")) {
                    HStack {
                        Button(L("导出…", "Export…")) { model.exportBackup() }
                        Button(L("导入…", "Import…")) {
                            model.importBackup()
                            // The review of an imported backup opens in the main window.
                            if case .restore = model.sheet { openWindow(id: "main") }
                        }
                    }
                }
            } footer: {
                Text(L("备份包含当前的默认应用和自定义类型，可在其他 Mac 上恢复；导入时会先列出差异再更改。",
                       "A backup holds your current defaults and custom entries and can be restored on another Mac. Importing shows the differences before changing anything."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent(L("变更记录", "Change history"), value: L("\(model.history.records.count) 项", "\(model.history.records.count) items"))
                HStack {
                    Button(L("在访达中显示", "Show in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([AppModel.supportDirectory])
                    }
                    Button(L("清空记录…", "Clear History…"), role: .destructive) { confirmClear = true }
                        .disabled(model.history.records.isEmpty)
                }
            } footer: {
                Text(L("记录保存在本机，最多保留最近 1000 项。", "History stays on this Mac and keeps the latest 1,000 changes."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent(L("设置", "Settings")) {
                    Button(L("恢复默认设置…", "Reset Settings…")) { confirmReset = true }
                }
            } footer: {
                Text(L("恢复语言、外观、启动页面、查找位置等偏好。自定义类型、添加的应用、变更记录和默认应用都不受影响。",
                       "Resets language, appearance, start page, app folders and other preferences. Custom types, added apps, history and your defaults stay as they are."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(height: 420)
        .confirmationDialog(L("恢复默认设置？", "Reset settings?"), isPresented: $confirmReset) {
            Button(L("恢复默认设置", "Reset Settings"), role: .destructive) { resetSettings() }
        } message: {
            Text(L("偏好设置会回到初始状态。", "Your preferences go back to how they started."))
        }
        .confirmationDialog(L("清空全部变更记录？", "Clear all change history?"), isPresented: $confirmClear) {
            Button(L("清空记录", "Clear History"), role: .destructive) { model.clearHistory() }
        } message: {
            Text(L("当前的默认应用不会改变。", "Your current defaults won’t change."))
        }
    }

    private func resetSettings() {
        for key in Preferences.resettableKeys { UserDefaults.standard.removeObject(forKey: key) }
        AppearanceMode.system.apply()
        AppLanguage.applyToSystemMenus(.system)
        model.reloadApps()
        model.show(L("已恢复默认设置", "Settings reset"))
    }
}
