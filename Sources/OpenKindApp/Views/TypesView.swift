import AppKit
import OpenKindCore
import SwiftUI

struct TypesView: View {
    @Environment(AppModel.self) private var model
    let category: FileCategory?
    @State private var sortOrder = [KeyPathComparator(\FileAssociation.ext)]

    var body: some View {
        @Bindable var model = model
        let rows = model.visibleTypes(in: category).sorted(using: sortOrder)
        VStack(spacing: 0) {
            filterBar(count: rows.count)
            Divider()
            Table(rows, selection: $model.typeSelection, sortOrder: $sortOrder) {
                TableColumn(L("扩展名", "Extension"), value: \.ext) { item in
                    HStack(spacing: 7) {
                        TypeIcon(type: item.type, size: 18)
                        Text(item.label).fontWeight(.medium)
                        if item.isCustom { Pill(text: L("自定义", "Custom")) }
                    }
                }
                .width(min: 100, ideal: 150, max: 240)
                TableColumn(L("类型", "Kind"), value: \.detail) { item in
                    Text(item.detail)
                        .foregroundStyle(item.isRegistered ? Color.secondary : Theme.orange)
                        .lineLimit(1)
                        .help(item.detail)
                }
                .width(min: 110, ideal: 220)
                TableColumn(L("默认应用", "Default App"), value: \.appName) { item in
                    AppLabel(url: item.appURL, name: item.appName)
                }
                .width(min: 130, ideal: 220)
            }
            .contextMenu(forSelectionType: String.self) { ids in
                menu(for: ids)
            } primaryAction: { ids in
                model.chooseApp(forTypes: ids)
            }
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView(L("没有匹配的文件类型", "No matching file types"), systemImage: "doc.text.magnifyingglass",
                                           description: Text(L("换个关键词或显示范围，或添加自定义扩展名。", "Try another search or filter, or add a custom extension.")))
                }
            }
            .disabled(model.isApplying)
        }
        .inspector(isPresented: $model.showInspector) {
            TypeInspector()
                .inspectorColumnWidth(min: 260, ideal: 300, max: 420)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.showInspector.toggle() } label: {
                    Label(L("检查器", "Inspector"), systemImage: "sidebar.trailing")
                }
                .help(L("显示或隐藏检查器（⌃⌘I）", "Show or hide the inspector (⌃⌘I)"))
            }
        }
    }

    private func filterBar(count: Int) -> some View {
        HStack(spacing: 10) {
            ViewThatFits(in: .horizontal) {
                scopePicker.pickerStyle(.segmented).fixedSize()
                scopePicker.pickerStyle(.menu).fixedSize()
            }
            Spacer(minLength: 8)
            if model.typeSelection.count > 1 {
                Text(L("已选 \(model.typeSelection.count) 项", "\(model.typeSelection.count) selected"))
                    .foregroundStyle(.secondary)
                Button(L("更改默认应用…", "Change Default App…")) { model.chooseApp(forTypes: model.typeSelection) }
                    .disabled(model.isApplying)
            } else {
                Text(L("\(count) 种类型", "\(count) types")).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .font(.system(size: 12))
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private var scopePicker: some View {
        @Bindable var model = model
        return Picker(L("显示", "Show"), selection: $model.typeScope) {
            ForEach(TypeScope.allCases) { Text($0.title).tag($0) }
        }
        .labelsHidden()
    }

    @ViewBuilder
    private func menu(for ids: Set<String>) -> some View {
        if !ids.isEmpty {
            let selected = model.items.filter { ids.contains($0.id) }
            Button(ids.count == 1 ? L("更改默认应用…", "Change Default App…") : L("为 \(ids.count) 种类型更改默认应用…", "Change Default App for \(ids.count) Types…")) {
                model.chooseApp(forTypes: ids)
            }
            if selected.count == 1, let item = selected.first, let app = item.appURL {
                Button(L("在访达中显示 \(item.appName)", "Show \(item.appName) in Finder")) { Associations.revealInFinder(app) }
                Button(L("在应用页查看 \(item.appName)", "View \(item.appName) in Applications")) {
                    model.route = .apps
                    model.appSelection = app
                }
            }
            Button(L("拷贝扩展名", "Copy Extensions")) {
                Pasteboard.copy(selected.map(\.label).joined(separator: " "))
            }
            let custom = Set(selected.filter(\.isCustom).map(\.ext))
            if !custom.isEmpty {
                Divider()
                Button(L("从列表移除 \(custom.count) 种自定义类型", "Remove \(custom.count) Custom Types from the List"), role: .destructive) {
                    model.removeCustomExtensions(custom)
                }
            }
        }
    }
}

struct TypeInspector: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let selected = model.selectedTypes
        Group {
            if selected.isEmpty {
                ContentUnavailableView(L("未选择类型", "No Selection"), systemImage: "doc.on.doc",
                                       description: Text(L("在列表中选择一种或多种文件类型。", "Select one or more file types in the list.")))
            } else if selected.count == 1, let item = selected.first {
                SingleTypeInspector(item: item)
            } else {
                MultipleTypeInspector(items: selected)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SingleTypeInspector: View {
    @Environment(AppModel.self) private var model
    let item: FileAssociation
    @State private var candidates: [URL] = []

    var body: some View {
        let shared = model.sharedExtensions(with: item)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    TypeIcon(type: item.type, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.label).font(.title2.weight(.semibold))
                        Text(item.detail).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    InfoRow(label: L("系统类型", "System type"), value: item.type?.identifier ?? "—", monospaced: true)
                    InfoRow(label: L("分类", "Category"), value: item.category.localizedName)
                    if !shared.isEmpty {
                        Label(L("与 \(shared.map { ".\($0)" }.joined(separator: " ")) 共享系统类型，会一起更改。",
                                "Shares its system type with \(shared.map { ".\($0)" }.joined(separator: " ")); they change together."),
                              systemImage: "link")
                            .font(.caption)
                            .foregroundStyle(Theme.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !item.isRegistered {
                        Label(L("macOS 没有登记这个扩展名，更改可能不会生效。", "macOS has not registered this extension, so changes may not stick."),
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(Theme.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: L("打开方式", "Open With"), count: candidates.count)
                    if candidates.isEmpty {
                        Text(L("没有应用向 macOS 登记过此类型。", "No app has registered this type with macOS."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(candidates, id: \.self) { app in
                        candidateRow(app)
                    }
                    Button(L("选择其他应用…", "Choose Another App…")) { model.chooseApp(forTypes: [item.ext]) }
                        .padding(.top, 4)
                }
                .disabled(model.isApplying || item.type == nil)
            }
            .padding(16)
        }
        .task(id: "\(item.ext)|\(item.appURL?.path ?? "")") {
            candidates = item.type.map(Associations.candidates(for:)) ?? []
            if let current = item.appURL, !candidates.contains(where: { Associations.sameApp($0, current) }) {
                candidates.insert(current, at: 0)
            }
        }
    }

    private func candidateRow(_ app: URL) -> some View {
        let isCurrent = item.isHandled(by: app)
        return HStack(spacing: 9) {
            ApplicationIcon(url: app, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(AppReference.displayName(for: app)).font(.system(size: 12.5, weight: isCurrent ? .semibold : .regular)).lineLimit(1)
                Text(app.deletingLastPathComponent().path).font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 4)
            if isCurrent {
                Pill(text: L("当前", "Current"), tint: .accentColor)
            } else {
                Button(L("设为默认", "Make Default")) {
                    Task { await model.setDefault(app, forTypes: [item.ext]) }
                }
                .controlSize(.small)
            }
        }
        .padding(.vertical, 3)
        .contextMenu {
            Button(L("在访达中显示", "Show in Finder")) { Associations.revealInFinder(app) }
        }
    }
}

private struct MultipleTypeInspector: View {
    @Environment(AppModel.self) private var model
    let items: [FileAssociation]

    private struct AppGroup: Identifiable {
        let id: String
        let app: URL?
        let name: String
        let count: Int
    }

    private var groups: [AppGroup] {
        Dictionary(grouping: items) { $0.appURL?.path ?? "" }
            .map { key, members in AppGroup(id: key, app: members[0].appURL, name: members[0].appName, count: members.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let custom = Set(items.filter(\.isCustom).map(\.ext))
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("已选择 \(items.count) 种类型", "\(items.count) Types Selected")).font(.title3.weight(.semibold))
                    Text(items.prefix(24).map(\.label).joined(separator: " ") + (items.count > 24 ? " …" : ""))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(L("为所选类型选择应用…", "Choose an App for These Types…")) { model.chooseApp(forTypes: Set(items.map(\.ext))) }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isApplying)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: L("当前默认应用", "Current Defaults"))
                    ForEach(groups) { group in
                        HStack {
                            AppLabel(url: group.app, name: group.name, size: 20)
                            Spacer()
                            Text("\(group.count)").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
                if !custom.isEmpty {
                    Divider()
                    Button(L("从列表移除 \(custom.count) 种自定义类型", "Remove \(custom.count) Custom Types"), role: .destructive) {
                        model.removeCustomExtensions(custom)
                    }
                }
            }
            .padding(16)
        }
    }
}
