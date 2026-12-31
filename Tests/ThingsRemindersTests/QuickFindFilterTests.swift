import Foundation
import Testing
@testable import ThingsRemindersCore

@MainActor
struct QuickFindFilterTests {
    private let calendar = Calendar(identifier: .gregorian)
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 12))!
    }

    private func setup() async -> AppState {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "work", title: "工作/网站"), ReminderList(id: "old", title: "已归档/旧任务")]
        func day(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: calendar.startOfDay(for: now))! }
        store.reminders = [
            ReminderItem(id: "late", listID: "work", title: "开会", dueDate: day(-1)),
            ReminderItem(id: "now", listID: "work", title: "开会", notesBody: "Budget", tags: ["Team"], dueDate: day(0), priority: .high),
            ReminderItem(id: "soon", listID: "work", title: "交付", startDate: day(1)),
            ReminderItem(id: "end", listID: "work", title: "交付", dueDate: day(8).addingTimeInterval(-60), hasDueTime: true),
            ReminderItem(id: "far", listID: "work", title: "交付", dueDate: day(8)),
            ReminderItem(id: "free", listID: "work", title: "开会", deadlineDate: day(0)),
            ReminderItem(id: "done", listID: "work", title: "开会", isCompleted: true),
            ReminderItem(id: "someday", listID: "work", title: "开会", tags: ["某天"]),
            ReminderItem(id: "archive", listID: "old", title: "开会")
        ]
        let state = AppState(store: store)
        await state.bootstrap()
        return state
    }

    private func ids(_ state: AppState, _ filter: QuickFindFilter, query: String = "") -> Set<String> {
        Set(state.quickFindResults(query: query, filter: filter, now: now, calendar: calendar).compactMap {
            if case .reminder(let item, _, _) = $0 { return item.id }
            return nil
        })
    }

    @Test func datesAndVisibility() async {
        let state = await setup()
        #expect(ids(state, .init(schedule: .overdue)) == ["late"])
        #expect(ids(state, .init(schedule: .today)) == ["now"])
        #expect(ids(state, .init(schedule: .nextSevenDays)) == ["soon", "end"])
        #expect(ids(state, .init(schedule: .unscheduled)) == ["free"])
    }

    @Test func intersectsAllConditionsAndResetRestoresSearch() async {
        let state = await setup()
        var filter = QuickFindFilter(schedule: .today, priority: .high, tag: "team")
        #expect(ids(state, filter, query: "budget") == ["now"])
        filter.priority = TaskPriority.none
        #expect(ids(state, filter, query: "budget").isEmpty)
        #expect(ids(state, .init(priority: TaskPriority.none), query: "开会") == ["late", "free"])
        #expect(ids(state, .init(), query: "开会").contains("done"))
        #expect(!state.quickFindResults(query: "").isEmpty)
    }

    @Test func filtersBeforeSearchLimitAndClearsOldTagWhenOpening() async throws {
        let state = await setup()
        for i in 0..<30 {
            state.reminders.append(ReminderItem(id: "extra\(i)", listID: "work", title: "开会", priority: .high))
        }
        state.selectedDestination = .project("work")
        state.selectedTagFilter = "不匹配"
        let results = state.quickFindResults(query: "开会", filter: .init(priority: .high))
        #expect(results.count == 31)
        let first = try #require(results.first)
        state.activateQuickFindMatch(first)
        #expect(state.selectedTagFilter == nil)
        #expect(state.expandedReminderID != nil)
    }
}
