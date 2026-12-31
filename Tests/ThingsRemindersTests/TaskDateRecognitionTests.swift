import Foundation
import Testing
@testable import ThingsRemindersCore

struct TaskDateRecognitionTests {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return value
    }

    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    @Test func chineseDatesAndTimes() throws {
        let cases: [(String, Date, Bool)] = [
            ("12月31日下午三点钟开会", date(31, 15), true),
            ("明天下午三点半开会", date(31, 15, 30), true),
            ("开会 明天 09:05", date(31, 9, 5), true),
            ("今晚八点一刻开会", date(30, 20, 15), true),
            ("后天开会", date(32), false),
            ("下周一 9：00 开会", date(35, 9), true),
            ("星期四上午十点十五分开会", date(31, 10, 15), true),
            ("周日开会", date(34), false),
            ("2027-01-01 开会", date(32), false),
            ("1月2号开会", date(33), false),
            ("2026年12月31日开会", date(31), false),
            ("12/31 19:00 开会", date(31, 19), true),
            ("开会 09:00", date(31, 9), true),
            ("今天09:00开会", date(30, 9), true),
            ("半小时后开会", date(30, 15, 30), true),
            ("45分钟后开会", date(30, 15, 45), true),
            ("2天后开会", date(32), false)
        ]
        for (input, due, timed) in cases {
            let match = try #require(TaskDateRecognition.parse(input, now: date(30, 15), calendar: calendar), "\(input)")
            #expect(match.title == "开会", "\(input)")
            #expect(match.dueDate == due, "\(input)")
            #expect(match.hasTime == timed, "\(input)")
        }
    }

    @Test func leaveAmbiguousOrInvalidInputUntouched() {
        for text in ["周报", "明天", "准备 2月30日 材料", "明天25:00开会", "10:90集合",
                     "版本 1.2.3", "买一点水果", "明天或后天聚餐", "10:00-11:00周会",
                     "每周一9点站会", "https://example.com/2026/11/03", "完成 #明天"] {
            #expect(TaskDateRecognition.parse(text, now: date(30), calendar: calendar) == nil, "\(text)")
        }
    }

    @Test func keepsOtherMetadataAndHonorsCalendarDay() throws {
        let item = ReminderItem(id: "a", listID: "b", title: "📞 09:30 联系客户", tags: ["工作", "某天"],
                                deadlineDate: date(36), priority: .high)
        let match = try #require(TaskDateRecognition.parse(item.title, now: date(30, 15), contextDay: date(35), calendar: calendar))
        let updated = match.applying(to: item)
        #expect(updated.title == "📞 联系客户")
        #expect(updated.dueDate == date(35, 9, 30))
        #expect(updated.tags == ["工作"])
        #expect(updated.priority == .high)
        #expect(updated.deadlineDate == date(36))
    }

    @MainActor @Test func creationPaths() async throws {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "inbox", title: "收件箱", isDefault: true)]
        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .smart(.someday)
        await state.createTasksFromClipboardText("- 明晚8点散步\n- 看书", now: date(30), calendar: calendar)
        let walk = try #require(state.reminders.first { $0.title == "散步" })
        #expect(walk.dueDate == date(31, 20))
        #expect(walk.hasDueTime && !walk.isSomeday)
        #expect(state.reminders.first { $0.title == "看书" }?.isSomeday == true)
        let child = await state.createSubtask(title: "明天准备运动鞋", parentID: walk.id)
        #expect(child?.title == "准备运动鞋")
        #expect(child?.parentReminderID == walk.id)
        #expect(child?.dueDate != nil)
        await state.createNewTaskInCurrentContext()
        let id = try #require(state.newEntryID)
        #expect(id == state.expandedReminderID)
        state.expandedReminderID = nil
        state.expandedReminderID = id
        #expect(state.newEntryID == nil)
    }
}
