import AppKit
import OpenKindCore
import SwiftUI

/// Common Mac apps by task: what each is good for, which files people give
/// it, and a way to make it the default for them.
struct GuideView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(GuidePreferences.installedOnly) private var installedOnly = false
    @AppStorage(GuidePreferences.hideTips) private var hideTips = false
    @State private var category: GuideCategory?

    private struct GuideSection: Identifiable {
        let category: GuideCategory
        let apps: [GuideApp]
        var id: String { category.id }
    }

    var body: some View {
        let term = model.search.trimmingCharacters(in: .whitespacesAndNewlines)
        let sections = GuideCategory.allCases
            .filter { category == nil || $0 == category }
            .compactMap { category -> GuideSection? in
                let apps = AppGuide.apps(in: category).filter { guide in
                    (!installedOnly || model.guideLocations[guide.id] != nil) && (term.isEmpty || guide.matches(term))
                }
                return apps.isEmpty ? nil : GuideSection(category: category, apps: apps)
            }
        VStack(spacing: 0) {
            filterBar
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    if !hideTips && category == nil && term.isEmpty {
                        TipsCard { hideTips = true }
                    }
                    ForEach(sections) { section in
                        sectionView(section)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .overlay {
                if sections.isEmpty {
                    if term.isEmpty {
                        ContentUnavailableView(L("这一类还没有已安装的应用", "No Installed Apps Here"), systemImage: "square.stack.3d.up.slash",
                                               description: Text(L("关闭“只看已安装”可以看到推荐的应用。", "Turn off Installed Only to see suggestions.")))
                    } else {
                        ContentUnavailableView.search(text: term)
                    }
                }
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            Picker(L("分类", "Category"), selection: $category) {
                Text(L("全部分类", "All Categories")).tag(GuideCategory?.none)
                Divider()
                ForEach(GuideCategory.allCases) { Text($0.title).tag(GuideCategory?.some($0)) }
            }
            .labelsHidden()
            .fixedSize()
            Toggle(L("只看已安装", "Installed Only"), isOn: $installedOnly)
                .toggleStyle(.checkbox)
            Spacer(minLength: 8)
            if hideTips {
                Button(L("显示提示", "Show Tips")) { hideTips = false }
                    .buttonStyle(.link)
            }
            Text(L("已安装 \(model.installedGuideCount)/\(AppGuide.apps.count)", "\(model.installedGuideCount) of \(AppGuide.apps.count) installed"))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(.system(size: 12))
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private func sectionView(_ section: GuideSection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(section.category.title, systemImage: section.category.symbol)
                .font(.title3.weight(.semibold))
            Text(section.category.advice)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 720, alignment: .leading)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300, maximum: 560), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                ForEach(section.apps) { GuideCard(guide: $0) }
            }
        }
    }
}

private struct GuideCard: View {
    @Environment(AppModel.self) private var model
    let guide: GuideApp

    private static let chipLimit = 12

    var body: some View {
        let location = model.guideLocations[guide.id]
        let coverage = model.coverage(of: guide, at: location)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                icon(location)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(guide.displayName).font(.headline).lineLimit(1)
                        Pill(text: guide.cost.title, tint: guide.cost == .builtIn ? .accentColor : .secondary)
                    }
                    status(location: location, coverage: coverage)
                }
                Spacer(minLength: 0)
                if location != nil || guide.website != nil {
                    moreMenu(location)
                }
            }
            Text(guide.summary)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            keys
            Spacer(minLength: 0)
            actions(location: location, coverage: coverage)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .cardStyle()
    }

    @ViewBuilder private func icon(_ location: URL?) -> some View {
        if let location {
            ApplicationIcon(url: location, size: 40)
        } else {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.subtleFill)
                .frame(width: 40, height: 40)
                .overlay {
                    Image(systemName: guide.categories.first?.symbol ?? "app")
                        .font(.system(size: 17))
                        .foregroundStyle(.tertiary)
                }
        }
    }

    @ViewBuilder private func status(location: URL?, coverage: (done: Int, total: Int)) -> some View {
        if location == nil {
            Text(L("未安装", "Not installed")).font(.caption).foregroundStyle(.tertiary)
        } else if coverage.total == 0 {
            Text(L("已安装", "Installed")).font(.caption).foregroundStyle(.secondary)
        } else {
            HStack(spacing: 4) {
                Image(systemName: coverage.done == coverage.total ? "checkmark.circle.fill" : "checkmark.circle")
                    .foregroundStyle(coverage.done == 0 ? Color.secondary : Theme.green)
                Text(L("已安装 · 默认打开 \(coverage.done)/\(coverage.total) 项", "Installed · Default for \(coverage.done) of \(coverage.total)"))
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
        }
    }

    private var keys: some View {
        let all = guide.extensions.map { (text: ".\($0)", link: false) } + guide.schemes.map { (text: "\($0):", link: true) }
        return FlowLayout(spacing: 5) {
            ForEach(Array(all.prefix(Self.chipLimit).enumerated()), id: \.offset) { _, key in
                KeyChip(text: key.text, tint: key.link ? Theme.green : .accentColor)
            }
            if all.count > Self.chipLimit {
                KeyChip(text: "+\(all.count - Self.chipLimit)", tint: .secondary)
                    .help(all.dropFirst(Self.chipLimit).map { $0.text }.joined(separator: " "))
            }
        }
    }

    @ViewBuilder private func actions(location: URL?, coverage: (done: Int, total: Int)) -> some View {
        HStack(spacing: 8) {
            if location != nil {
                if coverage.total > 0 {
                    Button(coverage.done == coverage.total ? L("查看关联…", "Review…") : L("设为默认…", "Make Default…")) {
                        model.presentPreset(guide)
                    }
                    .disabled(model.isApplying)
                }
            } else if let website = guide.website {
                Button(L("获取…", "Get…")) { NSWorkspace.shared.open(website) }
                    .help(website.absoluteString)
            }
            Spacer()
        }
        .controlSize(.small)
    }

    private func moreMenu(_ location: URL?) -> some View {
        Menu {
            if let location {
                Button(L("在访达中显示", "Show in Finder")) { Associations.revealInFinder(location) }
                if model.apps.contains(where: { $0.url == location }) {
                    Button(L("在应用页查看", "View in Applications")) {
                        model.route = .apps
                        model.appSelection = location
                    }
                }
            }
            if let website = guide.website {
                Button(L("访问网站", "Visit Website")) { NSWorkspace.shared.open(website) }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L("更多", "More"))
    }
}

private struct TipsCard: View {
    let onHide: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L("使用提示", "Tips"), systemImage: "lightbulb").font(.headline)
                Spacer()
                Button(L("隐藏", "Hide"), action: onHide)
                    .buttonStyle(.link)
                    .font(.caption)
            }
            tip("cursorarrow.click.2", L("在“文件类型”中按住 ⌘ 或 ⇧ 多选，再按 ⌘E，一次为它们选好应用。",
                                         "In File Types, select several rows with ⌘ or ⇧, then press ⌘E to choose one app for all of them."))
            tip("arrow.down.doc", L("把文件拖进窗口，直接为这种文件选择打开方式；拖入应用会把它加入应用列表。",
                                    "Drag a file into the window to choose how that kind of file opens. Drag in an app to add it to the list."))
            tip("arrow.uturn.backward", L("不想再用某个应用打开文件？在“应用”中选中它，点“解除关联…”，把它的默认项一次交给其他应用。",
                                          "Want an app to stop opening your files? Select it in Applications and choose Remove Defaults… to hand everything to other apps at once."))
            tip("clock.arrow.circlepath", L("每次更改都记在“变更记录”中，可以随时撤销。", "Every change is kept in Change History, where you can undo it."))
        }
        .cardStyle()
    }

    private func tip(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Color.accentColor).frame(width: 18)
        }
        .font(.callout)
    }
}
