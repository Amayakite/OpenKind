import AppKit
import OpenKindCore
import SwiftUI

struct OpenKindCommands: Commands {
    let model: AppModel
    let updater: UpdateController
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(L("检查更新…", "Check for Updates…")) {
                showMain()
                updater.checkNow()
            }
        }

        CommandGroup(replacing: .newItem) {
            Button(L("添加文件类型…", "Add File Type…")) { present(.addExtension) }
                .keyboardShortcut("n")
            Button(L("添加链接协议…", "Add URL Scheme…")) { present(.addScheme) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button(L("添加应用…", "Add Application…")) {
                showMain()
                model.chooseApplicationToInclude()
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
            Divider()
            Button(L("导入备份…", "Import Backup…")) {
                showMain()
                model.importBackup()
            }
            .keyboardShortcut("o")
            Button(L("导出备份…", "Export Backup…")) { model.exportBackup() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
        }

        CommandMenu(L("关联", "Associations")) {
            Button(L("更改默认应用…", "Change Default App…")) { model.chooseAppForCurrentSelection() }
                .keyboardShortcut("e")
            Button(L("解除应用的默认关联…", "Remove an App’s Defaults…")) { removeDefaults() }
                .keyboardShortcut("e", modifiers: [.command, .option])
            Button(L("撤销上次更改", "Undo Last Change")) { Task { await model.undoLatest() } }
                .keyboardShortcut("z", modifiers: [.command, .option])
            Divider()
            Button(L("重新读取", "Refresh")) { model.refreshAll() }
                .keyboardShortcut("r")
            Button(L("停止更改", "Stop Changing")) { model.requestStop() }
                .keyboardShortcut(".")
        }

        CommandGroup(before: .sidebar) {
            Button(L("文件类型", "File Types")) { go(.types(nil)) }
                .keyboardShortcut("1")
            Button(L("应用", "Applications")) { go(.apps) }
                .keyboardShortcut("2")
            Button(L("链接协议", "URL Schemes")) { go(.schemes) }
                .keyboardShortcut("3")
            Button(L("应用指南", "App Guide")) { go(.guide) }
                .keyboardShortcut("4")
            Button(L("变更记录", "Change History")) { go(.history) }
                .keyboardShortcut("5")
            Divider()
        }
        SidebarCommands()
        InspectorCommands()

        CommandGroup(replacing: .help) {
            Button(L("OpenKind 使用说明", "OpenKind Help")) { open("https://github.com/Amayakite/OpenKind#readme") }
            Button(L("应用指南与使用提示", "App Guide and Tips")) { go(.guide) }
            Button(L("更新内容", "What’s New")) { open("https://github.com/Amayakite/OpenKind/blob/main/CHANGELOG.md") }
            Divider()
            Button(L("报告问题…", "Report an Issue…")) { open("https://github.com/Amayakite/OpenKind/issues/new") }
        }
    }

    private func showMain() {
        openWindow(id: "main")
    }

    private func present(_ sheet: Sheet) {
        showMain()
        guard !model.isApplying, model.sheet == nil else { return }
        model.sheet = sheet
    }

    /// Works on the app selected in Applications, or asks for one.
    private func removeDefaults() {
        showMain()
        guard !model.isApplying, model.sheet == nil else { return }
        if model.route == .apps, let app = model.appSelection {
            model.presentReassign(app)
        } else if let app = ApplicationPicker.choose() {
            model.presentReassign(app)
        }
    }

    private func go(_ route: Route) {
        showMain()
        model.route = route
    }

    private func open(_ address: String) {
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }
}
