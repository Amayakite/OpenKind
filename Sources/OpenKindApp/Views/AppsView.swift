import AppKit
import OpenKindCore
import SwiftUI

struct AppsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AppModel.Keys.hideAppsWithoutDocuments) private var hideAppsWithoutDocuments = false

    var body: some View {
        @Bindable var model = model
        let visible = model.visibleApps(hidingAppsWithoutDocuments: hideAppsWithoutDocuments)
        HSplitView {
            List(selection: $model.appSelection) {
                ForEach(visible) { app in
                    AppRow(app: app, defaults: model.defaultCount(of: app.url), manual: model.isManual(app.url))
                        .tag(app.url)
                }
            }
            .contextMenu(forSelectionType: URL.self) { urls in
                if let app = urls.first {
                    Button(L("关联文件类型…", "Associate File Types…")) { model.sheet = .batch(app) }
                    Button(L("解除关联…", "Remove Defaults…")) { model.presentReassign(app) }
                        .disabled(model.defaultCount(of: app) == 0 && model.defaultSchemes(of: app).isEmpty)
                    Divider()
                    Button(L("在访达中显示", "Show in Finder")) { Associations.revealInFinder(app) }
                    if model.isManual(app) {
                        Divider()
                        Button(L("从列表移除", "Remove from List"), role: .destructive) { model.removeManual(app) }
                    }
                }
            } primaryAction: { urls in
                if let app = urls.first { model.sheet = .batch(app) }
            }
            .overlay {
                if visible.isEmpty {
                    if model.loadingApps {
                        ProgressView(L("正在查找应用…", "Finding apps…"))
                    } else {
                        ContentUnavailableView.search(text: model.search)
                    }
                }
            }
            .frame(minWidth: 220, idealWidth: 260, maxWidth: 380)

            Group {
                if let url = model.appSelection, let app = model.apps.first(where: { $0.url == url }) {
                    AppDetail(app: app)
                } else {
                    ContentUnavailableView(L("选择一个应用", "Select an App"), systemImage: "square.stack.3d.up",
                                           description: Text(L("查看它默认打开的文件和链接，以及还能打开哪些类型。",
                                                               "See the files and links it opens by default, and what else it can open.")))
                }
            }
            .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct AppRow: View {
    let app: DiscoveredApplication
    let defaults: Int
    let manual: Bool

    var body: some View {
        HStack(spacing: 9) {
            ApplicationIcon(url: app.url, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                Text(subtitle).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        var parts = [defaults == 0 ? L("非默认应用", "Not a default") : L("默认打开 \(defaults) 种", "Default for \(defaults)")]
        if manual { parts.append(L("手动添加", "Added manually")) }
        return parts.joined(separator: " · ")
    }
}

private struct AppDetail: View {
    @Environment(AppModel.self) private var model
    let app: DiscoveredApplication
    @State private var supported: [FileAssociation] = []
    @State private var loadingSupported = true

    private let chipColumns = [GridItem(.adaptive(minimum: 76), spacing: 6, alignment: .leading)]

    var body: some View {
        let defaults = model.defaultTypes(of: app.url)
        let schemes = model.defaultSchemes(of: app.url)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let guide = model.guide(for: app) {
                    guideNote(guide)
                }
                section(L("默认打开的文件类型", "Default for File Types"), count: defaults.count,
                        empty: L("在 OpenKind 列出的类型中，它目前不是任何类型的默认应用。", "It is not the default for any type OpenKind lists.")) {
                    ForEach(defaults) { item in
                        KeyChip(text: item.label)
                            .help(item.detail)
                            .contextMenu {
                                Button(L("更改 \(item.label) 的默认应用…", "Change Default App for \(item.label)…")) { model.chooseApp(forTypes: [item.ext]) }
                                Button(L("在文件类型中查看", "Show in File Types")) { show(item) }
                            }
                    }
                }
                if !schemes.isEmpty {
                    section(L("默认处理的链接", "Default for Links"), count: schemes.count, empty: "") {
                        ForEach(schemes) { item in
                            KeyChip(text: item.label, tint: Theme.green)
                                .help(item.detail)
                                .contextMenu {
                                    Button(L("更改 \(item.label) 的默认应用…", "Change Default App for \(item.label)…")) { model.chooseApp(forSchemes: [item.scheme]) }
                                }
                        }
                    }
                }
                supportedSection
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: "\(app.url.path)|\(model.revision)") {
            loadingSupported = true
            let found = await model.supportedButNotDefault(for: app.url)
            // Another app may have been selected meanwhile.
            guard !Task.isCancelled else { return }
            supported = found
            loadingSupported = false
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                ApplicationIcon(url: app.url, size: 60)
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.name).font(.title2.weight(.semibold)).lineLimit(1)
                    Text([app.version.map { L("版本 \($0)", "Version \($0)") }, app.bundleIdentifier].compactMap { $0 }.joined(separator: " · "))
                        .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    Text(app.url.path)
                        .font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }
            HStack(spacing: 8) {
                Button(L("关联文件类型…", "Associate File Types…")) { model.sheet = .batch(app.url) }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isApplying)
                Button(L("解除关联…", "Remove Defaults…")) { model.presentReassign(app.url) }
                    .disabled(model.isApplying || (model.defaultCount(of: app.url) == 0 && model.defaultSchemes(of: app.url).isEmpty))
                    .help(L("把它默认打开的类型和链接一次交给其他应用", "Hand every type and link it opens to other apps at once"))
                Button(L("在访达中显示", "Show in Finder")) { Associations.revealInFinder(app.url) }
                if model.isManual(app.url) {
                    Button(L("从列表移除", "Remove from List")) { model.removeManual(app.url) }
                }
            }
        }
    }

    private func guideNote(_ guide: GuideApp) -> some View {
        let coverage = model.coverage(of: guide, at: app.url)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb").foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 6) {
                Text(guide.summary).font(.callout).fixedSize(horizontal: false, vertical: true)
                if coverage.total > 0 {
                    HStack(spacing: 8) {
                        Text(L("应用指南推荐的 \(coverage.total) 项中，它已默认打开 \(coverage.done) 项。",
                               "It opens \(coverage.done) of the \(coverage.total) items the App Guide suggests."))
                            .font(.caption).foregroundStyle(.secondary)
                        if coverage.done < coverage.total {
                            Button(L("设为推荐项的默认…", "Make Default for Suggestions…")) { model.sheet = .preset(guide, app.url) }
                                .controlSize(.small)
                                .disabled(model.isApplying)
                        }
                    }
                }
            }
        }
        .cardStyle()
    }

    private var supportedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: L("可以打开，但不是默认", "Can Open, Not the Default"), count: loadingSupported ? nil : supported.count)
            Text(L("macOS 登记的、该应用能打开的类型。点按一项把它设为默认。", "Types macOS says this app can open. Click one to make it the default."))
                .font(.caption).foregroundStyle(.secondary)
            if loadingSupported {
                ProgressView().controlSize(.small)
            } else if supported.isEmpty {
                Text(app.hasDocumentDeclarations
                     ? L("没有其他可设为默认的类型。", "There are no other types to make default.")
                     : L("此应用没有声明文件类型，但仍可通过“关联文件类型…”手动指定。", "This app declares no document types; you can still assign types with Associate File Types…."))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: chipColumns, alignment: .leading, spacing: 6) {
                    ForEach(supported) { item in
                        Menu {
                            Button(L("设为由 \(app.name) 打开", "Open with \(app.name) by Default")) {
                                Task { await model.setDefault(app.url, forTypes: [item.ext]) }
                            }
                            Text(L("当前：\(item.appName)", "Currently: \(item.appName)"))
                        } label: {
                            KeyChip(text: item.label, tint: .secondary)
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help(L("\(item.detail)，当前由 \(item.appName) 打开", "\(item.detail), now opens with \(item.appName)"))
                        .disabled(model.isApplying)
                    }
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, count: Int, empty: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: title, count: count)
            if count == 0 {
                Text(empty).font(.callout).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: chipColumns, alignment: .leading, spacing: 6) { content() }
            }
        }
    }

    private func show(_ item: FileAssociation) {
        model.route = .types(nil)
        model.typeScope = .all
        model.typeSelection = [item.ext]
    }
}
