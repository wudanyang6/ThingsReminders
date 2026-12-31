import AppKit
import SwiftUI
import ThingsRemindersCore

struct QuickFindOverlay: View {
    @Bindable var state: AppState
    @Environment(\.openWindow) private var openWindow
    @State private var query = ""
    @State private var filter = QuickFindFilter()
    @State private var highlightedIndex = 0
    @State private var keyboardScrollToken = UUID()

    var body: some View {
        let results = state.quickFindResults(query: query, filter: filter)

        ZStack {
            Color.black.opacity(0.24)
                .ignoresSafeArea()
                .onTapGesture {
                    state.isQuickFindPresented = false
                }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(ThingsTheme.accentBlue)

                    IMEAwareTextField(
                        text: $query,
                        placeholder: filter.isActive ? "在筛选结果中搜索…" : "快速查找列表、标签或待办事项…",
                        font: .systemFont(ofSize: 15),
                        autoFocus: true,
                        selectAllOnFocus: false,
                        onSubmit: {
                            if results.indices.contains(highlightedIndex) {
                                state.activateQuickFindMatch(results[highlightedIndex])
                            }
                        },
                        onCancel: {
                            state.isQuickFindPresented = false
                        },
                        onMoveUp: {
                            if !results.isEmpty {
                                highlightedIndex = max(0, highlightedIndex - 1)
                                keyboardScrollToken = UUID()
                            }
                        },
                        onMoveDown: {
                            if !results.isEmpty {
                                highlightedIndex = min(results.count - 1, highlightedIndex + 1)
                                keyboardScrollToken = UUID()
                            }
                        }
                    )

                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                Divider().background(ThingsTheme.hairline)

                filterBar
                Divider().background(ThingsTheme.hairline)

                if results.isEmpty {
                    Text("没有找到匹配的结果")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(results.enumerated()), id: \.element.id) { index, match in
                                    matchRow(match, isHighlighted: index == highlightedIndex)
                                        .id(match.id)
                                        .onTapGesture {
                                            state.activateQuickFindMatch(match)
                                        }
                                        .onHover { hovering in
                                            if hovering {
                                                highlightedIndex = index
                                            }
                                        }
                                        .contextMenu {
                                            if case .destination(let dest, _, _, _, _) = match {
                                                Button("在新窗口中打开") {
                                                    openWindow(id: "main", value: WindowOpenRequest(destination: dest))
                                                    state.isQuickFindPresented = false
                                                }
                                            }
                                        }
                                }
                            }
                            .padding(8)
                            .appScrollBarStyle(.slimOverlay)
                        }
                        .frame(maxHeight: 340)
                        .onChange(of: keyboardScrollToken) { _, _ in
                            if results.indices.contains(highlightedIndex) {
                                proxy.scrollTo(results[highlightedIndex].id, anchor: .center)
                            }
                        }
                        .onChange(of: filter) { _, _ in
                            if let first = results.first { proxy.scrollTo(first.id, anchor: .top) }
                        }
                        .onChange(of: query) { _, _ in
                            highlightedIndex = 0
                            if let first = results.first {
                                proxy.scrollTo(first.id, anchor: .top)
                            }
                        }
                    }
                }

                Divider().background(ThingsTheme.hairline)

                HStack {
                    Text("↑↓ 选择 · Return 打开 · Esc 关闭")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    if filter.isActive {
                        Text("\(results.count) 项活跃待办")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }
            .frame(width: 520)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(ThingsTheme.cardBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(ThingsTheme.cardBorder, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.24), radius: 28, x: 0, y: 12)
            )
            .padding(.top, 90)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .onChange(of: filter) { _, _ in highlightedIndex = 0 }
        .onAppear {
            if !state.quickFindInitialQuery.isEmpty {
                query = state.quickFindInitialQuery
                state.quickFindInitialQuery = ""
            }
            highlightedIndex = 0
        }
        .onExitCommand {
            state.isQuickFindPresented = false
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            Picker("日期", selection: $filter.schedule) {
                ForEach(QuickFindFilter.Schedule.allCases, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .frame(width: 100)
            .help("按排期筛选。未来七天从明天开始计算")
            Picker("优先级", selection: $filter.priority) {
                Text("全部优先级").tag(nil as TaskPriority?)
                ForEach(TaskPriority.allCases) { priority in
                    Text(priority == .none ? "无优先级" : "\(priority.displayName)优先级").tag(Optional(priority))
                }
            }
            .frame(width: 110)
            Picker("标签", selection: $filter.tag) {
                Text("全部标签").tag(nil as String?)
                ForEach(state.allKnownTags, id: \.self) { tag in
                    Text("#\(tag)").tag(Optional(tag))
                }
            }
            .frame(maxWidth: 145)
            Spacer(minLength: 0)
            Button("重置") { filter = QuickFindFilter() }
                .buttonStyle(.link)
                .disabled(!filter.isActive)
        }
        .labelsHidden()
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private func matchRow(_ match: QuickFindMatch, isHighlighted: Bool) -> some View {
        HStack(spacing: 10) {
            switch match {
            case .destination(let dest, let title, let subtitle, let colorHex, let systemImage):
                if case .project(let listID) = dest {
                    let progress = state.listProgress(for: listID)
                    CircularProgressPie(
                        completed: progress.completed,
                        total: progress.total,
                        color: Color(hex: colorHex),
                        size: 14,
                        isDecorative: true
                    )
                    .frame(width: 20)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color(hex: colorHex))
                        .frame(width: 20)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if isHighlighted {
                    Button {
                        openWindow(id: "main", value: WindowOpenRequest(destination: dest))
                        state.isQuickFindPresented = false
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "macwindow.badge.plus")
                                .font(.system(size: 10.5))
                            Text("新窗口")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.secondary.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .help("在新窗口中打开")
                }

            case .tag(let tag, let count):
                Image(systemName: "tag.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(ThingsTheme.accentBlue)
                    .frame(width: 20)
                Text("#\(tag)")
                    .font(.system(size: 13.5))
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(count) 项")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

            case .reminder(let item, let listTitle, let listColorHex):
                Image(systemName: item.isCompleted ? "checkmark.square.fill" : "square")
                    .font(.system(size: 13.5))
                    .foregroundStyle(item.isCompleted ? Color(hex: listColorHex) : .secondary)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title.isEmpty ? "无标题待办" : item.title)
                        .font(.system(size: 13.5))
                        .foregroundStyle(item.isCompleted ? .secondary : .primary)
                        .strikethrough(item.isCompleted)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color(hex: listColorHex))
                            .frame(width: 6, height: 6)
                        Text(listTitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if filter.isActive {
                    Text(item.priority.symbolText)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    if let badge = TaskDateFormatter.badgeText(for: item) {
                        Text(badge.text)
                            .font(.system(size: 11))
                            .foregroundStyle(badge.isOverdue ? ThingsTheme.overdueRed : .secondary)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHighlighted ? ThingsTheme.selectedRowBackground : Color.clear)
        )
        .contentShape(Rectangle())
    }
}
