import Foundation
import Testing
@testable import ThingsRemindersCore

struct WeeklyMarkdownReportTests {
    typealias Report = WeeklyMarkdownReport
    let zone = TimeZone(secondsFromGMT: 28800)!
    let lists = [ReminderList(id: "work", title: "工作/发布"), ReminderList(id: "life", title: "生活")]
    func make(_ id: String, _ instant: String, _ list: String = "work") -> ReminderItem {
        ReminderItem(id: id, listID: list, title: id, isCompleted: true,
                     completionDate: ISO8601DateFormatter().date(from: instant))
    }

    func report(_ items: [ReminderItem], _ options: Report.Options = .init(year: 2026)) -> Report {
        Report(items: items, lists: lists, options: options, timeZone: zone)
    }

    @Test func week53AndJanuary() {
        let dec = make("年末", "2026-12-31T15:59:00Z")
        let jan = make("次年", "2026-12-31T16:00:00Z")
        let result = report([dec, jan])
        #expect(result.count == 1)
        #expect(result.markdown.contains("## 第53周计划"))
        #expect(!result.markdown.contains("次年"))
        let next = report([dec,jan], .init(year: 2027))
        #expect(next.markdown.contains("## 2026年第53周计划"))
        #expect(next.count == 1)
    }

    @Test func weeklyNumberingProjectsNotesAndTime() {
        var first = make("初稿", "2026-12-27T15:59:00Z")
        first.tags = ["产品","今晚"]
        first.notesBody = "已输出\n跟进评审"
        first.checklist = [ChecklistItem(title: "校对", isCompleted: true)]
        first.dueDate = Date.distantPast
        let second = make("复核", "2026-12-27T16:00:00Z")
        let third = make("发布", "2026-12-28T08:00:00Z")
        let result = report([third,second,first])
        #expect(result.weekCount == 2)
        #expect(result.markdown.contains("1、初稿 -- 已完成 #产品\n- 已输出\n- 跟进评审\n- 校对 -- 已完成"))
        #expect(!result.markdown.contains("今晚"))
        #expect(result.markdown.contains("1、复核 -- 已完成\n\n2、发布"))
        #expect(!result.markdown.contains("23:59"))
        var options = Report.Options(year: 2026)
        options.includeTimes = true
        options.includeNotes = false
        let content = report([first],options).markdown
        #expect(content.contains("12/27 23:59"))
        #expect(!content.contains("已输出"))
    }

    @Test func periodsAndStatus() {
        var pending = make("计划", "2026-07-01T00:00:00Z")
        pending.isCompleted = false
        pending.dueDate = pending.completionDate
        pending.completionDate = nil
        var canceled = make("放弃", "2026-07-01T01:00:00Z")
        canceled.setCanceled(true)
        let records = [pending,canceled,make("六月", "2026-06-30T15:59:00Z"),
                       make("其他", "2026-07-01T02:00:00Z","life"),make("无日期","")]
        var options = Report.Options(year: 2026)
        options.listID = "work"
        options.period = .firstHalf
        #expect(report(records,options).count == 1)
        options.period = .q3
        #expect(report(records,options).count == 0)
        options.includePending = true
        options.includeCanceled = true
        let result = report(records,options)
        #expect(result.count == 2)
        #expect(result.completedCount == 0)
        #expect(result.missingCompletionCount == 1)
        #expect(result.markdown.contains("计划 -- 待办"))
        #expect(result.markdown.contains("放弃 -- 已取消"))
    }

    @Test func protectsManualTextAndInvalidFiles() throws {
        let task = make("一项", "2026-12-29T03:00:00Z")
        let original = report([task]).markdown
        let updated = report([make("新数据","2026-12-31T03:00:00Z")])
        let file = "\u{feff}手写\n" + original + "我的原文  \n"
        let windows = file.replacingOccurrences(of: "\n", with: "\r\n")
        let merged = try updated.updating(windows)
        #expect(merged.hasPrefix("\u{feff}手写\r\n"))
        #expect(merged.hasSuffix("我的原文  \r\n"))
        #expect(!merged.contains("一项"))
        #expect(merged.contains("新数据"))
        #expect(try updated.updating(merged) == merged)
        for invalid in ["未标记", original + original, original.replacingOccurrences(of: "BEGIN", with: "END"),
                        original.replacingOccurrences(of: "2026", with: "2025")] {
            #expect(throws: Report.UpdateError.self) { try updated.updating(invalid) }
        }
        #expect(throws: Report.UpdateError.self) { try report([]).updating(original) }
        var scoped = Report.Options(year: 2026)
        scoped.listID = "work"
        #expect(throws: Report.UpdateError.self) { try report([task],scoped).updating(original) }
    }

    @Test func completeSnapshotAndEscaping() throws {
        var items = (1...71).map { make("任务\($0)", "2026-12-29T03:00:00Z") }
        items[0].notesBody = "<!-- ThingsReminders weekly v1 2026 all END -->"
        let result = report(items)
        #expect(result.count == 71)
        #expect(result.markdown.contains("71、"))
        #expect(result.markdown.contains("&lt;!--"))
        #expect(try result.updating(result.markdown) == result.markdown)
    }
}
