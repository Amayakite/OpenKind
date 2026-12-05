import OpenKindCore
import SwiftUI

struct SchemesView: View {
    @Environment(AppModel.self) private var model
    @State private var sortOrder: [KeyPathComparator<SchemeAssociation>] = []

    var body: some View {
        @Bindable var model = model
        // Built-in schemes keep their curated order until the user sorts.
        let rows = sortOrder.isEmpty ? model.visibleSchemes : model.visibleSchemes.sorted(using: sortOrder)
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "info.circle").foregroundStyle(.secondary)
                Text(L("更改 http 或 https 时，macOS 会请你确认默认浏览器。", "When you change http or https, macOS asks you to confirm the default browser."))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 8)
                if model.schemeSelection.count > 1 {
                    Button(L("更改默认应用…", "Change Default App…")) { model.chooseApp(forSchemes: model.schemeSelection) }
                        .disabled(model.isApplying)
                }
            }
            .font(.system(size: 12))
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
            Table(rows, selection: $model.schemeSelection, sortOrder: $sortOrder) {
                TableColumn(L("协议", "Scheme"), value: \.scheme) { item in
                    HStack(spacing: 7) {
                        Image(systemName: "link").foregroundStyle(.secondary).frame(width: 16)
                        Text(item.label).fontWeight(.medium)
                        if item.isCustom { Pill(text: L("自定义", "Custom")) }
                    }
                }
                .width(min: 110, ideal: 150, max: 240)
                TableColumn(L("用途", "Used For"), value: \.detail) { item in
                    Text(item.detail).foregroundStyle(.secondary).lineLimit(1)
                }
                .width(min: 110, ideal: 200)
                TableColumn(L("默认应用", "Default App"), value: \.appName) { item in
                    AppLabel(url: item.appURL, name: item.appName)
                }
                .width(min: 130, ideal: 220)
            }
            .contextMenu(forSelectionType: String.self) { ids in
                if !ids.isEmpty {
                    Button(L("更改默认应用…", "Change Default App…")) { model.chooseApp(forSchemes: ids) }
                    if ids.count == 1, let item = model.schemes.first(where: { ids.contains($0.id) }), let app = item.appURL {
                        Button(L("在访达中显示 \(item.appName)", "Show \(item.appName) in Finder")) { Associations.revealInFinder(app) }
                    }
                    let custom = Set(model.schemes.filter { ids.contains($0.id) && $0.isCustom }.map(\.scheme))
                    if !custom.isEmpty {
                        Divider()
                        Button(L("从列表移除自定义协议", "Remove Custom Schemes from the List"), role: .destructive) {
                            model.removeCustomSchemes(custom)
                        }
                    }
                }
            } primaryAction: { ids in
                model.chooseApp(forSchemes: ids)
            }
            .overlay {
                if rows.isEmpty { ContentUnavailableView.search(text: model.search) }
            }
            .disabled(model.isApplying)
        }
    }
}
