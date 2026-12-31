import Foundation

public enum SmartList: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case inbox
    case today
    case upcoming
    case anytime
    case someday
    case calendar
    case matrix
    case logbook

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .inbox: return "收件箱"
        case .today: return "今天"
        case .upcoming: return "计划"
        case .matrix: return "四象限"
        case .calendar: return "日历"
        case .anytime: return "随时"
        case .someday: return "某天"
        case .logbook: return "日志簿"
        }
    }

    public var systemImage: String {
        switch self {
        case .inbox: return "tray.fill"
        case .today: return "star.fill"
        case .upcoming: return "calendar"
        case .matrix: return "square.grid.2x2.fill"
        case .calendar: return "calendar.day.timeline.left"
        case .anytime: return "square.stack.3d.up.fill"
        case .someday: return "archivebox.fill"
        case .logbook: return "checkmark.circle.fill"
        }
    }

    public var accentColorHex: String {
        switch self {
        case .inbox: return "#2D8CFF"
        case .today: return "#F5B700"
        case .upcoming: return "#EB4D3D"
        case .matrix: return "#5075EB"
        case .calendar: return "#5856D6"
        case .anytime: return "#2BA89E"
        case .someday: return "#B59E6B"
        case .logbook: return "#34A853"
        }
    }

    public var emptyMessage: String {
        switch self {
        case .inbox: return "收件箱已清空"
        case .today: return "今天没有待办事项"
        case .upcoming: return "未来暂无计划事项"
        case .matrix: return "暂无待办事项"
        case .calendar: return "这一天暂无待办安排"
        case .anytime: return "暂无可随时处理的事项"
        case .someday: return "暂无标记为“某天”的事项"
        case .logbook: return "还没有已完成的事项"
        }
    }
}

public enum SidebarDestination: Hashable, Identifiable, Codable, Sendable {
    case smart(SmartList)
    case area(String)
    case project(String)

    public var id: String {
        switch self {
        case .smart(let smart): return "smart:\(smart.rawValue)"
        case .area(let areaID): return "area:\(areaID)"
        case .project(let projectID): return "project:\(projectID)"
        }
    }
}

/// Wraps a `SidebarDestination` with a unique per-request `UUID` so macOS SwiftUI
/// `WindowGroup(id:for:)` never deduplicates "新建窗口" / "在新窗口中打开" into an existing window.
public struct WindowOpenRequest: Hashable, Codable, Sendable {
    public let windowID: UUID
    public let destination: SidebarDestination

    public init(destination: SidebarDestination = .smart(.today), windowID: UUID = UUID()) {
        self.windowID = windowID
        self.destination = destination
    }
}
