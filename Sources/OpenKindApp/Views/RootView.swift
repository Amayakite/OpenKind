import AppKit
import OpenKindCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(UpdateController.self) private var updater
    @AppStorage(AppLanguage.preferenceKey) private var language = AppLanguage.system.rawValue

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 300)
        } detail: {
            detail
                .safeAreaInset(edge: .bottom, spacing: 0) { StatusBar() }
        }
        .searchable(text: $model.search, placement: .toolbar, prompt: searchPrompt)
        .toolbar { toolbar }
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        .frame(minWidth: 860, minHeight: 520)
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .chooser(let request): AppChooser(request: request)
            case .batch(let app): BatchAssociationView(app: app)
            case .addExtension: AddEntrySheet(kind: .fileExtension)
            case .addScheme: AddEntrySheet(kind: .urlScheme)
            case .restore(let plan): RestoreView(plan: plan)
            case .reassign(let app): AssignmentView(mode: .replace(app))
            case .preset(let guide, let app): AssignmentView(mode: .preset(guide, app))
            }
        }
        // Drop files to choose how their kind opens, or apps to add them.
        .dropDestination(for: URL.self) { urls, _ in
            model.handleDrop(urls)
        }
        .alert(model.alert?.title ?? "", isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } }),
               presenting: model.alert) { _ in
            Button(L("好", "OK")) { model.alert = nil }
        } message: { alert in
            Text(alert.message)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshAfterActivation()
        }
        .task {
            model.start()
            updater.checkAutomaticallyIfDue()
        }
        .environment(\.locale, AppLanguage.locale)
        // Strings come from L(), so rebuild the window when the language changes.
        .id(language)
    }

    @ViewBuilder private var detail: some View {
        switch model.route {
        case .types(let category): TypesView(category: category)
        case .apps: AppsView()
        case .schemes: SchemesView()
        case .guide: GuideView()
        case .history: HistoryView()
        }
    }

    private var title: String {
        switch model.route {
        case .types(let category): category?.localizedName ?? L("文件类型", "File Types")
        case .apps: L("应用", "Applications")
        case .schemes: L("链接协议", "URL Schemes")
        case .guide: L("应用指南", "App Guide")
        case .history: L("变更记录", "Change History")
        }
    }

    private var subtitle: String {
        switch model.route {
        case .types: L("为每种文件选择打开方式", "Choose how each kind of file opens")
        case .apps: model.loadingApps ? L("正在查找应用…", "Finding apps…") : L("\(model.apps.count) 个应用", "\(model.apps.count) apps")
        case .schemes: L("选择处理链接的应用", "Choose which app opens each kind of link")
        case .guide: L("常用应用适合打开什么文件", "What common apps are good at opening")
        case .history: L("\(model.history.records.count) 次更改", "\(model.history.records.count) changes")
        }
    }

    private var searchPrompt: String {
        switch model.route {
        case .types: L("搜索扩展名、类型或应用", "Search extensions, kinds or apps")
        case .apps: L("搜索应用", "Search apps")
        case .schemes: L("搜索协议或应用", "Search schemes or apps")
        case .guide: L("搜索应用、用途或扩展名", "Search apps, uses or extensions")
        case .history: L("搜索记录", "Search history")
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { model.refreshAll() } label: {
                Label(L("刷新", "Refresh"), systemImage: "arrow.clockwise")
            }
            .help(L("重新读取默认应用并扫描应用（⌘R）", "Read defaults again and rescan apps (⌘R)"))
            .disabled(model.isApplying)
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button(L("添加文件类型…", "Add File Type…")) { model.sheet = .addExtension }
                Button(L("添加链接协议…", "Add URL Scheme…")) { model.sheet = .addScheme }
                Button(L("添加应用…", "Add Application…")) { model.chooseApplicationToInclude() }
                Divider()
                Button(L("导入备份…", "Import Backup…")) { model.importBackup() }
                Button(L("导出备份…", "Export Backup…")) { model.exportBackup() }
            } label: {
                Label(L("添加", "Add"), systemImage: "plus")
            } primaryAction: {
                switch model.route {
                case .types: model.sheet = .addExtension
                case .schemes: model.sheet = .addScheme
                case .apps, .guide: model.chooseApplicationToInclude()
                case .history: model.importBackup()
                }
            }
            .help(L("添加类型、协议或应用，或导入导出备份", "Add a type, scheme or app, or import and export a backup"))
            .disabled(model.isApplying)
        }
    }
}

private struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AppModel.Keys.sidebarCounts) private var showCounts = true

    var body: some View {
        List(selection: Binding<Route?>(get: { model.route }, set: { if let value = $0 { model.route = value } })) {
            Section(L("文件类型", "File Types")) {
                row(L("全部类型", "All Types"), symbol: "doc.on.doc", count: model.items.count)
                    .tag(Route.types(nil))
                ForEach(FileCategory.allCases) { category in
                    row(category.localizedName, symbol: category.symbol, count: model.count(in: category))
                        .tag(Route.types(category))
                }
            }
            Section(L("关联", "Associations")) {
                row(L("应用", "Applications"), symbol: "square.stack.3d.up", count: model.apps.count)
                    .tag(Route.apps)
                row(L("链接协议", "URL Schemes"), symbol: "link", count: model.schemes.count)
                    .tag(Route.schemes)
                row(L("应用指南", "App Guide"), symbol: "sparkles.rectangle.stack", count: 0)
                    .tag(Route.guide)
            }
            Section(L("记录", "Records")) {
                row(L("变更记录", "Change History"), symbol: "clock.arrow.circlepath", count: model.history.batches.count)
                    .tag(Route.history)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 9) {
                BrandMark(size: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text("OpenKind").font(.system(size: 12, weight: .semibold))
                    Text(L("默认应用管理", "Default app manager")).font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private func row(_ title: String, symbol: String, count: Int) -> some View {
        Label(title, systemImage: symbol)
            .badge(showCounts ? count : 0)
    }
}

/// The strip under the content: progress, the latest result and totals.
private struct StatusBar: View {
    @Environment(AppModel.self) private var model
    @Environment(UpdateController.self) private var updater

    var body: some View {
        @Bindable var updater = updater
        HStack(spacing: 8) {
            if model.isApplying {
                ProgressView().controlSize(.small)
                if let progress = model.progress, progress.total > 1 {
                    Text(L("正在更改 \(progress.done)/\(progress.total)…", "Changing \(progress.done) of \(progress.total)…")).monospacedDigit()
                } else {
                    Text(L("正在更改…", "Changing…"))
                }
                Button(L("停止", "Stop")) { model.requestStop() }
                    .controlSize(.small)
                    .disabled(model.stopRequested)
            } else if let notice = model.notice {
                Image(systemName: notice.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(notice.isError ? Theme.orange : Theme.green)
                Text(notice.text).lineLimit(1).truncationMode(.tail)
            } else {
                Text(L("共 \(model.items.count) 种类型 · \(model.schemes.count) 种链接 · \(model.apps.count) 个应用",
                       "\(model.items.count) types · \(model.schemes.count) schemes · \(model.apps.count) apps"))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let release = updater.pendingRelease {
                Button {
                    updater.isPresenting = true
                } label: {
                    Label(L("OpenKind \(release.version) 可用", "OpenKind \(release.version) available"), systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.link)
            }
        }
        .font(.system(size: 11.5))
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .sheet(isPresented: $updater.isPresenting) { UpdateSheet() }
    }
}
