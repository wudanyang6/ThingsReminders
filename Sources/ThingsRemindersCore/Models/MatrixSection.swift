import Foundation

public struct MatrixSection: Identifiable, Sendable {
    public static let order: [TaskPriority] = [.high, .medium, .low, .none]
    public let priority: TaskPriority
    public let open: [ReminderItem]
    public let history: [ReminderItem]
    public let historyCount: Int

    public var id: TaskPriority { priority }
    public var visibleItems: [ReminderItem] { open + history }

    public var title: String {
        switch priority {
        case .high: return "重要且紧急"
        case .medium: return "重要不紧急"
        case .low: return "不重要但紧急"
        case .none: return "不重要不紧急"
        }
    }
}
