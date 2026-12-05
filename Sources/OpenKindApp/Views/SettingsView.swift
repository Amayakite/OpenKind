import AppKit
import OpenKindCore
import SwiftUI

struct SettingsView: View {
    @AppStorage(AppLanguage.preferenceKey) private var language = AppLanguage.system.rawValue

    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label(L("通用", "General"), systemImage: "gearshape") }
            UpdateSettings()
                .tabItem { Label(L("更新", "Updates"), systemImage: "arrow.down.circle") }
            DataSettings()
                .tabItem { Label(L("数据", "Data"), systemImage: "externaldrive") }
        }
        .frame(width: 500)
        .environment(\.locale, AppLanguage.locale)
        .id(language)
    }
}

private struct GeneralSettings: View {
    @AppStorage(AppLanguage.preferenceKey) private var language = AppLanguage.system.rawValue
    @AppStorage(AppModel.Keys.refreshOnActivate) private var refreshOnActivate = true

    var body: some View {
        Form {
            Section {
                Picker(L("语言", "Language"), selection: $language) {
                    Text(L("跟随系统", "System")).tag(AppLanguage.system.rawValue)
                    Text("简体中文").tag(AppLanguage.simplifiedChinese.rawValue)
                    Text("English").tag(AppLanguage.english.rawValue)
                }
            } footer: {
                Text(L("菜单栏在重新打开 OpenKind 后切换语言。", "The menu bar switches language after OpenKind reopens."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle(L("回到 OpenKind 时重新读取默认应用", "Read defaults again when returning to OpenKind"), isOn: $refreshOnActivate)
            } footer: {
                Text(L("在访达的“显示简介”或其他工具中更改后，列表会自动更新。", "Keeps the list current after changes made in Finder’s Get Info or other tools."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(height: 260)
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
                Text(L("每天最多检查一次 GitHub 上的正式版本。下载的安装包会先校验 SHA-256，再由安装程序替换 OpenKind。",
                       "OpenKind checks GitHub for stable releases at most once a day. Downloads are verified against their SHA-256 before the installer replaces OpenKind."))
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
        .frame(height: 330)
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
        }
        .formStyle(.grouped)
        .frame(height: 330)
        .confirmationDialog(L("清空全部变更记录？", "Clear all change history?"), isPresented: $confirmClear) {
            Button(L("清空记录", "Clear History"), role: .destructive) { model.clearHistory() }
        } message: {
            Text(L("当前的默认应用不会改变。", "Your current defaults won’t change."))
        }
    }
}
