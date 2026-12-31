import SwiftUI
import ThingsRemindersCore

struct PriorityMatrixView<Editor: View>: View {
    @Bindable var state: AppState
    let sections: [MatrixSection]
    let editor: (TaskDisplayEntry) -> Editor
    @State private var addingTo: TaskPriority?
    @State private var targeted: TaskPriority?
    @State private var hoveredID: String?

    var body: some View {
        let selected = state.selectedReminderIDs.isEmpty ? [] : state.activeSelectedIDs
        GeometryReader { bounds in
            let gap: CGFloat = 12
            let width = max(0, (bounds.size.width - gap) / 2)
            let height = max(0, (bounds.size.height - gap) / 2)
            LazyVGrid(columns: [GridItem(.fixed(width), spacing: gap), GridItem(.fixed(width))], spacing: gap) {
                ForEach(sections) { section in
                    quadrant(section, selected: selected)
                        .frame(width: width, height: height)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(ThingsTheme.toolbarBackground)
        .sheet(item: $addingTo) { priority in
            QuickEntrySheet(state: state, initialPriority: priority)
        }
        .overlay {
            if let item = state.reminder(for: state.expandedReminderID) {
                ZStack {
                    Color.black.opacity(0.12)
                        .onTapGesture { state.saveAndCloseExpandedCard() }
                    ScrollView {
                        editor(TaskDisplayEntry(item: item))
                            .id(item.id)
                            .frame(maxWidth: 620)
                            .padding(18)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func quadrant(_ section: MatrixSection, selected: [String]) -> some View {
        let priority = section.priority
        let tint = color(priority)
        let highlighted = targeted == priority
        let showHistory = state.expandedMatrixHistory.contains(priority)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Text(numeral(priority))
                    .font(.system(size: 11, weight: .bold, design: .serif))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(tint, in: Circle())
                Text(section.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                Text("\(section.open.count)")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Button { addingTo = priority } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("在「\(section.title)」中添加待办")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .help("对应提醒事项优先级「\(priority.displayName)」")
            Divider().padding(.horizontal, 12)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(section.open) { item in
                            let ids = selected.contains(item.id) ? selected : [item.id]
                            row(item, tint: tint)
                                .draggable(DragPayload.tasks(ids).encoded) {
                                    Text(ids.count == 1 ? item.title : "\(ids.count) 项待办")
                                        .lineLimit(1)
                                        .padding(8)
                                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
                                }
                        }
                        if section.historyCount > 0 {
                            Button {
                                if showHistory {
                                    state.expandedMatrixHistory.remove(priority)
                                } else {
                                    state.expandedMatrixHistory.insert(priority)
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: showHistory ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 9, weight: .semibold))
                                    Text("已完成与已取消")
                                    Text("\(section.historyCount)").monospacedDigit()
                                }
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(8)
                            }
                            .buttonStyle(.plain)
                            ForEach(section.history) { item in
                                row(item, tint: tint)
                            }
                        }
                    }
                    .padding(5)
                }
                .appScrollBarStyle(.slimOverlay)
                .overlay {
                    if section.open.isEmpty && section.historyCount == 0 {
                        Text(highlighted ? "松开以更改优先级" : "拖动待办到这里")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .allowsHitTesting(false)
                    }
                }
                .onChange(of: state.selectedReminderID) { _, id in
                    if let id, section.visibleItems.contains(where: { $0.id == id }) {
                        proxy.scrollTo(id)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ThingsTheme.cardBackground, in: shape)
        .overlay {
            shape.fill(tint.opacity(highlighted ? 0.08 : 0))
                .strokeBorder(highlighted ? tint : ThingsTheme.cardBorder, lineWidth: highlighted ? 2 : 1)
                .allowsHitTesting(false)
        }
        .clipShape(shape)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { strings, _ in
            targeted = nil
            guard let raw = strings.first, let payload = DragPayload.parse(raw),
                  case .tasks(let ids) = payload,
                  ids.contains(where: { id in
                      guard let task = state.reminder(for: id), task.priority != priority else { return false }
                      return state.list(for: task.listID)?.allowsContentModifications == true
                  }) else { return false }
            Task { await state.handleDrop(payload, ontoQuadrant: priority) }
            return true
        } isTargeted: { active in
            if active && state.bridge.activeDragKind != .project {
                targeted = priority
            } else if targeted == priority {
                targeted = nil
            }
        }
    }

    private func row(_ item: ReminderItem, tint: Color) -> some View {
        let selected = state.isSelected(item.id)
        let list = state.list(for: item.listID)
        let badge = TaskDateFormatter.badgeText(for: item)
        return HStack(spacing: 8) {
            ThingsCheckbox(isCompleted: item.isCompleted, priority: item.priority, accentColor: tint, size: 15) {
                Task { await state.toggleComplete(id: item.id) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title.isEmpty ? "无标题待办" : item.title)
                    .font(.system(size: 13))
                    .strikethrough(item.isCompleted)
                    .foregroundStyle(item.isCompleted ? .secondary : .primary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let list {
                        Text(list.qualifiedDisplayTitle).foregroundStyle(.secondary)
                    }
                    if let badge {
                        Text(badge.text)
                            .foregroundStyle(badge.isOverdue ? ThingsTheme.overdueRed : .secondary)
                            .layoutPriority(1)
                    }
                }
                .font(.system(size: 10.5))
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(selected ? ThingsTheme.selectedRowBackground : (hoveredID == item.id ? ThingsTheme.hoverRowBackground : .clear),
                    in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .onHover { over in
            if over { hoveredID = item.id } else if hoveredID == item.id { hoveredID = nil }
        }
        .onTapGesture(count: 2) {
            state.selectSingle(id: item.id)
            state.expandedReminderID = item.id
        }
        .onTapGesture {
            let flags = NSEvent.modifierFlags
            if flags.contains(.command) { state.toggleSelection(id: item.id) }
            else if flags.contains(.shift) { state.extendSelection(to: item.id) }
            else { state.selectSingle(id: item.id) }
        }
        .contextMenu {
            Button("展开编辑") {
                state.selectSingle(id: item.id)
                state.expandedReminderID = item.id
            }
            if !item.isCompleted && !item.isCanceled {
                Menu("移动到象限") {
                    ForEach(sections) { destination in
                        Button(destination.title) {
                            let ids = selected ? state.activeSelectedIDs : [item.id]
                            Task { await state.handleDrop(.tasks(ids), ontoQuadrant: destination.priority) }
                        }
                        .disabled(destination.priority == item.priority && (!selected || state.selectedReminderIDs.count == 1))
                    }
                }
            }
        }
        .help(item.title)
    }

    private func color(_ priority: TaskPriority) -> Color {
        switch priority {
        case .high: return ThingsTheme.overdueRed
        case .medium: return .orange
        case .low: return Color(hex: "#5075EB")
        case .none: return Color(hex: "#129C7C")
        }
    }

    private func numeral(_ priority: TaskPriority) -> String {
        switch priority {
        case .high: return "I"
        case .medium: return "II"
        case .low: return "III"
        case .none: return "IV"
        }
    }
}
