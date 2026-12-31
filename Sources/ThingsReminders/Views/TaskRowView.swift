import AppKit
import SwiftUI
import ThingsRemindersCore

struct TaskRowView: View {
    let item: ReminderItem
    let parentList: ReminderList?
    let showListName: Bool
    let isSelected: Bool
    let isExpanded: Bool
    let isDimmed: Bool
    let allLists: [ReminderList]
    let knownTags: [String]
    var dragPayloadIDs: [String] = []
    var commitExpandedTrigger: UUID? = nil
    var checklistAddTrigger: UUID? = nil
    var subtaskAddTrigger: UUID? = nil
    var nestingDepth: Int = 0
    var dateContext: TaskDateFormatter.DateContext? = nil
    var parentBreadcrumbTitle: String? = nil
    var subtaskProgress: (completed: Int, total: Int) = (0, 0)
    var isSubtasksCollapsed: Bool = false
    var subtasks: [ReminderItem] = []
    let onSelect: () -> Void
    var onToggleSelect: () -> Void = {}
    var onRangeSelect: () -> Void = {}
    let onExpand: () -> Void
    let onCollapseAndSave: (ReminderItem) -> Void
    let onToggleComplete: () -> Void
    var onCancelTask: () -> Void = {}
    let onDelete: () -> Void
    let onMove: (String) -> Void
    var onMoveToInbox: (() -> Void)? = nil
    var onConvertToProject: ((ReminderItem) -> Void)? = nil
    var onToggleSubtasksCollapsed: (() -> Void)? = nil
    var onCreateSubtask: ((String) -> Void)? = nil
    var onToggleSubtaskComplete: ((String) -> Void)? = nil
    var onOpenSubtask: ((String) -> Void)? = nil
    var onDetachSubtask: ((String) -> Void)? = nil
    var onDeleteSubtask: ((String) -> Void)? = nil
    var onDetachFromParent: (() -> Void)? = nil
    var onNavigateToParent: (() -> Void)? = nil
    var onRequestAddSubtask: (() -> Void)? = nil
    var onDragStart: (() -> Void)? = nil
    var onPopoverStateChange: ((Bool) -> Void)? = nil

    @State private var recognizesDate: Bool
    @State private var draft: ReminderItem
    @State private var showWhenPopover = false
    @State private var showTagsPopover = false
    @State private var showChecklistSection = false
    @State private var newChecklistTitle = ""
    @State private var showSubtasksSection = false
    @State private var newSubtaskTitle = ""
    @State private var newTagText = ""
    @State private var showURLEditor = false
    @State private var urlDraftText = ""
    @State private var urlValidationError: String?
    @State private var isHovered = false
    @State private var hasCommittedOnCollapse = false
    @State private var openedForChecklist = false
    @State private var focusChecklistOnAppear = false
    @State private var checklistFocusToken = UUID()
    @State private var handledChecklistTrigger: UUID?
    @State private var openedForSubtask = false
    @State private var focusSubtaskOnAppear = false
    @State private var subtaskFocusToken = UUID()
    @State private var handledSubtaskTrigger: UUID?
    @State private var lastTapTime: TimeInterval = 0

    init(
        item: ReminderItem,
        parentList: ReminderList?,
        showListName: Bool,
        isSelected: Bool,
        isExpanded: Bool,
        isNewEntry: Bool,
        isDimmed: Bool,
        allLists: [ReminderList],
        knownTags: [String],
        dragPayloadIDs: [String] = [],
        commitExpandedTrigger: UUID? = nil,
        checklistAddTrigger: UUID? = nil,
        subtaskAddTrigger: UUID? = nil,
        nestingDepth: Int = 0,
        dateContext: TaskDateFormatter.DateContext? = nil,
        parentBreadcrumbTitle: String? = nil,
        subtaskProgress: (completed: Int, total: Int) = (0, 0),
        isSubtasksCollapsed: Bool = false,
        subtasks: [ReminderItem] = [],
        onSelect: @escaping () -> Void,
        onToggleSelect: @escaping () -> Void = {},
        onRangeSelect: @escaping () -> Void = {},
        onExpand: @escaping () -> Void,
        onCollapseAndSave: @escaping (ReminderItem) -> Void,
        onToggleComplete: @escaping () -> Void,
        onCancelTask: @escaping () -> Void = {},
        onDelete: @escaping () -> Void,
        onMove: @escaping (String) -> Void,
        onMoveToInbox: (() -> Void)? = nil,
        onConvertToProject: ((ReminderItem) -> Void)? = nil,
        onToggleSubtasksCollapsed: (() -> Void)? = nil,
        onCreateSubtask: ((String) -> Void)? = nil,
        onToggleSubtaskComplete: ((String) -> Void)? = nil,
        onOpenSubtask: ((String) -> Void)? = nil,
        onDetachSubtask: ((String) -> Void)? = nil,
        onDeleteSubtask: ((String) -> Void)? = nil,
        onDetachFromParent: (() -> Void)? = nil,
        onNavigateToParent: (() -> Void)? = nil,
        onRequestAddSubtask: (() -> Void)? = nil,
        onDragStart: (() -> Void)? = nil,
        onPopoverStateChange: ((Bool) -> Void)? = nil
    ) {
        self.item = item
        self.parentList = parentList
        self.showListName = showListName
        self.isSelected = isSelected
        self.isExpanded = isExpanded
        self.isDimmed = isDimmed
        self.allLists = allLists
        self.knownTags = knownTags
        self.dragPayloadIDs = dragPayloadIDs
        self.commitExpandedTrigger = commitExpandedTrigger
        self.checklistAddTrigger = checklistAddTrigger
        self.subtaskAddTrigger = subtaskAddTrigger
        self.nestingDepth = nestingDepth
        self.dateContext = dateContext
        self.parentBreadcrumbTitle = parentBreadcrumbTitle
        self.subtaskProgress = subtaskProgress
        self.isSubtasksCollapsed = isSubtasksCollapsed
        self.subtasks = subtasks
        self.onSelect = onSelect
        self.onToggleSelect = onToggleSelect
        self.onRangeSelect = onRangeSelect
        self.onExpand = onExpand
        self.onCollapseAndSave = onCollapseAndSave
        self.onToggleComplete = onToggleComplete
        self.onCancelTask = onCancelTask
        self.onDelete = onDelete
        self.onMove = onMove
        self.onMoveToInbox = onMoveToInbox
        self.onConvertToProject = onConvertToProject
        self.onToggleSubtasksCollapsed = onToggleSubtasksCollapsed
        self.onCreateSubtask = onCreateSubtask
        self.onToggleSubtaskComplete = onToggleSubtaskComplete
        self.onOpenSubtask = onOpenSubtask
        self.onDetachSubtask = onDetachSubtask
        self.onDeleteSubtask = onDeleteSubtask
        self.onDetachFromParent = onDetachFromParent
        self.onNavigateToParent = onNavigateToParent
        self.onRequestAddSubtask = onRequestAddSubtask
        self.onDragStart = onDragStart
        self.onPopoverStateChange = onPopoverStateChange
        _recognizesDate = State(initialValue: isNewEntry)
        _draft = State(initialValue: item)
        _showChecklistSection = State(initialValue: isExpanded && !item.checklist.isEmpty)
        _showSubtasksSection = State(initialValue: isExpanded && !subtasks.isEmpty)
        _urlDraftText = State(initialValue: isExpanded ? (item.url?.absoluteString ?? "") : "")
        _handledChecklistTrigger = State(initialValue: checklistAddTrigger)
        _handledSubtaskTrigger = State(initialValue: subtaskAddTrigger)
    }

    var body: some View {
        Group {
            if isExpanded {
                expandedCard
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            } else {
                collapsedRow
                    .opacity(isDimmed ? 0.45 : 1.0)
                    .animation(.easeOut(duration: 0.16), value: isDimmed)
            }
        }
        .onChange(of: item) { _, newValue in
            if !isExpanded {
                draft = newValue
            }
        }
        .onChange(of: isExpanded) { oldValue, newValue in
            if newValue {
                recognizesDate = false
                hasCommittedOnCollapse = false
                draft = item
                urlDraftText = item.url?.absoluteString ?? ""
                urlValidationError = nil
                showURLEditor = false
                if checklistAddTrigger != nil && checklistAddTrigger != handledChecklistTrigger {
                    handledChecklistTrigger = checklistAddTrigger
                    openedForChecklist = true
                    showChecklistSection = true
                    focusChecklistOnAppear = true
                    if newChecklistTitle.isEmpty {
                        checklistFocusToken = UUID()
                    }
                } else {
                    openedForChecklist = false
                    focusChecklistOnAppear = false
                    showChecklistSection = !item.checklist.isEmpty
                }
                if subtaskAddTrigger != nil && subtaskAddTrigger != handledSubtaskTrigger {
                    handledSubtaskTrigger = subtaskAddTrigger
                    openedForSubtask = true
                    showSubtasksSection = true
                    focusSubtaskOnAppear = true
                    if newSubtaskTitle.isEmpty {
                        subtaskFocusToken = UUID()
                    }
                } else {
                    openedForSubtask = false
                    focusSubtaskOnAppear = false
                    showSubtasksSection = !subtasks.isEmpty
                }
            } else if oldValue && !newValue {
                openedForChecklist = false
                focusChecklistOnAppear = false
                openedForSubtask = false
                focusSubtaskOnAppear = false
                if showWhenPopover || showTagsPopover {
                    showWhenPopover = false
                    showTagsPopover = false
                    onPopoverStateChange?(false)
                }
                commitDraftIfNeeded()
            }
        }
        .onChange(of: commitExpandedTrigger) { _, _ in
            if isExpanded {
                commitAndCollapse()
            }
        }
        .onChange(of: checklistAddTrigger) { _, newTrigger in
            guard newTrigger != nil else { return }
            if isExpanded {
                handledChecklistTrigger = newTrigger
                openedForChecklist = true
                showChecklistSection = true
                focusChecklistOnAppear = true
                if newChecklistTitle.isEmpty {
                    checklistFocusToken = UUID()
                }
            } else {
                // Keep non-expanded rows synced so double-clicking them later still auto-focuses title.
                handledChecklistTrigger = newTrigger
            }
        }
        .onChange(of: subtaskAddTrigger) { _, newTrigger in
            guard newTrigger != nil else { return }
            if isExpanded {
                handledSubtaskTrigger = newTrigger
                openedForSubtask = true
                showSubtasksSection = true
                focusSubtaskOnAppear = true
                if newSubtaskTitle.isEmpty {
                    subtaskFocusToken = UUID()
                }
            } else {
                handledSubtaskTrigger = newTrigger
            }
        }
        .onChange(of: showWhenPopover) { _, _ in
            onPopoverStateChange?(showWhenPopover || showTagsPopover)
        }
        .onChange(of: showTagsPopover) { _, _ in
            onPopoverStateChange?(showWhenPopover || showTagsPopover)
        }
        .onDisappear {
            if showWhenPopover || showTagsPopover {
                onPopoverStateChange?(false)
            }
        }
    }

    // MARK: - Collapsed Row

    private var collapsedRow: some View {
        let effectivePayloadIDs = dragPayloadIDs.isEmpty ? [item.id] : dragPayloadIDs
        let parentColor = parentList.map { Color(hex: $0.colorHex) }
        let displayTags = item.displayTags
        let hasNotes = item.notesBody.contains(where: { !$0.isWhitespace })
        let resolvedDateContext = dateContext ?? TaskDateFormatter.DateContext()
        let effectiveIndent = CGFloat(min(2, max(0, nestingDepth))) * 24
        return HStack(spacing: 10) {
            if nestingDepth > 0 {
                Rectangle()
                    .fill(ThingsTheme.hairline)
                    .frame(width: 1, height: 22)
                    .padding(.leading, max(0, effectiveIndent - 12))
            }

            ThingsCheckbox(
                isCompleted: item.isCompleted,
                isDashed: item.isSomeday,
                priority: item.priority,
                accentColor: parentColor ?? ThingsTheme.accentBlue,
                size: 16
            ) {
                if NSEvent.modifierFlags.contains(.option) {
                    onCancelTask()
                } else {
                    onToggleComplete()
                }
            }

            if item.priority != .none && !item.isCompleted {
                Text(item.priority.symbolText)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(item.priority == .high ? ThingsTheme.overdueRed : (item.priority == .medium ? Color.orange : ThingsTheme.accentBlue))
            }

            Text(item.title.isEmpty ? "无标题待办" : item.title)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(item.isCompleted ? .secondary : .primary)
                .strikethrough(item.isCompleted, color: .secondary.opacity(0.6))
                .lineLimit(1)

            if let parentTitle = parentBreadcrumbTitle, !parentTitle.isEmpty {
                Button {
                    onNavigateToParent?()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.system(size: 8.5, weight: .semibold))
                        Text(parentTitle)
                            .font(.system(size: 11))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.secondary.opacity(0.08)))
                    .frame(maxWidth: 130, alignment: .leading)
                }
                .buttonStyle(.plain)
                .help("所属待办：\(parentTitle)")
            }

            if showListName, let parentList, let parentColor {
                if parentList.isProjectList {
                    HStack(spacing: 4) {
                        Circle()
                            .stroke(parentColor, lineWidth: 1.3)
                            .frame(width: 7, height: 7)
                        Text(parentList.displayTitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.secondary.opacity(0.08)))
                    .help(parentList.title)
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "shippingbox")
                            .font(.system(size: 8.5))
                            .foregroundStyle(parentColor)
                        Text(parentList.title)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.secondary.opacity(0.08)))
                }
            }

            if hasNotes {
                Image(systemName: "doc.text")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .help("包含备注")
            }

            if subtaskProgress.total > 0 {
                Button {
                    onToggleSubtasksCollapsed?()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: isSubtasksCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                        Image(systemName: "list.bullet.indent")
                            .font(.system(size: 9.5))
                        Text("\(subtaskProgress.completed)/\(subtaskProgress.total)")
                            .font(.system(size: 10.5).monospacedDigit())
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.secondary.opacity(0.09)))
                }
                .buttonStyle(.plain)
                .help(isSubtasksCollapsed ? "展开子待办" : "折叠子待办")
            }

            if !item.checklist.isEmpty {
                let progress = item.checklistProgress
                HStack(spacing: 2) {
                    Image(systemName: "checklist")
                        .font(.system(size: 10))
                    Text("\(progress.completed)/\(progress.total)")
                        .font(.system(size: 10.5).monospacedDigit())
                }
                .foregroundStyle(.tertiary)
            }

            if let rule = item.recurrenceRule {
                Image(systemName: "repeat")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .help("重复：\(rule.displayDescription)")
            }

            if let url = item.url {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Image(systemName: "link")
                        .font(.system(size: 10.5))
                        .foregroundStyle(ThingsTheme.accentBlue.opacity(0.8))
                }
                .buttonStyle(.plain)
                .help(url.absoluteString)
            }

            Spacer(minLength: 8)

            if !displayTags.isEmpty {
                HStack(spacing: 4) {
                    ForEach(displayTags.prefix(2), id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.secondary.opacity(0.10)))
                    }
                    if displayTags.count > 2 {
                        Text("+\(displayTags.count - 2)")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            if let deadlineBadge = TaskDateFormatter.deadlineBadgeText(for: item.deadlineDate, isCompleted: item.isCompleted, context: resolvedDateContext) {
                HStack(spacing: 3) {
                    Image(systemName: "flag.fill")
                        .font(.system(size: 8.5))
                    Text(deadlineBadge.text)
                        .font(.system(size: 10.5, weight: deadlineBadge.isOverdue ? .medium : .regular).monospacedDigit())
                }
                .foregroundStyle(deadlineBadge.isOverdue ? ThingsTheme.overdueRed : .secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(
                    Capsule().fill((deadlineBadge.isOverdue ? ThingsTheme.overdueRed : Color.secondary).opacity(0.10))
                )
            }

            if let badge = TaskDateFormatter.badgeText(for: item, context: resolvedDateContext) {
                Text(badge.text)
                    .font(.system(size: 11.5, weight: badge.isOverdue ? .medium : .regular).monospacedDigit())
                    .foregroundStyle(badgeColor(isOverdue: badge.isOverdue, isEvening: badge.isEvening))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 35)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? ThingsTheme.selectedRowBackground : (isHovered ? ThingsTheme.hoverRowBackground : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .draggable({
            let encoded = DragPayload.tasks(effectivePayloadIDs).encoded
            if let onDragStart {
                DispatchQueue.main.async {
                    if NSEvent.pressedMouseButtons != 0 {
                        onDragStart()
                    }
                }
            }
            return encoded
        }()) {
            dragPreview(count: effectivePayloadIDs.count)
        }
        .onTapGesture {
            let flags = NSEvent.modifierFlags
            if flags.contains(.command) {
                onToggleSelect()
                return
            }
            if flags.contains(.shift) {
                onRangeSelect()
                return
            }
            let now = ProcessInfo.processInfo.systemUptime
            let isDoubleClick = (now - lastTapTime) <= NSEvent.doubleClickInterval
            lastTapTime = now
            if isDoubleClick {
                lastTapTime = 0
                onExpand()
            } else {
                onSelect()
            }
        }
        .contextMenu {
            Button(item.isCompleted ? "标记为未完成" : "标记为已完成") {
                onToggleComplete()
            }
            Button("展开编辑") {
                onExpand()
            }
            if let onRequestAddSubtask {
                Button("添加子待办…") {
                    onRequestAddSubtask()
                }
            }
            if item.isSubtask {
                if let onNavigateToParent {
                    Button("跳转到父待办") {
                        onNavigateToParent()
                    }
                }
                if let onDetachFromParent {
                    Button("移出为独立待办") {
                        onDetachFromParent()
                    }
                }
            }
            if let onConvertToProject {
                Button("转换为项目") {
                    onConvertToProject(item)
                }
            }
            Divider()
            Menu("移动到列表") {
                if let onMoveToInbox {
                    Button {
                        onMoveToInbox()
                    } label: {
                        Label("收件箱", systemImage: "tray")
                    }
                    if !allLists.isEmpty {
                        Divider()
                    }
                }
                ForEach(allLists) { list in
                    Button(list.qualifiedDisplayTitle) {
                        onMove(list.id)
                    }
                }
            }
            Divider()
            Button("删除", role: .destructive) {
                onDelete()
            }
        }
    }

    @ViewBuilder
    private func dragPreview(count: Int) -> some View {
        if count > 1 {
            HStack(spacing: 6) {
                Image(systemName: "square.on.square.dashed")
                    .font(.system(size: 12, weight: .semibold))
                Text("拖动 \(count) 项")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(ThingsTheme.accentBlue))
            .shadow(color: .black.opacity(0.20), radius: 6, x: 0, y: 2)
        } else {
            HStack(spacing: 6) {
                Circle()
                    .fill(parentList.map { Color(hex: $0.colorHex) } ?? ThingsTheme.accentBlue)
                    .frame(width: 7, height: 7)
                Text(item.title.isEmpty ? "无标题待办" : item.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(ThingsTheme.cardBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(ThingsTheme.cardBorder, lineWidth: 1)
                    )
            )
            .shadow(color: .black.opacity(0.16), radius: 6, x: 0, y: 2)
        }
    }

    // MARK: - Expanded Inline Card

    private var recognizedDate: TaskDateRecognition? {
        guard recognizesDate else { return nil }
        return TaskDateRecognition.parse(draft.title, contextDay: item.dueDate)
    }

    private var scheduledDraft: ReminderItem {
        recognizedDate?.applying(to: draft) ?? draft
    }

    private var expandedCard: some View {
        let expandedList = allLists.first(where: { $0.id == draft.listID }) ?? parentList
        let suppressTitleAutoFocus = openedForChecklist
            || openedForSubtask
            || (checklistAddTrigger != nil && checklistAddTrigger != handledChecklistTrigger)
            || (subtaskAddTrigger != nil && subtaskAddTrigger != handledSubtaskTrigger)

        return VStack(alignment: .leading, spacing: 10) {
            // Title row
            HStack(alignment: .top, spacing: 10) {
                ThingsCheckbox(
                    isCompleted: draft.isCompleted,
                    isDashed: draft.isSomeday,
                    priority: draft.priority,
                    accentColor: expandedList.map { Color(hex: $0.colorHex) } ?? ThingsTheme.accentBlue,
                    size: 17
                ) {
                    if NSEvent.modifierFlags.contains(.option) {
                        onCancelTask()
                    } else {
                        draft.isCompleted.toggle()
                        draft.completionDate = draft.isCompleted ? Date() : nil
                        commitAndCollapse()
                    }
                }
                .padding(.top, 2)

                IMEAwareTextField(
                    text: $draft.title,
                    placeholder: "待办事项标题",
                    font: .systemFont(ofSize: 14.5, weight: .medium),
                    autoFocus: true,
                    selectAllOnFocus: draft.title == "新待办事项",
                    suppressAutoFocus: suppressTitleAutoFocus,
                    onSubmit: { commitAndCollapse() },
                    onCancel: { cancelAndCollapse() }
                )
            }

            // Notes editor
            ZStack(alignment: .topLeading) {
                if draft.notesBody.isEmpty {
                    Text("备注（与 Apple 提醒事项备注双向同步，支持自动识别链接）")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 2)
                        .padding(.leading, 4)
                        .allowsHitTesting(false)
                }
                LinkAwareNotesEditor(
                    text: $draft.notesBody,
                    font: .systemFont(ofSize: 12.5),
                    minHeight: 42,
                    maxHeight: 140
                )
            }
            .padding(.leading, 24)

            // Checklist section
            if showChecklistSection || !draft.checklist.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach($draft.checklist) { $entry in
                        HStack(spacing: 8) {
                            MiniChecklistCheckbox(isCompleted: entry.isCompleted) {
                                entry.isCompleted.toggle()
                            }
                            IMEAwareTextField(
                                text: $entry.title,
                                placeholder: "检查项",
                                font: .systemFont(ofSize: 12.5),
                                textColor: entry.isCompleted ? .secondaryLabelColor : .labelColor,
                                onCancel: { cancelAndCollapse() }
                            )
                            .opacity(entry.isCompleted ? 0.65 : 1.0)
                            Button {
                                draft.checklist.removeAll { $0.id == entry.id }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.tertiary)
                            .frame(width: 16)
                        IMEAwareTextField(
                            text: $newChecklistTitle,
                            placeholder: "添加子项，回车确认",
                            font: .systemFont(ofSize: 12.5),
                            autoFocus: focusChecklistOnAppear,
                            onSubmit: { appendChecklistItem() },
                            onCancel: { cancelAndCollapse() }
                        )
                        .id(checklistFocusToken)
                    }
                    .padding(.top, 2)
                }
                .padding(.leading, 27)
                .padding(.top, 2)
            }

            // Sub-to-dos section (real EKReminder children)
            if showSubtasksSection || !subtasks.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: "list.bullet.indent")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text("子待办")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        if subtaskProgress.total > 0 {
                            Text("\(subtaskProgress.completed)/\(subtaskProgress.total)")
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                    }

                    ForEach(subtasks) { sub in
                        HStack(spacing: 8) {
                            ThingsCheckbox(
                                isCompleted: sub.isCompleted,
                                isDashed: sub.isSomeday,
                                priority: sub.priority,
                                accentColor: expandedList.map { Color(hex: $0.colorHex) } ?? ThingsTheme.accentBlue,
                                size: 14
                            ) {
                                onToggleSubtaskComplete?(sub.id)
                            }

                            if sub.priority != .none && !sub.isCompleted {
                                Text(sub.priority.symbolText)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(sub.priority == .high ? ThingsTheme.overdueRed : (sub.priority == .medium ? .orange : ThingsTheme.accentBlue))
                            }

                            Button {
                                commitAndCollapse()
                                DispatchQueue.main.async {
                                    onOpenSubtask?(sub.id)
                                }
                            } label: {
                                Text(sub.title.isEmpty ? "无标题子待办" : sub.title)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(sub.isCompleted ? .secondary : .primary)
                                    .strikethrough(sub.isCompleted, color: .secondary.opacity(0.6))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("打开子待办详情")

                            if sub.notesBody.contains(where: { !$0.isWhitespace }) {
                                Image(systemName: "doc.text")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.tertiary)
                            }

                            if sub.url != nil {
                                Image(systemName: "link")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(ThingsTheme.accentBlue.opacity(0.8))
                            }

                            if let badge = TaskDateFormatter.badgeText(for: sub) {
                                Text(badge.text)
                                    .font(.system(size: 10.5, weight: badge.isOverdue ? .medium : .regular).monospacedDigit())
                                    .foregroundStyle(badgeColor(isOverdue: badge.isOverdue, isEvening: badge.isEvening))
                            }

                            if let onDetachSubtask {
                                Button {
                                    onDetachSubtask(sub.id)
                                } label: {
                                    Image(systemName: "arrow.up.left")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.tertiary)
                                }
                                .buttonStyle(.plain)
                                .help("移出为独立待办")
                            }

                            if let onDeleteSubtask {
                                Button {
                                    onDeleteSubtask(sub.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.tertiary)
                                }
                                .buttonStyle(.plain)
                                .help("删除子待办")
                            }
                        }
                        .padding(.vertical, 1)
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.tertiary)
                            .frame(width: 14)
                        IMEAwareTextField(
                            text: $newSubtaskTitle,
                            placeholder: "添加子待办，回车创建",
                            font: .systemFont(ofSize: 12.5),
                            autoFocus: focusSubtaskOnAppear,
                            onSubmit: { appendSubtaskItem() },
                            onCancel: { cancelAndCollapse() }
                        )
                        .id(subtaskFocusToken)
                    }
                    .padding(.top, 2)
                }
                .padding(.leading, 27)
                .padding(.top, 2)
            }

            // Inline URL editor
            if showURLEditor {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: "link")
                            .font(.system(size: 11))
                            .foregroundStyle(urlValidationError != nil ? ThingsTheme.overdueRed : ThingsTheme.accentBlue)
                        IMEAwareTextField(
                            text: $urlDraftText,
                            placeholder: "https://example.com（回车应用）",
                            font: .systemFont(ofSize: 12),
                            isBordered: true,
                            autoFocus: true,
                            onSubmit: { applyURLDraft(closeIfValid: true) },
                            onCancel: {
                                urlDraftText = draft.url?.absoluteString ?? ""
                                urlValidationError = nil
                                showURLEditor = false
                            }
                        )
                        if !urlDraftText.isEmpty || draft.url != nil {
                            Button {
                                draft.url = nil
                                urlDraftText = ""
                                urlValidationError = nil
                                showURLEditor = false
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                            .help("清除链接")
                        }
                        Button("应用") {
                            applyURLDraft(closeIfValid: true)
                        }
                        .controlSize(.small)
                    }
                    if let urlValidationError {
                        Text(urlValidationError)
                            .font(.system(size: 10.5))
                            .foregroundStyle(ThingsTheme.overdueRed)
                            .padding(.leading, 18)
                    }
                }
                .padding(.leading, 27)
            }

            // Active metadata chips
            if hasMetadataChips || recognizedDate != nil {
                FlowChipsView(spacing: 6) {
                    if let match = recognizedDate {
                        metadataChip(
                            icon: "calendar",
                            text: "识别到 " + match.dueDate.formatted(date: .abbreviated, time: match.hasTime ? .shortened : .omitted),
                            tint: ThingsTheme.accentBlue
                        ) {
                            recognizesDate = false
                        }
                        .help("取消自动排期并保留标题原文")
                    } else if let badge = TaskDateFormatter.badgeText(for: draft) {
                        metadataChip(
                            icon: badge.isEvening ? "moon.fill" : (draft.isSomeday ? "archivebox.fill" : "calendar"),
                            text: badge.text,
                            tint: badgeColor(isOverdue: badge.isOverdue, isEvening: badge.isEvening)
                        ) {
                            recognizesDate = false
                            draft.dueDate = nil
                            draft.hasDueTime = false
                            draft.startDate = nil
                            draft.setEveningTag(false)
                            draft.setSomeday(false)
                            draft.recurrenceRule = nil
                        }
                    }

                    if let deadlineBadge = TaskDateFormatter.deadlineBadgeText(for: draft.deadlineDate, isCompleted: draft.isCompleted) {
                        metadataChip(
                            icon: "flag.fill",
                            text: deadlineBadge.text,
                            tint: deadlineBadge.isOverdue ? ThingsTheme.overdueRed : .orange
                        ) {
                            draft.deadlineDate = nil
                        }
                    }

                    if let rule = draft.recurrenceRule {
                        metadataChip(icon: "repeat", text: rule.displayDescription, tint: .secondary) {
                            draft.recurrenceRule = nil
                        }
                    }

                    if draft.priority != .none {
                        metadataChip(
                            icon: "exclamationmark",
                            text: "优先级：\(draft.priority.displayName)",
                            tint: draft.priority == .high ? ThingsTheme.overdueRed : (draft.priority == .medium ? .orange : ThingsTheme.accentBlue)
                        ) {
                            draft.priority = .none
                        }
                    }

                    ForEach(draft.tags, id: \.self) { tag in
                        metadataChip(icon: "tag", text: tag, tint: ThingsTheme.accentBlue) {
                            draft.tags.removeAll { $0 == tag }
                        }
                    }

                    if let url = draft.url {
                        HStack(spacing: 4) {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "link")
                                    Text(url.host ?? url.absoluteString)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                            .help(url.absoluteString)

                            Button {
                                urlDraftText = url.absoluteString
                                urlValidationError = nil
                                showURLEditor = true
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 8.5))
                                    .opacity(0.75)
                            }
                            .buttonStyle(.plain)
                            .help("编辑链接")

                            Button {
                                draft.url = nil
                                urlDraftText = ""
                                urlValidationError = nil
                                showURLEditor = false
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .opacity(0.7)
                            }
                            .buttonStyle(.plain)
                            .help("清除链接")
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(ThingsTheme.accentBlue)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(ThingsTheme.accentBlue.opacity(0.10)))
                    }
                }
                .padding(.leading, 27)
            }

            Divider()
                .opacity(0.55)
                .padding(.leading, 27)

            // Action bar
            HStack(spacing: 8) {
                // When button
                Button {
                    showWhenPopover = true
                } label: {
                    actionLabel(icon: "calendar", title: "时间")
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showWhenPopover, arrowEdge: .bottom) {
                    WhenPopoverView(item: scheduledDraft) { due, hasTime, deadline, isEvening, isSomeday, rule in
                        recognizesDate = false
                        draft.dueDate = due
                        draft.hasDueTime = due == nil ? false : hasTime
                        draft.startDate = nil
                        draft.deadlineDate = deadline
                        draft.setEveningTag(isEvening)
                        draft.setSomeday(isSomeday)
                        if due != nil || isSomeday || isEvening {
                            draft.setAnytimeTag(false)
                        }
                        draft.recurrenceRule = (due != nil && !isSomeday) ? rule : nil
                    } onDismiss: {
                        showWhenPopover = false
                    }
                }

                // Tags button
                Button {
                    showTagsPopover = true
                } label: {
                    actionLabel(icon: "tag", title: "标签")
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showTagsPopover, arrowEdge: .bottom) {
                    tagsPopoverContent
                }

                // Checklist button
                Button {
                    showChecklistSection = true
                    focusChecklistOnAppear = true
                    if newChecklistTitle.isEmpty {
                        checklistFocusToken = UUID()
                    }
                } label: {
                    actionLabel(icon: "checklist", title: "清单")
                }
                .buttonStyle(.plain)

                // Sub-to-dos button
                if onCreateSubtask != nil {
                    Button {
                        showSubtasksSection = true
                        focusSubtaskOnAppear = true
                        if newSubtaskTitle.isEmpty {
                            subtaskFocusToken = UUID()
                        }
                    } label: {
                        actionLabel(icon: "list.bullet.indent", title: "子待办")
                    }
                    .buttonStyle(.plain)
                    .help("添加子待办事项 (⌥⌘C)")
                }

                // URL button
                Button {
                    urlDraftText = draft.url?.absoluteString ?? ""
                    urlValidationError = nil
                    showURLEditor.toggle()
                } label: {
                    actionLabel(icon: "link", title: "链接")
                }
                .buttonStyle(.plain)

                // Priority menu
                Menu {
                    ForEach(TaskPriority.allCases) { p in
                        Button {
                            draft.priority = p
                        } label: {
                            HStack {
                                Text(p.displayName)
                                if draft.priority == p {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    actionLabel(icon: "flag", title: "优先级")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Move list menu
                Menu {
                    if let onMoveToInbox {
                        Button {
                            commitAndCollapse()
                            DispatchQueue.main.async {
                                onMoveToInbox()
                            }
                        } label: {
                            Label("收件箱", systemImage: "tray")
                        }
                        if !allLists.isEmpty {
                            Divider()
                        }
                    }
                    ForEach(allLists) { list in
                        Button {
                            draft.listID = list.id
                        } label: {
                            HStack {
                                Text(list.qualifiedDisplayTitle)
                                if draft.listID == list.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    let current = allLists.first(where: { $0.id == draft.listID })
                    actionLabel(icon: "arrow.right.square", title: current?.displayTitle ?? "移动")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Spacer()

                if let onConvertToProject {
                    Button {
                        NSApp.keyWindow?.makeFirstResponder(nil)
                        appendChecklistItem()
                        appendSubtaskItem()
                        if showURLEditor {
                            applyURLDraft(closeIfValid: false)
                        }
                        onConvertToProject(draft)
                    } label: {
                        Image(systemName: "circle.dotted")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help("转换为项目 (⇧⌘P)")
                    .accessibilityLabel("转换为项目")
                }

                Button {
                    onDelete()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.plain)
                .help("删除待办事项")

                Button("完成") {
                    commitAndCollapse()
                }
                .buttonStyle(.borderedProminent)
                .tint(ThingsTheme.accentBlue)
                .controlSize(.small)
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.leading, 27)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(ThingsTheme.cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(ThingsTheme.cardBorder, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.08), radius: 14, x: 0, y: 5)
        )
        .background(
            ExpandedCardAnchorView(reminderID: item.id) {
                commitAndCollapse()
            }
        )
        .padding(.vertical, 6)
    }

    private var tagsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("标签")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                IMEAwareTextField(
                    text: $newTagText,
                    placeholder: "添加新标签",
                    font: .systemFont(ofSize: 12.5),
                    isBordered: true,
                    autoFocus: true,
                    onSubmit: {
                        addTagFromInput()
                    },
                    onCancel: {
                        showTagsPopover = false
                    }
                )
                Button("添加") {
                    addTagFromInput()
                }
                .controlSize(.small)
            }

            if !knownTags.isEmpty {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(knownTags, id: \.self) { tag in
                            let selected = draft.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
                            Button {
                                if selected {
                                    draft.tags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
                                } else {
                                    draft.tags.append(tag)
                                }
                            } label: {
                                HStack {
                                    Text("#\(tag)")
                                        .font(.system(size: 12.5))
                                    Spacer()
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(ThingsTheme.accentBlue)
                                    }
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .appScrollBarStyle(.slimOverlay)
                }
                .frame(maxHeight: 160)
            }
        }
        .padding(12)
        .frame(width: 220)
        .onExitCommand {
            showTagsPopover = false
        }
    }

    private var hasMetadataChips: Bool {
        draft.dueDate != nil
            || draft.deadlineDate != nil
            || draft.isSomeday
            || draft.recurrence != .none
            || draft.priority != .none
            || !draft.tags.isEmpty
            || draft.url != nil
    }

    private func actionLabel(icon: String, title: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 11.5))
            Text(title)
                .font(.system(size: 11.5))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.secondary.opacity(0.08)))
    }

    private func metadataChip(icon: String, text: String, tint: Color, onRemove: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9.5))
            Text(text)
                .font(.system(size: 11))
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
            }
            .buttonStyle(.plain)
            .opacity(0.7)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(tint.opacity(0.11)))
    }

    private func badgeColor(isOverdue: Bool, isEvening: Bool) -> Color {
        if isOverdue { return ThingsTheme.overdueRed }
        if isEvening { return ThingsTheme.eveningTint }
        return .secondary
    }

    private func appendChecklistItem() {
        let trimmed = newChecklistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        draft.checklist.append(ChecklistItem(title: trimmed))
        newChecklistTitle = ""
    }

    private func appendSubtaskItem() {
        let trimmed = newSubtaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        newSubtaskTitle = ""
        onCreateSubtask?(trimmed)
    }

    private func addTagFromInput() {
        let cleaned = NotesCodec.normalizeTags([newTagText])
        for tag in cleaned {
            if !draft.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                draft.tags.append(tag)
            }
        }
        newTagText = ""
    }

    private func applyURLDraft(closeIfValid: Bool) {
        let trimmed = urlDraftText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            draft.url = nil
            urlValidationError = nil
            if closeIfValid {
                showURLEditor = false
            }
            return
        }
        guard let validated = Self.validatedURL(from: trimmed) else {
            urlValidationError = "请输入有效网址（如 https://example.com）"
            return
        }
        draft.url = validated
        urlDraftText = validated.absoluteString
        urlValidationError = nil
        if closeIfValid {
            showURLEditor = false
        }
    }

    private static func validatedURL(from raw: String) -> URL? {
        let candidate = raw.contains("://") ? raw : "https://\(raw)"
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }

    private func cancelAndCollapse() {
        guard !hasCommittedOnCollapse else { return }
        hasCommittedOnCollapse = true
        NSApp.keyWindow?.makeFirstResponder(nil)
        newChecklistTitle = ""
        newSubtaskTitle = ""
        urlValidationError = nil
        showURLEditor = false
        draft = item
        urlDraftText = item.url?.absoluteString ?? ""
        onCollapseAndSave(item)
    }

    private func commitAndCollapse() {
        guard !hasCommittedOnCollapse else { return }
        hasCommittedOnCollapse = true
        NSApp.keyWindow?.makeFirstResponder(nil)
        appendChecklistItem()
        appendSubtaskItem()
        if showURLEditor {
            applyURLDraft(closeIfValid: false)
        }
        onCollapseAndSave(scheduledDraft)
    }

    private func commitDraftIfNeeded() {
        guard !hasCommittedOnCollapse else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
        appendChecklistItem()
        appendSubtaskItem()
        if showURLEditor {
            applyURLDraft(closeIfValid: false)
        }
        if draft != item {
            hasCommittedOnCollapse = true
            onCollapseAndSave(scheduledDraft)
        }
    }
}

/// Simple wrapping layout for metadata chips.
private struct FlowChipsView<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        FlowLayout(spacing: spacing) {
            content
        }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > maxWidth && currentX > 0 {
                currentX = 0
                currentY += rowHeight + spacing
                rowHeight = 0
            }
            currentX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : currentX, height: currentY + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > bounds.maxX && currentX > bounds.minX {
                currentX = bounds.minX
                currentY += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: currentX, y: currentY), proposal: ProposedViewSize(size))
            currentX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
