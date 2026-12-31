import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ThingsRemindersCore

struct WeeklyExportSheet: View {
    let state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var options = WeeklyMarkdownReport.Options(year: Calendar(identifier: .gregorian).component(.year, from: Date()))
    @State private var feedback = ""
    @State private var failed = false

    var body: some View {
        let report = WeeklyMarkdownReport(items: state.reminders, lists: state.lists, options: options)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                Text("按周导出 Markdown").font(.system(size: 19, weight: .semibold))
                Spacer()
                Text("\(report.weekCount) 周 · \(report.count) 项任务 · 已完成 \(report.completedCount) 项")
                    .font(.system(size: 13).monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .frame(height: 66)
            Divider()
            HStack(spacing: 0) {
                exportOptions
                Divider()
                preview(report)
            }
            Divider()
            footer(report)
        }
        .frame(width: 752, height: 548)
        .background(ThingsTheme.canvasBackground)
        .onChange(of: options) { _, _ in feedback = "" }
    }

    private var exportOptions: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("导出范围").font(.headline)
            VStack(spacing: 12) {
                HStack(spacing: 0) {
                    yearButton("上一年", icon: "chevron.left", delta: -1)
                    Text("\(String(options.year)) 年")
                        .font(.system(size: 15, weight: .medium).monospacedDigit())
                        .frame(maxWidth: .infinity)
                    yearButton("下一年", icon: "chevron.right", delta: 1)
                }
                .background(ThingsTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2)))
                selectionMenu("周期", value: options.period.rawValue) {
                    Picker("周期", selection: $options.period) {
                        ForEach(WeeklyMarkdownReport.Period.allCases, id: \.self) { period in
                            Text(period.rawValue).tag(period)
                        }
                    }
                }
                let listName = options.listID.flatMap { state.list(for: $0)?.qualifiedDisplayTitle }
                selectionMenu("清单", value: listName ?? "全部清单") {
                    Picker("清单", selection: $options.listID) {
                        Text("全部清单").tag(nil as String?)
                        ForEach(state.lists) { list in
                            Text(list.qualifiedDisplayTitle).tag(Optional(list.id))
                        }
                    }
                }
            }
            .padding(.top, 14)
            Divider().padding(.vertical, 17)
            Text("包含内容").font(.headline).padding(.bottom, 8)
            option("备注与检查项", isOn: $options.includeNotes)
            option("具体时间", isOn: $options.includeTimes)
            option("已排期的待办", isOn: $options.includePending)
            option("已取消的任务", isOn: $options.includeCanceled)
            Spacer(minLength: 0)
        }
        .font(.system(size: 14))
        .padding(.horizontal, 22)
        .padding(.vertical, 20)
        .frame(width: 250)
        .background(ThingsTheme.sidebarBackground)
    }

    private func selectionMenu<Content: View>(_ title: String, value: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title).fixedSize()
            Spacer(minLength: 0)
            Menu {
                content().pickerStyle(.inline).labelsHidden()
            } label: {
                HStack(spacing: 6) {
                    Text(value).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .frame(width: 154, height: 32)
                .background(ThingsTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2)))
                .contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .accessibilityLabel(title).accessibilityValue(value)
            .help(value)
        }
    }

    private func option(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { isOn.wrappedValue.toggle() }
                .accessibilityHidden(true)
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch)
        }
        .frame(height: 39)
    }

    private func yearButton(_ title: String, icon: String, delta: Int) -> some View {
        Button { options.year += delta } label: {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
                .frame(width: 38, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!(1900...9999).contains(options.year + delta))
        .help(title).accessibilityLabel(title)
    }

    private func preview(_ report: WeeklyMarkdownReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("预览").font(.headline)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    let copied = NSPasteboard.general.setString(report.markdown, forType: .string)
                    failed = !copied
                    feedback = copied ? "已复制 Markdown" : "复制失败"
                } label: {
                    Label("复制", systemImage: "doc.on.doc")
                }
                .disabled(report.count == 0 || state.isLoading)
            }
            ScrollView {
                if report.count > 0 {
                    // Keep file maintenance markers in saved and copied Markdown only.
                    Text(verbatim: report.markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                        .filter { !$0.hasPrefix("<!-- ThingsReminders weekly ") }
                        .joined(separator: "\n"))
                        .font(.system(size: 14)).lineSpacing(5).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(18)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.secondary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.14)))
            .overlay {
                if report.count == 0 {
                    Label("所选范围内没有任务", systemImage: "doc.text")
                        .foregroundStyle(.secondary)
                }
            }
            .id(options.period.rawValue + String(options.year) + (options.listID ?? ""))
            if report.missingCompletionCount > 0 {
                Label("\(report.missingCompletionCount) 项缺少完成时间，已跳过", systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 20).padding(.bottom, 22)
    }

    private func footer(_ report: WeeklyMarkdownReport) -> some View {
        HStack(spacing: 12) {
            Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            if !feedback.isEmpty {
                Text(feedback).font(.callout).foregroundStyle(failed ? Color.red : Color.secondary)
                    .lineLimit(2).help(feedback)
            }
            Spacer(minLength: 0)
            Group {
                if options.period == .year {
                    Button("更新已有年报…") { save(report, update: true) }
                        .help("只更新自动生成区域，保留区域外的手写总结")
                }
                Button("另存为…") { save(report, update: false) }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
            .disabled(report.count == 0 || state.isLoading)
        }
        .controlSize(.large)
        .padding(.horizontal, 24)
        .frame(height: 70)
    }

    private func save(_ report: WeeklyMarkdownReport, update: Bool) {
        do {
            let panel: NSSavePanel = update ? NSOpenPanel() : NSSavePanel()
            panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
            if !update {
                panel.nameFieldStringValue = report.title.replacingOccurrences(of: "/", with: "-") + ".md"
            }
            panel.prompt = update ? "选择年报" : "保存"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            if update {
                let original = try Data(contentsOf: url)
                guard let text = String(data: original, encoding: .utf8) else {
                    throw WeeklyMarkdownReport.UpdateError.invalidFile
                }
                let result = try report.updating(text)
                let alert = NSAlert()
                alert.messageText = "更新「\(url.lastPathComponent)」？"
                alert.informativeText = "自动区域将替换为本次预览的 \(report.count) 项记录，区域内的手动编辑也会被替换。区域外的内容将保留。"
                alert.addButton(withTitle: "更新记录")
                alert.addButton(withTitle: "取消")
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                guard try Data(contentsOf: url) == original else {
                    failed = true
                    feedback = "文件已在其他地方修改，请重新选择文件。"
                    return
                }
                try Data(result.utf8).write(to: url, options: .atomic)
            } else {
                guard !FileManager.default.fileExists(atPath: url.path) else {
                    failed = true
                    feedback = "为保护手写内容，请另选新文件名，或使用「更新已有年报」。"
                    return
                }
                try Data(report.markdown.utf8).write(to: url, options: .withoutOverwriting)
            }
            failed = false
            feedback = "已保存至 \(url.lastPathComponent)"
        } catch {
            failed = true
            feedback = error.localizedDescription
        }
    }
}
