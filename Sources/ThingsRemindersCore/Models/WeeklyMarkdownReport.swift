import Foundation

/// The file year follows the local civil year. A week that straddles New Year
/// keeps its ISO week number, but only contains days in the selected period.
public struct WeeklyMarkdownReport {
    public enum Period: String, CaseIterable {
        case year = "全年", firstHalf = "上半年", secondHalf = "下半年"
        case q1 = "第一季度", q2 = "第二季度", q3 = "第三季度", q4 = "第四季度"

        var months: ClosedRange<Int> {
            switch self {
            case .year: return 1...12
            case .firstHalf: return 1...6
            case .secondHalf: return 7...12
            case .q1: return 1...3
            case .q2: return 4...6
            case .q3: return 7...9
            case .q4: return 10...12
            }
        }
    }

    public struct Options: Equatable {
        public var year: Int
        public var period: Period = .year
        public var listID: String?
        public var includeNotes = true
        public var includeTimes = false
        public var includePending = false
        public var includeCanceled = false

        public init(year: Int) { self.year = year }
    }

    public enum UpdateError: LocalizedError {
        case scopeMismatch, invalidFile, empty
        public var errorDescription: String? {
            switch self {
            case .scopeMismatch: return "文件年份、清单或自动区域标记不匹配。请另存为新文件。"
            case .invalidFile: return "文件不是可更新的 UTF-8 年报，或自动区域标记有重复或缺失。"
            case .empty: return "没有符合条件的任务，已保留原文件。"
            }
        }
    }

    public let title: String
    public let count: Int
    public let completedCount: Int
    public let weekCount: Int
    public let missingCompletionCount: Int
    public let markdown: String
    private let begin: String
    private let end: String
    private let generated: String
    private let annual: Bool

    private struct Entry {
        let item: ReminderItem
        let date: Date
        let project: String
    }

    public init(items: [ReminderItem], lists: [ReminderList], options: Options, timeZone: TimeZone = .current) {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = timeZone
        let names = Dictionary(lists.map { ($0.id, $0.qualifiedDisplayTitle) }, uniquingKeysWith: { a, _ in a })
        let scope = options.listID.map { Data($0.utf8).base64EncodedString() } ?? "all"
        let key = "ThingsReminders weekly v1 \(options.year) \(scope)"
        begin = "<!-- \(key) BEGIN -->"
        end = "<!-- \(key) END -->"
        annual = options.period == .year
        let listName = options.listID.flatMap { names[$0] }
        title = "\(options.year)年\(annual ? "" : options.period.rawValue)工作记录" + (listName.map { " · \($0)" } ?? "")

        var weeks: [Date: [Entry]] = [:]
        var missing = 0
        var completed = 0
        var total = 0
        for item in items where options.listID == nil || options.listID == item.listID {
            let date: Date
            if item.isCanceled || item.isCompleted {
                guard !item.isCanceled || options.includeCanceled else { continue }
                guard let when = item.completionDate else { missing += 1; continue }
                date = when
            } else {
                guard options.includePending, let when = item.effectiveScheduleDate else { continue }
                date = when
            }
            guard cal.component(.year, from: date) == options.year,
                  options.period.months.contains(cal.component(.month, from: date)),
                  let monday = cal.dateInterval(of: .weekOfYear, for: date)?.start else { continue }
            let project = names[item.listID] ?? "未分类"
            weeks[monday, default: []].append(Entry(item: item, date: date, project: project))
            if item.isCompleted && !item.isCanceled { completed += 1 }
            total += 1
        }
        count = total
        completedCount = completed
        weekCount = weeks.count
        missingCompletionCount = missing
        func stamp(_ date: Date) -> String {
            let c = cal.dateComponents([.month, .day, .hour, .minute], from: date)
            return String(format: "%02d/%02d %02d:%02d", c.month!, c.day!, c.hour!, c.minute!)
        }
        var lines: [String] = []
        for monday in weeks.keys.sorted() {
            let week = cal.component(.weekOfYear, from: monday)
            let weekYear = cal.component(.yearForWeekOfYear, from: monday)
            let prefix = weekYear == options.year ? "" : "\(weekYear)年"
            lines += ["## \(prefix)第\(week)周计划", ""]
            let entries = weeks[monday, default: []].sorted {
                if $0.project != $1.project { return $0.project < $1.project }
                if $0.date != $1.date { return $0.date < $1.date }
                return $0.item.id < $1.item.id
            }
            var previous: String?
            for (index, entry) in entries.enumerated() {
                if previous != entry.project && listName == nil {
                    lines += ["### \(Self.plain(entry.project))", ""]
                    previous = entry.project
                }
                let item = entry.item
                let status = item.isCanceled ? "已取消" : item.isCompleted ? "已完成" : "待办"
                let showTime = options.includeTimes && (item.isCompleted || item.isCanceled || item.hasDueTime)
                let time = showTime ? "（\(stamp(entry.date))）" : ""
                let tags = item.displayTags.map { " #\(Self.plain($0))" }.joined()
                lines.append("\(index + 1)、\(Self.plain(item.title)) -- \(status)\(time)\(tags)")
                if options.includeNotes {
                    for line in item.notesBody.split(whereSeparator: \.isNewline) {
                        let value = line.trimmingCharacters(in: .whitespaces)
                        if !value.isEmpty { lines.append("- \(Self.plain(value))") }
                    }
                    for task in item.checklist {
                        lines.append("- \(Self.plain(task.title))\(task.isCompleted ? " -- 已完成" : "")")
                    }
                }
                lines.append("")
            }
        }
        generated = lines.joined(separator: "\n")
        let body = annual ? "\(begin)\n\(generated)\n\(end)\n" : generated
        markdown = "# \(Self.plain(title))\n\n\(body)\n## 我的总结\n\n"
    }

    private static func plain(_ text: String) -> String {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return flat.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: #"([\\*_~\[\]\x60])"#, with: #"\\$1"#, options: .regularExpression)
    }

    /// Replace only the generated region. Do not normalize manual text, BOM or newlines.
    public func updating(_ original: String) throws -> String {
        guard annual else { throw UpdateError.scopeMismatch }
        guard count > 0 else { throw UpdateError.empty }
        let rows = original.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let markers = rows.filter { $0.hasPrefix("<!-- ThingsReminders weekly ") }
        guard markers.count == 2 else { throw UpdateError.invalidFile }
        guard markers[0] == begin, markers[1] == end else { throw UpdateError.scopeMismatch }
        let start = markers[0].endIndex
        let finish = markers[1].startIndex
        let newline = original[start] == "\r\n" ? "\r\n" : "\n"
        let replacement = generated.replacingOccurrences(of: "\n", with: newline)
        return String(original[..<start]) + newline + replacement + newline + String(original[finish...])
    }
}
