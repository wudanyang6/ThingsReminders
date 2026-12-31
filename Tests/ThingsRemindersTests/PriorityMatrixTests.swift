import Foundation
import Testing
@testable import ThingsRemindersCore

@MainActor
struct PriorityMatrixTests {
    private func setup() async -> (AppState, MockRemindersStore) {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作/开发"),
            ReminderList(id: "archive", title: "已归档/旧任务"),
            ReminderList(id: "locked", title: "只读", allowsContentModifications: false)
        ]
        store.reminders = [
            ReminderItem(id: "task", listID: "work", title: "交付", tags: ["产品"], dueDate: Date(), priority: .high),
            ReminderItem(id: "child", parentReminderID: "task", listID: "work", title: "验证", priority: .low),
            ReminderItem(id: "misc", listID: "inbox", title: "买菜"),
            ReminderItem(id: "later", listID: "work", title: "等一等", tags: ["someday"]),
            ReminderItem(id: "old", listID: "archive", title: "已归档"),
            ReminderItem(id: "locked", listID: "locked", title: "通知", priority: .medium),
            ReminderItem(id: "done", listID: "work", title: "提交", isCompleted: true, priority: .high),
            ReminderItem(id: "cancel", listID: "work", title: "取消", tags: ["canceled"], isCompleted: true, priority: .high)
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .smart(.matrix)
        return (state, store)
    }

    @Test func groupingAndHistoryMatchKeyboardSelection() async {
        let (state, _) = await setup()
        let sections = state.matrixSections()
        #expect(sections.map(\.priority) == [.high, .medium, .low, .none])
        #expect(sections.map { $0.open.map(\.id) } == [["task"], ["locked"], ["child"], ["misc"]])
        #expect(sections.first?.historyCount == 2)
        #expect(state.visibleOrderedItemIDs() == ["task", "locked", "child", "misc"])
        state.expandedMatrixHistory.insert(.high)
        #expect(state.visibleOrderedItemIDs().count == 6)
        state.selectSingle(id: "done")
        state.expandedMatrixHistory.remove(.high)
        #expect(state.activeSelectedIDs.isEmpty)
        state.selectSingle(id: "misc")
        state.selectedTagFilter = "产品"
        #expect(state.activeSelectedIDs.isEmpty)
        #expect(state.visibleOrderedItemIDs() == ["task"])
        await state.createNewTaskInCurrentContext()
        #expect(state.isQuickEntryPresented)
    }

    @Test func bulkDragPreservesOtherFieldsAndUndoesAsOneChange() async throws {
        let (state, store) = await setup()
        let before = store.reminders
        let payload = try #require(DragPayload.parse(DragPayload.tasks(["task", "child", "task", "missing"]).encoded))
        let changed = await state.handleDrop(payload, ontoQuadrant: .none)
        #expect(changed)
        #expect(store.updateCallCount == 2)
        var expected = before
        expected[0].priority = .none
        expected[1].priority = .none
        #expect(store.reminders == expected)
        await state.undo()
        #expect(store.reminders == before)
        await state.redo()
        #expect(store.reminders == expected)
    }

    @Test func invalidAndReadOnlyDropsDoNotWrite() async {
        let (state, store) = await setup()
        let project = await state.handleDrop(.project("work"), ontoQuadrant: .medium)
        let skipped = await state.handleDrop(.tasks(["locked", "old", "done", "cancel", "later", "task"]), ontoQuadrant: .high)
        #expect(!project && !skipped)
        #expect(store.updateCallCount == 0)
        #expect(!state.canUndo)
    }

    @Test func mixedFailureRollsBackOnlyFailedItems() async {
        let (state, store) = await setup()
        store.failUpdateIDs = ["task"]
        store.failUpdateError = RemindersStoreError.listNotModifiable
        await state.handleDrop(.tasks(["task", "child"]), ontoQuadrant: .medium)
        #expect(state.errorMessage != nil)
        #expect(state.reminder(for: "task")?.priority == .high)
        #expect(state.reminder(for: "child")?.priority == .medium)
        await state.undo()
        #expect(state.reminder(for: "child")?.priority == .low)
    }
}
