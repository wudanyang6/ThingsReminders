import Foundation

/// Temporary, per-search filters for active tasks. A nil priority means all
/// levels, while TaskPriority.none specifically requests unprioritized tasks.
public struct QuickFindFilter: Equatable, Sendable {
    public enum Schedule: String, CaseIterable, Sendable {
        case any = "全部日期"
        case overdue = "已逾期"
        case today = "今天"
        case nextSevenDays = "未来七天"
        case unscheduled = "未排期"
    }

    public var schedule: Schedule
    public var priority: TaskPriority?
    public var tag: String?

    public init(schedule: Schedule = .any, priority: TaskPriority? = nil, tag: String? = nil) {
        self.schedule = schedule
        self.priority = priority
        self.tag = tag
    }

    public var isActive: Bool {
        schedule != .any || priority != nil || tag != nil
    }

    func predicate(now: Date, calendar: Calendar) -> (ReminderItem) -> Bool {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)
        let end = calendar.date(byAdding: .day, value: 8, to: today)
        return { item in
            guard !item.isCompleted, !item.isCanceled, !item.isSomeday else { return false }
            if let priority, priority != item.priority { return false }
            if let tag, !item.displayTags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                return false
            }
            let date = item.effectiveScheduleDate
            switch schedule {
            case .any: return true
            case .unscheduled: return date == nil
            case .overdue: return date.map { $0 < today } ?? false
            case .today:
                guard let date, let tomorrow else { return false }
                return date >= today && date < tomorrow
            case .nextSevenDays:
                guard let date, let tomorrow, let end else { return false }
                return date >= tomorrow && date < end
            }
        }
    }
}
