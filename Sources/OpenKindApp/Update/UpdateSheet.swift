import OpenKindCore
import SwiftUI

struct UpdateSheet: View {
    @Environment(UpdateController.self) private var updater
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                BrandMark(size: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title3.weight(.semibold))
                    Text(subtitle).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            content
            buttons
        }
        .padding(22)
        .frame(width: 500)
        .frame(minHeight: 180)
        .onAppear {
            // Opened without a check in flight or a release to show.
            if updater.phase == .idle { updater.checkNow() }
        }
    }

    private var title: String {
        switch updater.phase {
        case .idle, .checking: L("检查更新", "Check for Updates")
        case .upToDate: L("OpenKind 已是最新版本", "OpenKind Is Up to Date")
        case .available(let release), .downloading(let release), .installing(let release):
            L("OpenKind \(release.version) 可用", "OpenKind \(release.version) Is Available")
        case .failed: L("无法完成更新", "Update Didn’t Complete")
        }
    }

    private var subtitle: String {
        switch updater.phase {
        case .idle, .checking: L("正在连接 GitHub…", "Contacting GitHub…")
        case .upToDate: L("当前版本 \(updater.currentVersion) 是最新发布的版本。", "Version \(updater.currentVersion) is the latest release.")
        case .available(let release):
            L("当前版本 \(updater.currentVersion)。安装程序会校验下载内容，替换当前的 OpenKind 并重新打开。",
              "You have \(updater.currentVersion). The installer verifies the download, replaces this copy of OpenKind and opens it again.")
                + (release.publishedAt.map { L(" 发布于 \($0.formatted(date: .abbreviated, time: .omitted))。", " Released \($0.formatted(date: .abbreviated, time: .omitted)).") } ?? "")
        case .downloading: L("正在下载并校验安装包…", "Downloading and verifying…")
        case .installing: L("安装程序将退出 OpenKind 并替换为新版本。", "The installer will quit OpenKind and replace it with the new version.")
        case .failed(let message): message
        }
    }

    @ViewBuilder private var content: some View {
        switch updater.phase {
        case .idle, .checking, .downloading, .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                if case .downloading(let release) = updater.phase, release.diskImage.size > 0 {
                    Text(ByteCountFormatter.string(fromByteCount: release.diskImage.size, countStyle: .file))
                        .foregroundStyle(.secondary).monospacedDigit()
                }
            }
        case .available(let release):
            ScrollView {
                ReleaseNotes(text: release.notes)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(height: 220)
            .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            if model.isApplying {
                Label(L("请等正在进行的更改完成后再安装。", "Wait for the current change to finish before installing."), systemImage: "hourglass")
                    .font(.caption).foregroundStyle(Theme.orange)
            }
        case .upToDate, .failed:
            EmptyView()
        }
    }

    @ViewBuilder private var buttons: some View {
        HStack {
            switch updater.phase {
            case .available(let release):
                Button(L("跳过此版本", "Skip This Version")) { updater.skip(release) }
                Button(L("发布页", "Release Page")) { updater.openReleasePage(release) }
                Spacer()
                Button(L("以后", "Later")) { updater.dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("安装并重新打开", "Install and Relaunch")) { updater.install(release) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isApplying)
            case .failed:
                Button(L("发布页", "Release Page")) { updater.openReleasePage(updater.pendingRelease) }
                Spacer()
                Button(L("关闭", "Close")) { updater.dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("重试", "Try Again")) { retry() }.keyboardShortcut(.defaultAction)
            case .upToDate:
                Spacer()
                Button(L("好", "OK")) { updater.dismiss() }.keyboardShortcut(.defaultAction)
            case .idle, .checking, .downloading, .installing:
                Spacer()
                Button(L("关闭", "Close")) { updater.dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(updater.phase != .checking && updater.phase != .idle)
            }
        }
    }

    private func retry() {
        if let release = updater.pendingRelease {
            updater.install(release)
        } else {
            updater.checkNow()
        }
    }
}

/// Renders GitHub release notes: headings, bullets and inline Markdown.
struct ReleaseNotes: View {
    let text: String

    var body: some View {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        VStack(alignment: .leading, spacing: 5) {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(L("此版本没有附带说明。", "This release has no notes.")).foregroundStyle(.secondary)
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                row(line)
            }
        }
        .font(.system(size: 12.5))
        .textSelection(.enabled)
    }

    @ViewBuilder private func row(_ raw: String) -> some View {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty {
            Color.clear.frame(height: 2)
        } else if line.hasPrefix("#") {
            Text(inline(String(line.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces)))
                .font(.system(size: 13, weight: .semibold))
                .padding(.top, 4)
        } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•").foregroundStyle(.secondary)
                Text(inline(String(line.dropFirst(2))))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, raw.hasPrefix("  ") ? 14 : 0)
        } else {
            Text(inline(line)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func inline(_ value: String) -> AttributedString {
        (try? AttributedString(markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(value)
    }
}
