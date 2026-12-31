import SwiftUI
import ThingsRemindersCore

private enum QuickEntryRecurrencePreset: String, CaseIterable, Identifiable {
    case none
    case daily
    case weekdays
    case weekly
    case biweekly
    case monthly
    case yearly

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "不重复"
        case .daily: return "每天"
        case .weekdays: return "每个工作日"
        case .weekly: return "每周"
        case .biweekly: return "每两周"
        case .monthly: return "每月"
        case .yearly: return "每年"
        }
    }

    var rule: RecurrenceRule? {
        switch self {
        case .none: return nil
        case .daily: return .daily
        case .weekdays: return .weekdays
        case .weekly: return .weekly
        case .biweekly: return .biweekly
        case .monthly: return .monthly
        case .yearly: return .yearly
        }
    }
}

struct QuickEntrySheet: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss
    private let hotkeyHint: String?
    private let onDismiss: (() -> Void)?

    @State private var recognizesDate = true
    @State private var title = ""
    @State private var notes = ""
    @State private var tagsInput = ""
    @State private var selectedTarget: String
    @State private var includeDate = false
    @State private var dueDate: Date
    @State private var includeTime = false
    @State private var timeValue: Date
    @State private var isSomeday = false
    @State private var includeDeadline = false
    @State private var deadlineDate: Date
    @State private var priority: TaskPriority = .none
    @State private var recurrencePreset: QuickEntryRecurrencePreset = .none

    init(
        state: AppState,
        defaultToInbox: Bool = false,
        initialPriority: TaskPriority = .none,
        hotkeyHint: String? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.state = state
        self.hotkeyHint = hotkeyHint
        self.onDismiss = onDismiss
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let initialTarget: String
        var initialIncludeDate = false
        var initialDueDate = today
        var initialSomeday = false

        if defaultToInbox {
            initialTarget = "inbox"
        } else {
            switch state.selectedDestination {
            case .area(let areaName):
                initialTarget = state.isAreaArchived(areaName) ? "inbox" : "area:\(areaName)"
            case .project(let listID):
                if let proj = state.projectList(for: listID), !state.isProjectArchived(proj), !state.isProjectSomeday(proj) {
                    initialTarget = "project:\(listID)"
                } else {
                    initialTarget = "inbox"
                }
            case .smart(.today):
                initialTarget = "inbox"
                initialIncludeDate = true
                initialDueDate = today
            case .smart(.upcoming):
                initialTarget = "inbox"
                initialIncludeDate = true
                initialDueDate = cal.date(byAdding: .day, value: 1, to: today) ?? today
            case .smart(.someday):
                initialTarget = "inbox"
                initialSomeday = true
            case .smart(.calendar):
                initialTarget = "inbox"
                initialIncludeDate = true
                initialDueDate = cal.startOfDay(for: state.calendarSelectedDate)
            default:
                initialTarget = "inbox"
            }
        }

        _priority = State(initialValue: initialPriority)
        if !defaultToInbox, state.selectedDestination == .smart(.matrix), let tag = state.selectedTagFilter {
            _tagsInput = State(initialValue: tag)
        }
        _selectedTarget = State(initialValue: initialTarget)
        _includeDate = State(initialValue: initialIncludeDate)
        _dueDate = State(initialValue: initialDueDate)
        _isSomeday = State(initialValue: initialSomeday)
        _deadlineDate = State(initialValue: initialDueDate)

        var timeComps = cal.dateComponents([.year, .month, .day], from: initialDueDate)
        timeComps.hour = 9
        timeComps.minute = 0
        _timeValue = State(initialValue: cal.date(from: timeComps) ?? initialDueDate)
    }

    private var recognizedDate: TaskDateRecognition? {
        guard recognizesDate else { return nil }
        return TaskDateRecognition.parse(title, contextDay: includeDate ? dueDate : nil)
    }

    // Display the inferred schedule without mutating the user's defaults.
    // The first manual edit takes ownership of the whole visible schedule.
    private func scheduleField<Value>(_ field: Binding<Value>, inferred: Value?) -> Binding<Value> {
        Binding(get: { inferred ?? field.wrappedValue }, set: { value in
            if let match = recognizedDate {
                includeDate = true
                dueDate = match.dueDate
                includeTime = match.hasTime
                timeValue = match.dueDate
                isSomeday = false
            }
            recognizesDate = false
            field.wrappedValue = value
        })
    }

    var body: some View {
        let match = recognizedDate
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(ThingsTheme.accentBlue)
                Text("快速录入")
                    .font(.system(size: 15, weight: .semibold))
                if let hotkeyHint, !hotkeyHint.isEmpty {
                    Text(hotkeyHint)
                        .font(.system(size: 10.5, weight: .medium).monospaced())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.secondary.opacity(0.12))
                        )
                }
                Spacer()
                Text("同步至 Apple 提醒事项")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }

            IMEAwareTextField(
                text: $title,
                placeholder: "新建待办事项…",
                font: .systemFont(ofSize: 16, weight: .medium),
                autoFocus: true,
                onSubmit: { submit() },
                onCancel: { closeSheet() }
            )
            .padding(.vertical, 4)

            ZStack(alignment: .topLeading) {
                if notes.isEmpty {
                    Text("备注（支持 - [ ] 清单项 和 #标签）")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 2)
                        .padding(.leading, 4)
                        .allowsHitTesting(false)
                }
                LinkAwareNotesEditor(
                    text: $notes,
                    font: .systemFont(ofSize: 12.5),
                    minHeight: 68,
                    maxHeight: 68
                )
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.07)))

            HStack(spacing: 10) {
                Picker("位置", selection: $selectedTarget) {
                    Text("收件箱").tag("inbox")
                    if !state.areaGroups.isEmpty {
                        Divider()
                        ForEach(state.areaGroups) { area in
                            Text("分区 · \(area.name)").tag("area:\(area.name)")
                        }
                    }
                    if !state.allProjectLists.isEmpty {
                        Divider()
                        ForEach(state.allProjectLists) { proj in
                            Text("项目 · \(proj.qualifiedDisplayTitle)").tag("project:\(proj.id)")
                        }
                    }
                }
                .frame(maxWidth: 195)

                Picker("优先级", selection: $priority) {
                    ForEach(TaskPriority.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .frame(maxWidth: 125)

                Picker("重复", selection: $recurrencePreset) {
                    ForEach(QuickEntryRecurrencePreset.allCases) { r in
                        Text(r.displayName).tag(r)
                    }
                }
                .frame(maxWidth: 120)
            }
            .controlSize(.small)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Toggle("设定日期", isOn: scheduleField($includeDate, inferred: match == nil ? nil : true))
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12.5))
                    if includeDate || match != nil {
                        DatePicker("", selection: scheduleField($dueDate, inferred: match?.dueDate), displayedComponents: [.date])
                            .labelsHidden()
                            .controlSize(.small)
                        Toggle("时间", isOn: scheduleField($includeTime, inferred: match?.hasTime))
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12.5))
                        if match?.hasTime ?? includeTime {
                            DatePicker("", selection: scheduleField($timeValue, inferred: match?.dueDate), displayedComponents: [.hourAndMinute])
                                .labelsHidden()
                                .controlSize(.small)
                        }
                    } else {
                        Toggle("某天", isOn: scheduleField($isSomeday, inferred: nil))
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12.5))
                    }
                    Spacer()
                }

                HStack(spacing: 10) {
                    Toggle("截止", isOn: $includeDeadline)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12.5))
                    if includeDeadline {
                        DatePicker("", selection: $deadlineDate, displayedComponents: [.date])
                            .labelsHidden()
                            .controlSize(.small)
                    }
                    Spacer()
                }
            }
            .onChange(of: includeDate) { _, newValue in
                if newValue {
                    isSomeday = false
                } else {
                    recurrencePreset = .none
                }
            }
            .onChange(of: isSomeday) { _, newValue in
                if newValue {
                    recurrencePreset = .none
                }
            }
            .onChange(of: recurrencePreset) { _, newValue in
                if newValue != .none {
                    includeDate = true
                    isSomeday = false
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "tag")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
                IMEAwareTextField(
                    text: $tagsInput,
                    placeholder: "标签（用空格或逗号分隔，例如：工作 今晚）",
                    font: .systemFont(ofSize: 12.5),
                    isBordered: true,
                    onSubmit: { submit() },
                    onCancel: { closeSheet() }
                )
            }

            Divider().padding(.top, 2)

            HStack {
                if match != nil {
                    Button("取消日期识别") { recognizesDate = false }
                        .buttonStyle(.link)
                        .font(.system(size: 12))
                        .help("保留原始标题和原来的日期设置")
                }
                Spacer()
                Button("取消") { closeSheet() }
                    .keyboardShortcut(.cancelAction)

                Button("添加到提醒事项") {
                    submit()
                }
                .buttonStyle(.borderedProminent)
                .tint(ThingsTheme.accentBlue)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(20)
        .frame(width: 490)
    }

    private func submit() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        let match = recognizedDate
        let parsedNotes = NotesCodec.parse(notes)
        let extraTags = tagsInput
            .components(separatedBy: CharacterSet(charactersIn: " ,，;；"))
            .filter { !$0.isEmpty }
        var tagCandidates = parsedNotes.tags + extraTags
        if match == nil && isSomeday && !includeDate {
            tagCandidates.append("某天")
        }
        let mergedTags = NotesCodec.normalizeTags(tagCandidates)

        let cal = Calendar.current
        var finalDue: Date?
        if includeDate {
            if includeTime {
                var dayComps = cal.dateComponents([.year, .month, .day], from: dueDate)
                let tComps = cal.dateComponents([.hour, .minute], from: timeValue)
                dayComps.hour = tComps.hour
                dayComps.minute = tComps.minute
                finalDue = cal.date(from: dayComps) ?? dueDate
            } else {
                finalDue = cal.startOfDay(for: dueDate)
            }
        }

        let finalDeadline = includeDeadline ? cal.startOfDay(for: deadlineDate) : nil

        var resolvedListID = state.primaryInboxList?.id
        var targetAreaName: String?
        if selectedTarget.hasPrefix("area:") {
            targetAreaName = String(selectedTarget.dropFirst(5))
            resolvedListID = nil
        } else if selectedTarget.hasPrefix("project:") {
            resolvedListID = String(selectedTarget.dropFirst(8))
        }

        let draft = ReminderDraft(
            title: match?.title ?? trimmedTitle,
            listID: resolvedListID,
            notesBody: parsedNotes.body,
            checklist: parsedNotes.checklist,
            tags: mergedTags,
            dueDate: match?.dueDate ?? finalDue,
            hasDueTime: match?.hasTime ?? (includeDate && includeTime),
            deadlineDate: finalDeadline,
            priority: priority,
            recurrenceRule: (match != nil || (includeDate && !isSomeday)) ? recurrencePreset.rule : nil
        )

        let capturedState = state
        Task {
            await capturedState.createTaskFromQuickEntry(draft, targetAreaName: targetAreaName)
        }
        closeSheet()
    }

    private func closeSheet() {
        if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }
}
