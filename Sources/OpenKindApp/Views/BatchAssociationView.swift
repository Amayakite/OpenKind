import AppKit
import OpenKindCore
import SwiftUI

private struct BatchItem: Identifiable {
    let file: FileAssociation
    /// macOS lists the app as able to open this type.
    let supported: Bool
    var id: String { file.ext }
}

/// Assigns one app to many file types at once.
struct BatchAssociationView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let app: URL
    @State private var items: [BatchItem] = []
    @State private var loading = true
    @State private var selected: Set<String> = []
    @State private var results: [String: Bool] = [:]
    @State private var search = ""
    @State private var category: FileCategory?
    @State private var showUnsupported = false
    @State private var confirm = false

    private var appName: String { AppReference.displayName(for: app) }

    private var visible: [BatchItem] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            (showUnsupported || item.supported || item.file.isHandled(by: app))
                && (category == nil || item.file.category == category)
                && (term.isEmpty || item.file.matches(term))
        }
    }

    private func canSelect(_ item: BatchItem) -> Bool {
        item.file.type != nil && !item.file.isHandled(by: app) && results[item.id] == nil
    }

    private var chosen: [BatchItem] { items.filter { selected.contains($0.id) && canSelect($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(20)
            Divider()
            filters.padding(.horizontal, 20).padding(.vertical, 10)
            list
            Divider()
            footer.padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(minWidth: 600, idealWidth: 680, minHeight: 520, idealHeight: 620)
        .task { load() }
        .alert(L("更改默认应用？", "Change default apps?"), isPresented: $confirm) {
            Button(L("取消", "Cancel"), role: .cancel) {}
            Button(L("更改", "Change")) { apply() }
        } message: {
            let unsupported = chosen.filter { !$0.supported }.count
            Text(unsupported == 0
                 ? L("将把 \(chosen.count) 种类型设为由 \(appName) 打开。之后可以在变更记录中撤销。", "\(chosen.count) types will open with \(appName). You can undo this in Change History.")
                 : L("将把 \(chosen.count) 种类型设为由 \(appName) 打开，其中 \(unsupported) 种未被应用声明支持，可能无法正常打开。之后可以在变更记录中撤销。",
                     "\(chosen.count) types will open with \(appName), including \(unsupported) the app does not declare, which may not open correctly. You can undo this in Change History."))
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ApplicationIcon(url: app, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(L("关联文件类型", "Associate File Types")).font(.title2.weight(.semibold))
                Text(L("选择要默认由 \(appName) 打开的类型", "Choose the types \(appName) should open by default"))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField(L("搜索扩展名或当前应用", "Search extensions or current apps"), text: $search)
                    .textFieldStyle(.roundedBorder)
                Picker(L("分类", "Category"), selection: $category) {
                    Text(L("全部分类", "All Categories")).tag(FileCategory?.none)
                    Divider()
                    ForEach(FileCategory.allCases) { Text($0.localizedName).tag(FileCategory?.some($0)) }
                }
                .labelsHidden()
                .fixedSize()
            }
            HStack(spacing: 8) {
                Toggle(L("显示应用未声明的类型", "Show types the app doesn’t declare"), isOn: $showUnsupported)
                    .toggleStyle(.checkbox)
                Spacer()
                Button(L("全选", "Select All")) {
                    for item in visible where canSelect(item) { selected.insert(item.id) }
                }
                Button(L("仅选已声明", "Select Declared")) {
                    selected = Set(visible.filter { $0.supported && canSelect($0) }.map(\.id))
                }
                Button(L("清除选择", "Deselect All")) { selected.removeAll() }
                    .disabled(selected.isEmpty)
            }
            .controlSize(.small)
        }
        .disabled(model.isApplying)
    }

    private var list: some View {
        List {
            ForEach(visible) { item in
                row(item)
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .overlay {
            if loading {
                ProgressView()
            } else if visible.isEmpty {
                ContentUnavailableView(L("没有符合条件的类型", "No Matching Types"), systemImage: "doc.text.magnifyingglass",
                                       description: Text(showUnsupported ? "" : L("勾选“显示应用未声明的类型”可查看更多。", "Turn on “Show types the app doesn’t declare” to see more.")))
            }
        }
    }

    private func row(_ item: BatchItem) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { selected.contains(item.id) },
                set: { if $0 { selected.insert(item.id) } else { selected.remove(item.id) } }))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(model.isApplying || !canSelect(item))
            TypeIcon(type: item.file.type, size: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.file.label).font(.system(size: 12.5, weight: .semibold))
                Text(L("当前：\(item.file.appName)", "Now: \(item.file.appName)"))
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            status(item)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            guard canSelect(item), !model.isApplying else { return }
            if selected.contains(item.id) { selected.remove(item.id) } else { selected.insert(item.id) }
        }
    }

    @ViewBuilder private func status(_ item: BatchItem) -> some View {
        if let result = results[item.id] {
            Label(result ? L("已更改", "Changed") : L("失败", "Failed"), systemImage: result ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(result ? Theme.green : Theme.red)
        } else if item.file.isHandled(by: app) {
            Pill(text: L("已是默认", "Already Default"), tint: Theme.green)
        } else if !item.file.isRegistered {
            Pill(text: L("系统未登记", "Unregistered"), tint: Theme.orange)
        } else if !item.supported {
            Pill(text: L("应用未声明", "Not Declared"), tint: Theme.orange)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if model.isApplying {
                ProgressView().controlSize(.small)
                if let progress = model.progress {
                    Text(L("\(progress.done)/\(progress.total)", "\(progress.done) of \(progress.total)")).monospacedDigit().foregroundStyle(.secondary)
                }
                Button(L("停止", "Stop")) { model.requestStop() }.disabled(model.stopRequested)
            } else {
                Text(L("已选 \(chosen.count) 种", "\(chosen.count) selected")).foregroundStyle(.secondary)
                Text(L("共享系统类型的扩展名会一起更改", "Extensions that share a system type change together"))
                    .font(.caption).foregroundStyle(.tertiary)
            }
            Spacer()
            Button(L("完成", "Done")) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .disabled(model.isApplying)
            Button(L("更改 \(chosen.count) 种类型…", "Change \(chosen.count) Types…")) { confirm = true }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(model.isApplying || chosen.isEmpty)
        }
        .font(.system(size: 12))
    }

    private func load() {
        loading = true
        var support: [String: Bool] = [:]
        items = model.availableTypes(for: app).map { file in
            var supported = false
            if let type = file.type {
                if let known = support[type.identifier] {
                    supported = known
                } else {
                    supported = Associations.candidates(for: type).contains { Associations.sameApp($0, app) }
                    support[type.identifier] = supported
                }
            }
            return BatchItem(file: file, supported: supported)
        }
        .sorted { $0.supported != $1.supported ? $0.supported : $0.file.ext < $1.file.ext }
        loading = false
    }

    private func apply() {
        let targets = chosen.map(\.file)
        guard !targets.isEmpty else { return }
        Task {
            _ = await model.associate(targets, with: app) { ext, ok in
                results[ext] = ok
                selected.remove(ext)
            }
            // Pick up the new current apps; keep the per-row results.
            let kept = results
            load()
            results = kept
        }
    }
}
