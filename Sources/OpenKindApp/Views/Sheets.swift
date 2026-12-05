import AppKit
import OpenKindCore
import SwiftUI

// MARK: - Choosing an app

struct AppChooser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let request: AppChooserRequest
    @State private var search = ""
    @State private var selection: URL?
    @State private var showAll = false

    private struct Option: Identifiable, Hashable {
        let url: URL
        let name: String
        let recommended: Bool
        var id: String { url.path }
    }

    private var options: [Option] {
        let recommended = request.recommended.map { Option(url: $0, name: AppReference.displayName(for: $0), recommended: true) }
        guard showAll || recommended.isEmpty else { return filtered(recommended) }
        let known = Set(request.recommended.map(\.path))
        let others = model.apps.filter { !known.contains($0.url.path) }.map { Option(url: $0.url, name: $0.name, recommended: false) }
        return filtered(recommended + others)
    }

    private func filtered(_ list: [Option]) -> [Option] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = term.isEmpty ? list : list.filter { $0.name.localizedCaseInsensitiveContains(term) }
        return matching.sorted { $0.recommended != $1.recommended ? $0.recommended : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var selectedOption: Option? { options.first { $0.url == selection } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(request.title).font(.title3.weight(.semibold))
                Text(request.subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            .padding([.horizontal, .top], 20)
            .padding(.bottom, 12)
            HStack(spacing: 8) {
                TextField(L("搜索应用", "Search apps"), text: $search).textFieldStyle(.roundedBorder)
                if !request.recommended.isEmpty {
                    Toggle(L("显示全部应用", "Show all apps"), isOn: $showAll).toggleStyle(.checkbox).fixedSize()
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
            Divider()
            List(selection: $selection) {
                ForEach(options) { option in
                    HStack(spacing: 10) {
                        ApplicationIcon(url: option.url, size: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(option.name).lineLimit(1)
                            Text(option.url.deletingLastPathComponent().path).font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        if Associations.sameApp(option.url, request.current) {
                            Pill(text: L("当前", "Current"), tint: .accentColor)
                        } else if option.recommended && showAll {
                            Pill(text: L("推荐", "Recommended"), tint: Theme.green)
                        }
                    }
                    .padding(.vertical, 2)
                    .tag(option.url)
                }
            }
            .listStyle(.inset)
            .contextMenu(forSelectionType: URL.self) { _ in EmptyView() } primaryAction: { urls in
                if let url = urls.first { choose(url) }
            }
            .overlay {
                if options.isEmpty {
                    if model.loadingApps && request.recommended.isEmpty {
                        ProgressView(L("正在查找应用…", "Finding apps…"))
                    } else {
                        ContentUnavailableView(L("没有应用", "No Apps"), systemImage: "square.stack.3d.up.slash",
                                               description: Text(L("可以从访达中选择应用。", "You can pick an app in Finder.")))
                    }
                }
            }
            Divider()
            if let option = selectedOption, !option.recommended {
                Label(L("macOS 没有把 \(option.name) 列为这些类型的打开方式，它可能打不开这些文件。",
                        "macOS doesn’t list \(option.name) as able to open these; it may not open them correctly."),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Theme.orange)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
            }
            HStack {
                Button(L("从访达选择…", "Choose in Finder…")) { pickInFinder() }
                Spacer()
                Button(L("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("设为默认", "Make Default")) { if let selection { choose(selection) } }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(selection == nil || Associations.sameApp(selection, request.current))
            }
            .padding(20)
        }
        .frame(width: 520, height: 560)
        .onAppear {
            if request.recommended.isEmpty { showAll = true }
            selection = request.current
        }
    }

    private func choose(_ url: URL) {
        dismiss()
        request.onChoose(url)
    }

    private func pickInFinder() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = L("选择", "Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        choose(url.standardizedFileURL)
    }
}

// MARK: - Adding a type or scheme

struct AddEntrySheet: View {
    enum Kind { case fileExtension, urlScheme }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let kind: Kind
    @State private var text = ""

    private var entries: [String] {
        text.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" || $0 == "，" }).map(String.init)
    }
    private var valid: [String] {
        entries.compactMap { kind == .fileExtension ? FileCatalog.normalize($0) : URLSchemeCatalog.normalize($0) }
    }
    private var invalid: [String] {
        entries.filter { (kind == .fileExtension ? FileCatalog.normalize($0) : URLSchemeCatalog.normalize($0)) == nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(kind == .fileExtension ? L("添加文件类型", "Add File Types") : L("添加链接协议", "Add URL Schemes"))
                .font(.title3.weight(.semibold))
            Text(kind == .fileExtension
                 ? L("输入一个或多个扩展名，用空格或逗号分隔，例如 “md, log, heic”。", "Enter one or more extensions separated by spaces or commas, such as “md, log, heic”.")
                 : L("输入一个或多个协议名，例如 “zoommtg, slack”。", "Enter one or more scheme names, such as “zoommtg, slack”."))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField(kind == .fileExtension ? L("扩展名", "Extensions") : L("协议", "Schemes"), text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(add)
            if !invalid.isEmpty {
                Label(L("无效：\(invalid.joined(separator: " "))", "Not valid: \(invalid.joined(separator: " "))"), systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(Theme.orange)
            }
            HStack {
                Spacer()
                Button(L("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("添加", "Add")) { add() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(valid.isEmpty || !invalid.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func add() {
        guard !valid.isEmpty, invalid.isEmpty else { return }
        let added = valid
        switch kind {
        case .fileExtension:
            model.rememberExtensions(added)
            model.typeScope = .all
            model.route = .types(nil)
            model.typeSelection = Set(added)
        case .urlScheme:
            for scheme in added { model.addScheme(scheme) }
            model.route = .schemes
            model.schemeSelection = Set(added)
        }
        dismiss()
    }
}

// MARK: - Restoring a backup

struct RestoreView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let plan: RestorePlan
    @State private var selected: Set<String> = []

    private var changes: [RestoreItem] { plan.items.filter(\.canApply) }
    private var skipped: [RestoreItem] { plan.items.filter { !$0.canApply } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("从备份恢复", "Restore from Backup")).font(.title3.weight(.semibold))
                Text("\(plan.fileName) · \(plan.backup.createdAt.formatted(date: .abbreviated, time: .shortened)) · OpenKind \(plan.backup.appVersion)")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .padding(20)
            Divider()
            List {
                if changes.isEmpty {
                    Text(L("当前设置已与备份一致，没有需要恢复的项目。", "Your defaults already match this backup."))
                        .foregroundStyle(.secondary)
                } else {
                    Section {
                        ForEach(changes) { item in
                            Toggle(isOn: Binding(get: { selected.contains(item.id) },
                                                 set: { if $0 { selected.insert(item.id) } else { selected.remove(item.id) } })) {
                                row(item)
                            }
                            .toggleStyle(.checkbox)
                        }
                    } header: {
                        HStack {
                            Text(L("将更改 \(changes.count) 项", "\(changes.count) to change"))
                            Spacer()
                            Button(selected.count == changes.count ? L("全不选", "Deselect All") : L("全选", "Select All")) {
                                selected = selected.count == changes.count ? [] : Set(changes.map(\.id))
                            }
                            .buttonStyle(.link)
                        }
                    }
                }
                if !skipped.isEmpty {
                    Section(L("跳过 \(skipped.count) 项", "\(skipped.count) skipped")) {
                        ForEach(skipped) { item in
                            HStack {
                                row(item)
                                Spacer()
                                Pill(text: reason(item.status), tint: item.status == .unchanged ? Theme.green : Theme.orange)
                            }
                        }
                    }
                }
            }
            .listStyle(.inset)
            Divider()
            HStack {
                Text(L("恢复的更改会记录在变更记录中，可以撤销。", "Restored changes appear in Change History and can be undone."))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("恢复 \(selected.count) 项", "Restore \(selected.count)")) {
                    let chosen = selected
                    dismiss()
                    Task { await model.restore(plan, selected: chosen) }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(selected.isEmpty || model.isApplying)
            }
            .padding(20)
        }
        .frame(width: 600, height: 560)
        .onAppear { selected = Set(changes.map(\.id)) }
    }

    private func row(_ item: RestoreItem) -> some View {
        HStack(spacing: 8) {
            Text(item.kind == .fileType ? ".\(item.key)" : "\(item.key):")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .frame(minWidth: 90, alignment: .leading)
            AppLabel(url: item.currentPath.map(URL.init(fileURLWithPath:)),
                     name: item.currentPath.map { AppReference.displayName(for: URL(fileURLWithPath: $0)) } ?? L("未设置", "Not set"))
            Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
            AppLabel(url: item.resolvedPath.map(URL.init(fileURLWithPath:)), name: item.target.name)
        }
        .font(.system(size: 12))
    }

    private func reason(_ status: RestoreItem.Status) -> String {
        switch status {
        case .unchanged: L("已一致", "Matches")
        case .appMissing: L("找不到应用", "App missing")
        case .typeUnknown: L("系统未登记", "Unregistered")
        case .change: ""
        }
    }
}
