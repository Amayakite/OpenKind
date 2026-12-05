import OpenKindCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmClear = false

    var body: some View {
        let batches = model.visibleBatches
        List {
            ForEach(batches) { batch in
                Section {
                    ForEach(batch.records) { record in
                        HistoryRow(record: record)
                    }
                } header: {
                    header(for: batch)
                }
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: false))
        .overlay {
            if batches.isEmpty {
                if model.search.isEmpty {
                    ContentUnavailableView(L("还没有更改记录", "No Changes Yet"), systemImage: "clock.arrow.circlepath",
                                           description: Text(L("在 OpenKind 中更改的默认应用会记录在这里，可以随时撤销。",
                                                               "Defaults you change in OpenKind are listed here and can be undone.")))
                } else {
                    ContentUnavailableView.search(text: model.search)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(role: .destructive) { confirmClear = true } label: {
                    Label(L("清空记录", "Clear History"), systemImage: "trash")
                }
                .help(L("清空变更记录；不会改动默认应用", "Clear the history; your defaults stay as they are"))
                .disabled(model.history.records.isEmpty || model.isApplying)
            }
        }
        .confirmationDialog(L("清空全部变更记录？", "Clear all change history?"), isPresented: $confirmClear) {
            Button(L("清空记录", "Clear History"), role: .destructive) { model.clearHistory() }
        } message: {
            Text(L("清空后将无法从记录中撤销这些更改。当前的默认应用不会改变。", "You won’t be able to undo these changes from the history. Your current defaults won’t change."))
        }
    }

    private func header(for batch: ChangeBatch) -> some View {
        HStack(spacing: 8) {
            Text(sourceTitle(batch.source)).font(.system(size: 12, weight: .semibold))
            Text(batch.date.formatted(date: .abbreviated, time: .shortened))
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Text(L("\(batch.records.count) 项", "\(batch.records.count) items")).font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            let undoable = batch.undoable
            if undoable.count > 1 {
                Button(L("撤销这 \(undoable.count) 项", "Undo These \(undoable.count)")) {
                    Task { await model.undo(undoable) }
                }
                .controlSize(.small)
                .disabled(model.isApplying)
            }
        }
        .textCase(nil)
    }

    private func sourceTitle(_ source: ChangeSource) -> String {
        switch source {
        case .single: L("手动更改", "Changed")
        case .batch: L("批量更改", "Batch Change")
        case .restore: L("从备份恢复", "Restored from Backup")
        case .undo: L("撤销", "Undo")
        }
    }
}

private struct HistoryRow: View {
    @Environment(AppModel.self) private var model
    let record: ChangeRecord

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: record.kind == .fileType ? "doc" : "link")
                .foregroundStyle(.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.displayKey).font(.system(size: 12.5, weight: .medium, design: .monospaced))
                if !record.aliases.isEmpty {
                    Text(L("同时更改 \(record.aliases.map { ".\($0)" }.joined(separator: " "))", "Also \(record.aliases.map { ".\($0)" }.joined(separator: " "))"))
                        .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(minWidth: 110, alignment: .leading)
            HStack(spacing: 6) {
                AppLabel(url: record.previous.map(\.url), name: record.previous?.name ?? L("无", "None"))
                Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                AppLabel(url: record.new.url, name: record.new.name)
            }
            .font(.system(size: 12))
            .opacity(record.isUndone ? 0.55 : 1)
            Spacer(minLength: 8)
            Text(record.date.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            status
                .frame(minWidth: 64, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var status: some View {
        if record.isUndone {
            Pill(text: L("已撤销", "Undone"))
        } else if record.canUndo {
            Button(L("撤销", "Undo")) { Task { await model.undo([record]) } }
                .controlSize(.small)
                .disabled(model.isApplying)
        } else {
            Pill(text: L("不可撤销", "Can’t Undo"))
                .help(L("更改前没有默认应用，macOS 无法清除默认设置。", "There was no default before, and macOS cannot clear a default."))
        }
    }
}
