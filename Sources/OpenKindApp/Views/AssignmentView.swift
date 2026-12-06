import AppKit
import OpenKindCore
import SwiftUI

/// Changes many defaults in one go: moves everything an app opens to other
/// apps, or gives a guide app the types and links it suits.
struct AssignmentView: View {
    enum Mode {
        /// Every type and link `app` opens moves to another app.
        case replace(URL)
        /// The guide app's suggested types and links move to `app`.
        case preset(GuideApp, URL)
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let mode: Mode
    @State private var rows: [AssignmentRow] = []
    @State private var loading = true
    @State private var selected: Set<String> = []
    /// Apps the user picked, by row. Other rows keep their suggestion.
    @State private var picked: [String: URL] = [:]
    @State private var results: [String: Bool] = [:]
    @State private var confirm = false

    private var source: URL? {
        switch mode {
        case .replace(let app): app
        case .preset: nil
        }
    }

    private var destination: URL? {
        switch mode {
        case .replace: nil
        case .preset(_, let app): app
        }
    }

    private func name(_ url: URL) -> String { AppReference.displayName(for: url) }

    private func target(for row: AssignmentRow) -> URL? {
        destination ?? picked[row.id] ?? row.suggestion
    }

    private func canSelect(_ row: AssignmentRow) -> Bool {
        guard results[row.id] == nil, let target = target(for: row) else { return false }
        return !Associations.sameApp(row.current, target)
    }

    private var chosen: [AssignmentRow] { rows.filter { selected.contains($0.id) && canSelect($0) } }
    private var undeclared: Int { chosen.filter { !$0.declares(target(for: $0)) }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(20)
            Divider()
            controls.padding(.horizontal, 20).padding(.vertical, 10)
            list
            Divider()
            footer.padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(minWidth: 660, idealWidth: 740, minHeight: 520, idealHeight: 640)
        .task { await load() }
        .alert(L("更改默认应用？", "Change default apps?"), isPresented: $confirm) {
            Button(L("取消", "Cancel"), role: .cancel) {}
            Button(L("更改", "Change")) { apply() }
        } message: {
            Text(confirmation)
        }
    }

    // MARK: Header and controls

    @ViewBuilder private var header: some View {
        switch mode {
        case .replace(let app):
            HStack(alignment: .top, spacing: 12) {
                ApplicationIcon(url: app, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("解除 \(name(app)) 的默认关联", "Stop Using \(name(app)) as the Default"))
                        .font(.title2.weight(.semibold))
                    Text(L("macOS 不能让文件没有默认应用，所以每一项都要交给一个新的应用。已为每项推荐了替代应用，也可以统一改为你自己的应用。",
                           "macOS can’t leave a file type without a default app, so each item needs a new one. Each has a suggestion, or you can send them all to an app of your own."))
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        case .preset(let guide, let app):
            HStack(alignment: .top, spacing: 12) {
                ApplicationIcon(url: app, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("用 \(guide.displayName) 打开", "Open with \(guide.displayName)"))
                        .font(.title2.weight(.semibold))
                    Text(guide.summary)
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            if source != nil {
                changeSelectedMenu
                Button(L("恢复推荐", "Use Suggestions")) { picked.removeAll() }
                    .disabled(picked.isEmpty)
            } else {
                Button(L("仅选已声明", "Select Declared")) {
                    selected = Set(rows.filter { canSelect($0) && $0.declares(destination) }.map(\.id))
                }
            }
            Spacer()
            Button(L("全选", "Select All")) { selected = Set(rows.filter(canSelect).map(\.id)) }
            Button(L("全不选", "Deselect All")) { selected.removeAll() }
                .disabled(selected.isEmpty)
        }
        .controlSize(.small)
        .disabled(model.isApplying || loading)
    }

    private struct RankedApp: Identifiable {
        let app: URL
        var count: Int
        var id: String { app.path }
    }

    /// Apps that can open the most selected rows come first.
    private var changeSelectedMenu: some View {
        let scope = rows.filter { selected.contains($0.id) && results[$0.id] == nil }
        var counts: [String: RankedApp] = [:]
        for row in scope {
            for app in row.candidates { counts[app.path, default: RankedApp(app: app, count: 0)].count += 1 }
        }
        let ranked = counts.values.sorted {
            $0.count != $1.count ? $0.count > $1.count : name($0.app).localizedStandardCompare(name($1.app)) == .orderedAscending
        }
        return Menu {
            ForEach(Array(ranked.prefix(20))) { entry in
                Button {
                    send(scope, to: entry.app)
                } label: {
                    Label {
                        Text(L("\(name(entry.app))（可打开 \(entry.count)/\(scope.count) 项）", "\(name(entry.app)) (opens \(entry.count) of \(scope.count))"))
                    } icon: {
                        Image(nsImage: MenuIcon.app(entry.app))
                    }
                }
            }
            if !ranked.isEmpty { Divider() }
            Button(L("其他应用…", "Other App…")) {
                if let app = ApplicationPicker.choose() { send(scope, to: app) }
            }
        } label: {
            Text(L("将所选改为", "Change Selected To"))
        }
        .fixedSize()
        .disabled(scope.isEmpty)
    }

    private func send(_ scope: [AssignmentRow], to app: URL) {
        for row in scope { picked[row.id] = app }
    }

    // MARK: Rows

    private var list: some View {
        let types = rows.filter { $0.kind == .fileType }
        let links = rows.filter { $0.kind == .urlScheme }
        return List {
            if !types.isEmpty {
                Section(L("文件类型（\(types.count)）", "File Types (\(types.count))")) {
                    ForEach(types) { row($0) }
                }
            }
            if !links.isEmpty {
                Section(L("链接（\(links.count)）", "Links (\(links.count))")) {
                    ForEach(links) { row($0) }
                }
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .overlay {
            if loading {
                ProgressView()
            } else if rows.isEmpty, let source {
                ContentUnavailableView(L("没有需要解除的关联", "Nothing to Remove"), systemImage: "checkmark.circle",
                                       description: Text(L("在 OpenKind 列出的类型和链接中，\(name(source)) 不是任何一项的默认应用。",
                                                           "\(name(source)) isn’t the default for any type or link OpenKind lists.")))
            }
        }
    }

    private func row(_ row: AssignmentRow) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { selected.contains(row.id) },
                set: { if $0 { selected.insert(row.id) } else { selected.remove(row.id) } }))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(model.isApplying || !canSelect(row))
            Group {
                if row.kind == .fileType {
                    TypeIcon(type: row.type, size: 20)
                } else {
                    Image(systemName: "link").foregroundStyle(.secondary)
                }
            }
            .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.label).font(.system(size: 12.5, weight: .semibold, design: .monospaced)).lineLimit(1)
                Text(row.detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
            if source != nil {
                Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                targetMenu(row)
            } else {
                AppLabel(url: row.current, name: row.current.map(name) ?? L("未设置", "Not set"))
                    .font(.system(size: 12))
                    .frame(width: 180, alignment: .leading)
                    .help(L("当前的默认应用", "The current default app"))
            }
            status(row).frame(minWidth: 76, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }

    private func targetMenu(_ row: AssignmentRow) -> some View {
        Menu {
            if let suggestion = row.suggestion {
                Button {
                    picked[row.id] = nil
                } label: {
                    Label { Text(L("推荐：\(name(suggestion))", "Suggested: \(name(suggestion))")) } icon: { Image(nsImage: MenuIcon.app(suggestion)) }
                }
                Divider()
            }
            ForEach(row.candidates, id: \.self) { app in
                Button {
                    choose(app, for: row)
                } label: {
                    Label { Text(name(app)) } icon: { Image(nsImage: MenuIcon.app(app)) }
                }
            }
            if !row.candidates.isEmpty { Divider() }
            Button(L("其他应用…", "Other App…")) {
                if let app = ApplicationPicker.choose() { choose(app, for: row) }
            }
        } label: {
            if let target = target(for: row) {
                Label { Text(name(target)) } icon: { Image(nsImage: MenuIcon.app(target)) }
            } else {
                Text(L("选择应用", "Choose App"))
            }
        }
        .frame(width: 190)
        .disabled(model.isApplying || results[row.id] != nil)
    }

    private func choose(_ app: URL, for row: AssignmentRow) {
        picked[row.id] = app
        if canSelect(row) { selected.insert(row.id) }
    }

    @ViewBuilder private func status(_ row: AssignmentRow) -> some View {
        if let result = results[row.id] {
            Label(result ? L("已更改", "Changed") : L("失败", "Failed"), systemImage: result ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(result ? Theme.green : Theme.red)
        } else if let target = target(for: row) {
            if Associations.sameApp(row.current, target) {
                Pill(text: L("已是默认", "Already Default"), tint: Theme.green)
            } else if !row.declares(target) {
                Pill(text: L("应用未声明", "Not Declared"), tint: Theme.orange)
                    .help(L("macOS 没有把这个应用列为此类型的打开方式，它可能打不开。", "macOS doesn’t list this app for this type; it may not open it."))
            }
        } else {
            Pill(text: L("没有其他应用", "No Other App"), tint: Theme.orange)
                .help(L("没有其他应用登记过此类型，请从“其他应用…”中选择。", "No other app registered this type; pick one with Other App…."))
        }
    }

    // MARK: Footer and actions

    private var footer: some View {
        HStack(spacing: 10) {
            if model.isApplying {
                ProgressView().controlSize(.small)
                if let progress = model.progress {
                    Text(L("\(progress.done)/\(progress.total)", "\(progress.done) of \(progress.total)")).monospacedDigit().foregroundStyle(.secondary)
                }
                Button(L("停止", "Stop")) { model.requestStop() }.disabled(model.stopRequested)
            } else {
                Text(L("已选 \(chosen.count) 项", "\(chosen.count) selected")).foregroundStyle(.secondary)
                if source != nil {
                    Text(L("只包含 OpenKind 列出的类型", "Only types OpenKind lists are included"))
                        .font(.caption).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            Button(L("完成", "Done")) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .disabled(model.isApplying)
            Button(L("更改 \(chosen.count) 项…", "Change \(chosen.count)…")) { confirm = true }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(model.isApplying || chosen.isEmpty)
        }
        .font(.system(size: 12))
    }

    private var confirmation: String {
        let warning = undeclared == 0 ? "" : L("其中 \(undeclared) 项的新应用未声明支持，可能无法正常打开。",
                                               " For \(undeclared) of them the new app doesn’t declare the type and may not open it.")
        let undo = L("之后可以在变更记录中撤销。", " You can undo this in Change History.")
        switch mode {
        case .replace(let app):
            return L("将把 \(chosen.count) 项从 \(name(app)) 改为其他应用。", "\(chosen.count) items will move from \(name(app)) to other apps.") + warning + undo
        case .preset(let guide, _):
            return L("将把 \(chosen.count) 项设为由 \(guide.displayName) 打开。", "\(chosen.count) items will open with \(guide.displayName).") + warning + undo
        }
    }

    private func load() async {
        switch mode {
        case .replace(let app): rows = await model.reassignmentRows(from: app)
        case .preset(let guide, _): rows = await model.presetRows(for: guide)
        }
        // Start with everything that has somewhere sensible to go.
        selected = Set(rows.filter { canSelect($0) && $0.declares(target(for: $0)) }.map(\.id))
        loading = false
    }

    private func apply() {
        let attempted = chosen
        var types: [String: URL] = [:]
        var links: [String: URL] = [:]
        for row in attempted {
            guard let target = target(for: row) else { continue }
            for key in row.keys {
                if row.kind == .fileType { types[key] = target } else { links[key] = target }
            }
        }
        guard !types.isEmpty || !links.isEmpty else { return }
        Task {
            let outcome = await model.assign(types: types, schemes: links)
            let changedTypes = Set(outcome.records.filter { $0.kind == .fileType }.flatMap { [$0.key] + $0.aliases })
            let changedLinks = Set(outcome.records.filter { $0.kind == .urlScheme }.map(\.key))
            let failed = Set(outcome.failed)
            for row in attempted {
                let labels = row.kind == .fileType ? row.keys.map { ".\($0)" } : ["\(row.keys[0]):"]
                let changed = row.kind == .fileType ? row.keys.contains(where: changedTypes.contains) : changedLinks.contains(row.keys[0])
                if changed {
                    results[row.id] = true
                } else if labels.contains(where: failed.contains) {
                    results[row.id] = false
                }
            }
            selected.subtract(results.keys)
        }
    }
}
