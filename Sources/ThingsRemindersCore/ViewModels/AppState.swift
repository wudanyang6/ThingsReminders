import Foundation
import Observation

public struct TaskDisplayEntry: Identifiable, Sendable {
    public let item: ReminderItem
    public let depth: Int
    public let parentReminder: ReminderItem?
    public let isNestedUnderParent: Bool
    public let subtaskCount: Int
    public let completedSubtaskCount: Int
    public let isSubtasksCollapsed: Bool

    public var id: String { item.id }

    public init(
        item: ReminderItem,
        depth: Int = 0,
        parentReminder: ReminderItem? = nil,
        isNestedUnderParent: Bool = false,
        subtaskCount: Int = 0,
        completedSubtaskCount: Int = 0,
        isSubtasksCollapsed: Bool = false
    ) {
        self.item = item
        self.depth = depth
        self.parentReminder = parentReminder
        self.isNestedUnderParent = isNestedUnderParent
        self.subtaskCount = subtaskCount
        self.completedSubtaskCount = completedSubtaskCount
        self.isSubtasksCollapsed = isSubtasksCollapsed
    }
}

public struct LogbookPage: Sendable {
    public let sections: [ReminderSection]
    public let displayedCount: Int
    public let totalCount: Int

    public var remainingCount: Int {
        max(0, totalCount - displayedCount)
    }

    public var hasMore: Bool {
        displayedCount < totalCount
    }

    public init(sections: [ReminderSection], displayedCount: Int, totalCount: Int) {
        self.sections = sections
        self.displayedCount = displayedCount
        self.totalCount = totalCount
    }
}

public struct ReminderSection: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let accentHex: String?
    public let listID: String?
    public let date: Date?
    public let items: [ReminderItem]

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        accentHex: String? = nil,
        listID: String? = nil,
        date: Date? = nil,
        items: [ReminderItem]
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.accentHex = accentHex
        self.listID = listID
        self.date = date
        self.items = items
    }
}

public enum QuickFindMatch: Identifiable, Hashable, Sendable {
    case destination(SidebarDestination, title: String, subtitle: String, colorHex: String, systemImage: String)
    case tag(String, count: Int)
    case reminder(ReminderItem, listTitle: String, listColorHex: String)

    public var id: String {
        switch self {
        case .destination(let dest, _, _, _, _): return "dest:\(dest.id)"
        case .tag(let tag, _): return "tag:\(tag.lowercased())"
        case .reminder(let item, _, _): return "rem:\(item.id)"
        }
    }
}

public struct UndoToast: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let message: String
    public let undoItemID: String?
    public let previousItemState: ReminderItem?
    public let wasDeleted: Bool
    public let canUndo: Bool

    public init(
        id: UUID = UUID(),
        message: String,
        undoItemID: String? = nil,
        previousItemState: ReminderItem? = nil,
        wasDeleted: Bool = false,
        canUndo: Bool = false
    ) {
        self.id = id
        self.message = message
        self.undoItemID = undoItemID
        self.previousItemState = previousItemState
        self.wasDeleted = wasDeleted
        self.canUndo = canUndo || previousItemState != nil
    }
}

public struct ProjectMergeRequest: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sourceListID: String
    public let sourceTitle: String
    public let targetListID: String
    public let targetTitle: String
    public let taskCount: Int

    public init(
        id: UUID = UUID(),
        sourceListID: String,
        sourceTitle: String,
        targetListID: String,
        targetTitle: String,
        taskCount: Int
    ) {
        self.id = id
        self.sourceListID = sourceListID
        self.sourceTitle = sourceTitle
        self.targetListID = targetListID
        self.targetTitle = targetTitle
        self.taskCount = taskCount
    }
}

public struct UndoSnapshot: Sendable {
    /// State before the operation (`nil` when the item was created).
    public let previous: ReminderItem?
    /// State after the operation (`nil` when the item was deleted).
    public let after: ReminderItem?

    public init(previous: ReminderItem?, after: ReminderItem?) {
        self.previous = previous
        self.after = after
    }
}

public struct UndoEntry: Identifiable, Sendable {
    public let id: UUID
    public let description: String
    public let snapshots: [UndoSnapshot]

    public init(id: UUID = UUID(), description: String, snapshots: [UndoSnapshot]) {
        self.id = id
        self.description = description
        self.snapshots = snapshots
    }
}

@MainActor
@Observable
public final class AppState {
    public let bridge: SharedAppBridge

    public var authState: RemindersAuthState {
        didSet {
            if oldValue != authState {
                syncBridgeTodayBadgeCount()
            }
        }
    }
    public var calendarAuthState: CalendarAuthState
    public var lists: [ReminderList] = [] {
        didSet {
            invalidateListDerivedCaches()
            syncBridgeTodayBadgeCount()
        }
    }
    public var reminders: [ReminderItem] = [] {
        didSet {
            invalidateReminderDerivedCaches()
            syncBridgeTodayBadgeCount()
        }
    }
    public var systemCalendars: [SystemCalendarInfo] = []
    public var calendarEvents: [CalendarEventItem] = []

    public var hiddenSystemCalendarIDs: Set<String> {
        get { bridge.hiddenSystemCalendarIDs }
        set { bridge.hiddenSystemCalendarIDs = newValue }
    }

    public static let defaultLogbookPageSize: Int = 50
    public var logbookPageSize: Int = AppState.defaultLogbookPageSize
    public var logbookDisplayLimit: Int = AppState.defaultLogbookPageSize

    public var selectedDestination: SidebarDestination = .smart(.today) {
        didSet {
            if oldValue != selectedDestination {
                if !isNavigatingHistory {
                    destinationHistory.append(oldValue)
                    if destinationHistory.count > 40 {
                        destinationHistory.removeFirst()
                    }
                    destinationForwardStack.removeAll()
                }
                if !preserveSelectionOnNextNavigation {
                    selectedReminderID = nil
                    selectedReminderIDs = []
                    selectionAnchorID = nil
                }
                preserveSelectionOnNextNavigation = false
                selectedTagFilter = nil
                expandedReminderID = nil
                logbookDisplayLimit = max(1, logbookPageSize)
            }
        }
    }

    public var selectedReminderID: String? {
        didSet {
            if !isUpdatingSelectionSet {
                isUpdatingSelectionSet = true
                if let id = selectedReminderID {
                    if !selectedReminderIDs.contains(id) {
                        selectedReminderIDs = [id]
                    }
                    selectionAnchorID = id
                } else {
                    selectedReminderIDs = []
                    selectionAnchorID = nil
                }
                isUpdatingSelectionSet = false
            }
        }
    }
    public var selectedReminderIDs: Set<String> = []
    public private(set) var newEntryID: String?
    public var expandedReminderID: String? {
        didSet {
            if newEntryID != expandedReminderID { newEntryID = nil }
            if oldValue != nil && oldValue != expandedReminderID && hasPendingRefresh {
                hasPendingRefresh = false
                scheduleDebouncedRefresh()
            }
        }
    }
    public var selectedTagFilter: String? {
        didSet {
            if oldValue != selectedTagFilter {
                logbookDisplayLimit = max(1, logbookPageSize)
            }
        }
    }
    public var calendarSelectedDate: Date = Calendar.current.startOfDay(for: Date())

    public var isQuickFindPresented: Bool = false
    public var quickFindInitialQuery: String = ""
    public var isQuickEntryPresented: Bool = false
    public var isNewListSheetPresented: Bool = false
    public var areaBeingEdited: AreaGroup?
    public var projectListBeingEdited: ReminderList?
    public var isWhenPopoverForSelectionPresented: Bool = false
    public var isMovePopoverForSelectionPresented: Bool = false
    public var isTagsPopoverForSelectionPresented: Bool = false
    public var isRowPopoverPresented: Bool = false
    public var focusRecurrenceInWhenPopover: Bool = false
    public var focusDeadlineInWhenPopover: Bool = false
    public var pendingMergeRequest: ProjectMergeRequest?
    public var isTagsManagerPresented: Bool = false
    public var isShortcutsHelpPresented: Bool = false
    public var isNewProjectSheetPresented: Bool = false
    public var isThings3ImportPresented: Bool = false
    public var newProjectAreaName: String?
    public var isSidebarVisible: Bool = true
    public var isBottomToolbarVisible: Bool = true
    public var checklistAddTrigger: UUID?
    public var subtaskAddTrigger: UUID?
    public var commitExpandedTrigger: UUID?

    public var copiedReminderIDs: [String] {
        get { bridge.copiedReminderIDs }
        set { bridge.copiedReminderIDs = newValue }
    }

    public var collapsedAreaIDs: Set<String> {
        get { bridge.collapsedAreaIDs }
        set { bridge.collapsedAreaIDs = newValue }
    }

    public var showCompletedInUserList: Bool = false
    public var isLoading: Bool = false
    public var lastSyncedAt: Date?
    public var errorMessage: String?
    public var toast: UndoToast?

    private final class ObserverTokenBox: @unchecked Sendable {
        var token: UUID?
    }

    private let store: RemindersStoreProtocol
    private nonisolated(unsafe) let storeForDeinit: RemindersStoreProtocol
    private let observerTokenBox = ObserverTokenBox()

    private static let inboxTitleNames: Set<String> = ["收件箱", "inbox"]
    private static let reservedAreaNames: Set<String> = ["收件箱", "inbox", "已归档", "archive", "某天", "someday", "项目", "project"]
    private static let standaloneProjectOrderKey = "__standalone__"
    private static let maxUndoStackSize = 50

    private static let monthDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter
    }()

    private static let weekdayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "EEEE"
        return formatter
    }()

    private static let yearMonthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月"
        return formatter
    }()

    private var toastDismissTask: Task<Void, Never>?
    private var reloadDebounceTask: Task<Void, Never>?
    private var hasPendingRefresh: Bool = false
    private var refreshGeneration: UInt64 = 0
    private var destinationHistory: [SidebarDestination] = []
    private var destinationForwardStack: [SidebarDestination] = []
    private var isNavigatingHistory: Bool = false
    private var preserveSelectionOnNextNavigation: Bool = false
    private var isUpdatingSelectionSet: Bool = false
    private var isApplyingBulkSnapshot: Bool = false
    private var selectionAnchorID: String?
    private var undoStack: [UndoEntry] = []
    private var redoStack: [UndoEntry] = []
    private var pendingCustomUndo: (@MainActor () async -> Void)?
    private struct SidebarCountsSnapshot {
        let dayStart: Date
        let inbox: Int
        let today: Int
        let overdue: Int
        let upcoming: Int
        let anytime: Int
        let someday: Int
    }

    private var loadedEventRange: (start: Date, end: Date)?
    @ObservationIgnored private var lastCalendarSyncedAt: Date?

    @ObservationIgnored private var cachedListsByID: [String: ReminderList]?
    @ObservationIgnored private var cachedInboxListIDs: Set<String>?
    @ObservationIgnored private var cachedInactiveListIDs: Set<String>?
    @ObservationIgnored private var cachedCategorizedLists: [ReminderList]?
    @ObservationIgnored private var cachedActiveCategorizedLists: [ReminderList]?
    @ObservationIgnored private var cachedAllProjectLists: [ReminderList]?
    @ObservationIgnored private var cachedSomedayProjectLists: [ReminderList]?
    @ObservationIgnored private var cachedArchivedAreaGroups: [AreaGroup]?
    @ObservationIgnored private var cachedArchivedStandaloneProjects: [ReminderList]?
    @ObservationIgnored private var cachedAllAreaGroups: [AreaGroup]?
    @ObservationIgnored private var cachedAreaGroupByLowerName: [String: AreaGroup]?
    @ObservationIgnored private var cachedActiveAreaGroups: [AreaGroup]?
    @ObservationIgnored private var cachedStandaloneProjects: [ReminderList]?
    @ObservationIgnored private var cachedAreaOrderSnapshot: [String]?
    @ObservationIgnored private var cachedProjectOrderSnapshot: [String: [String]]?

    @ObservationIgnored private var cachedReminderByID: [String: ReminderItem]?
    @ObservationIgnored private var cachedAllKnownTags: [String]?
    @ObservationIgnored private var cachedSortedCompletedReminders: [ReminderItem]?
    @ObservationIgnored private var cachedLogbookTags: [String]?
    @ObservationIgnored private var cachedProgressByListID: [String: (completed: Int, total: Int)]?
    @ObservationIgnored private var cachedOpenReminders: [ReminderItem]?
    @ObservationIgnored private var cachedOpenRemindersByListID: [String: [ReminderItem]]?
    @ObservationIgnored private var cachedOpenCountByListID: [String: Int]?
    @ObservationIgnored private var cachedOpenTagCounts: [String: Int]?
    @ObservationIgnored private var cachedReminderByLinkID: [String: ReminderItem]?
    @ObservationIgnored private var cachedChildrenByParentID: [String: [ReminderItem]]?
    @ObservationIgnored private var cachedSubtaskProgressByParentID: [String: (completed: Int, total: Int)]?
    @ObservationIgnored private var cachedSidebarCounts: SidebarCountsSnapshot?

    private func invalidateListDerivedCaches() {
        cachedListsByID = nil
        cachedInboxListIDs = nil
        cachedInactiveListIDs = nil
        cachedCategorizedLists = nil
        cachedActiveCategorizedLists = nil
        cachedAllProjectLists = nil
        cachedSomedayProjectLists = nil
        cachedArchivedAreaGroups = nil
        cachedArchivedStandaloneProjects = nil
        cachedAllAreaGroups = nil
        cachedAreaGroupByLowerName = nil
        cachedActiveAreaGroups = nil
        cachedStandaloneProjects = nil
        cachedAreaOrderSnapshot = nil
        cachedProjectOrderSnapshot = nil
        cachedSidebarCounts = nil
    }

    private func invalidateReminderDerivedCaches() {
        cachedReminderByID = nil
        cachedAllKnownTags = nil
        cachedSortedCompletedReminders = nil
        cachedLogbookTags = nil
        cachedProgressByListID = nil
        cachedOpenReminders = nil
        cachedOpenRemindersByListID = nil
        cachedOpenCountByListID = nil
        cachedOpenTagCounts = nil
        cachedReminderByLinkID = nil
        cachedChildrenByParentID = nil
        cachedSubtaskProgressByParentID = nil
        cachedSidebarCounts = nil
    }

    public var windowTitle: String {
        "\(currentTitle) — ThingsReminders"
    }

    public var isAnyOverlayOrSheetPresented: Bool {
        isQuickFindPresented
            || isQuickEntryPresented
            || isNewListSheetPresented
            || isNewProjectSheetPresented
            || isThings3ImportPresented
            || areaBeingEdited != nil
            || projectListBeingEdited != nil
            || pendingMergeRequest != nil
            || isTagsManagerPresented
            || isShortcutsHelpPresented
            || isWhenPopoverForSelectionPresented
            || isMovePopoverForSelectionPresented
            || isTagsPopoverForSelectionPresented
            || isRowPopoverPresented
    }

    public var canGoBack: Bool {
        !destinationHistory.isEmpty
    }

    public var canGoForward: Bool {
        !destinationForwardStack.isEmpty
    }

    public var canUndo: Bool {
        !undoStack.isEmpty
    }

    public var canRedo: Bool {
        !redoStack.isEmpty
    }

    public init(
        store: RemindersStoreProtocol,
        initialDestination: SidebarDestination = .smart(.today),
        bridge: SharedAppBridge? = nil
    ) {
        self.store = store
        self.storeForDeinit = store
        self.bridge = bridge ?? SharedAppBridge()
        if self.bridge.hasLoadedSnapshot {
            self.lists = self.bridge.cachedLists
            self.reminders = self.bridge.cachedReminders
        }
        self.calendarAuthState = store.calendarAuthorizationState()
        self.systemCalendars = self.bridge.cachedSystemCalendars
        self.calendarEvents = self.bridge.cachedCalendarEvents
        if let start = self.bridge.cachedEventRangeStart, let end = self.bridge.cachedEventRangeEnd {
            self.loadedEventRange = (start: start, end: end)
        }
        self.selectedDestination = initialDestination
        self.authState = store.authorizationState()
        if self.authState != .fullAccess {
            self.bridge.updateTodayBadgeCount(0)
        } else if self.bridge.hasLoadedSnapshot {
            self.syncBridgeTodayBadgeCount()
        }
        self.observerTokenBox.token = store.startObservingChanges { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleDebouncedRefresh()
            }
        }
    }

    deinit {
        if let token = observerTokenBox.token {
            storeForDeinit.stopObservingChanges(token)
        }
    }

    // MARK: - Loading & Authorization

    public func bootstrap() async {
        authState = store.authorizationState()
        if authState == .fullAccess {
            await refresh()
        } else {
            calendarAuthState = store.calendarAuthorizationState()
            if calendarAuthState == .fullAccess {
                await refreshCalendarEvents(around: calendarSelectedDate, force: true)
            }
        }
    }

    public func requestAuthorizationAndLoad() async {
        errorMessage = nil
        do {
            let granted = try await store.requestAccess()
            authState = granted ? .fullAccess : store.authorizationState()
            if authState == .fullAccess {
                await refresh()
            }
        } catch {
            authState = store.authorizationState()
            errorMessage = error.localizedDescription
        }
    }

    public func refresh(showLoading: Bool = true, includeCalendarIfFresh: Bool = true) async {
        authState = store.authorizationState()
        guard authState == .fullAccess else { return }

        refreshGeneration &+= 1
        let generation = refreshGeneration
        hasPendingRefresh = false
        reloadDebounceTask?.cancel()

        if showLoading {
            isLoading = true
        }
        defer {
            if showLoading && generation == refreshGeneration {
                isLoading = false
            }
        }

        do {
            let canFetchCalendarAuth = (store.calendarAuthorizationState() == .fullAccess)
            let anchorDate = calendarSelectedDate
            let isCalendarFresh: Bool = {
                guard !includeCalendarIfFresh,
                      let lastCalendarSyncedAt,
                      Date().timeIntervalSince(lastCalendarSyncedAt) < 60,
                      let loaded = loadedEventRange,
                      !systemCalendars.isEmpty,
                      let reqStart = Calendar.current.date(byAdding: .month, value: -1, to: Calendar.current.startOfDay(for: anchorDate)),
                      let reqEnd = Calendar.current.date(byAdding: .month, value: 2, to: Calendar.current.startOfDay(for: anchorDate)) else {
                    return false
                }
                return loaded.start <= reqStart && loaded.end >= reqEnd
            }()
            let shouldFetchCalendar = canFetchCalendarAuth && !isCalendarFresh
            let eventRange = shouldFetchCalendar ? calendarFetchRange(around: anchorDate, calendar: .current) : nil

            async let fetchedListsTask = store.fetchLists()
            async let fetchedRemindersTask = store.fetchAllReminders()
            async let fetchedCalendarsTask: [SystemCalendarInfo] = shouldFetchCalendar ? await store.fetchSystemCalendars() : []
            async let fetchedEventsResultTask: Result<[CalendarEventItem], Error>? = {
                guard shouldFetchCalendar, let eventRange else { return nil }
                do {
                    return .success(try await store.fetchCalendarEvents(from: eventRange.start, to: eventRange.end))
                } catch {
                    return .failure(error)
                }
            }()

            let (fetchedLists, fetchedReminders) = try await (fetchedListsTask, fetchedRemindersTask)
            guard generation == refreshGeneration else { return }

            let partitioned = AppConfigCodec.partition(fetchedReminders)
            RemindersAppConfigStore.applyFetchedConfig(partitioned.configReminder, to: bridge)

            let listsChanged = (lists != fetchedLists)
            let remindersChanged = (reminders != partitioned.userReminders)
            isApplyingBulkSnapshot = true
            if listsChanged {
                lists = fetchedLists
                bridge.cachedLists = fetchedLists
            }
            if remindersChanged {
                reminders = partitioned.userReminders
                bridge.cachedReminders = partitioned.userReminders
            }
            isApplyingBulkSnapshot = false
            bridge.hasLoadedSnapshot = true
            if listsChanged || remindersChanged {
                syncBridgeTodayBadgeCount()
            }
            lastSyncedAt = Date()
            errorMessage = nil

            if listsChanged {
                let validAreaNames = Set(allAreaGroups.map(\.name))
                bridge.pruneCollapsedAreas(validAreaNames: validAreaNames)
                bridge.pruneManualAreaOrder(validAreaNames: validAreaNames)
                var validProjectIDsByArea: [String: Set<String>] = [:]
                for group in allAreaGroups where !group.projectLists.isEmpty {
                    validProjectIDsByArea[group.name.lowercased()] = Set(group.projectLists.map(\.id))
                }
                if !standaloneProjects.isEmpty {
                    validProjectIDsByArea[Self.standaloneProjectOrderKey] = Set(standaloneProjects.map(\.id))
                }
                bridge.pruneManualProjectOrder(validProjectIDsByArea: validProjectIDsByArea)

                // Keep selected destination valid if an Area or Project list was deleted externally.
                switch selectedDestination {
                case .area(let areaName):
                    if areaGroup(named: areaName) == nil {
                        selectedDestination = .smart(.today)
                    }
                case .project(let listID):
                    if projectList(for: listID) == nil {
                        selectedDestination = .smart(.today)
                    }
                case .smart:
                    break
                }
            }

            calendarAuthState = store.calendarAuthorizationState()
            if shouldFetchCalendar, calendarAuthState == .fullAccess, let eventRange {
                let fetchedCalendars = await fetchedCalendarsTask
                let fetchedEventsResult = await fetchedEventsResultTask
                guard generation == refreshGeneration else { return }
                switch fetchedEventsResult {
                case .success(let fetchedEvents):
                    applyCalendarSnapshot(
                        calendars: fetchedCalendars,
                        events: fetchedEvents,
                        rangeStart: eventRange.start,
                        rangeEnd: eventRange.end
                    )
                case .failure(let calendarError):
                    errorMessage = calendarError.localizedDescription
                case nil:
                    await refreshCalendarEvents(around: anchorDate, force: true)
                }
            } else if calendarAuthState == .fullAccess && !isCalendarFresh {
                await refreshCalendarEvents(around: calendarSelectedDate, force: true)
            }
        } catch {
            guard generation == refreshGeneration else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func scheduleDebouncedRefresh() {
        if expandedReminderID != nil {
            hasPendingRefresh = true
            return
        }
        reloadDebounceTask?.cancel()
        reloadDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            if self.expandedReminderID != nil {
                self.hasPendingRefresh = true
                return
            }
            await self.refresh(showLoading: !self.bridge.hasLoadedSnapshot, includeCalendarIfFresh: false)
        }
    }

    // MARK: - System Calendar Events (EventKit, Zero Local Persistence)

    public func requestCalendarAccessAndLoad(around anchorDate: Date = Date(), calendar: Calendar = .current) async {
        bridge.hasAttemptedCalendarAuthPrompt = true
        do {
            let granted = try await store.requestCalendarAccess()
            calendarAuthState = granted ? .fullAccess : store.calendarAuthorizationState()
            if calendarAuthState == .fullAccess {
                await refreshCalendarEvents(around: anchorDate, calendar: calendar, force: true)
            }
        } catch {
            calendarAuthState = store.calendarAuthorizationState()
            errorMessage = error.localizedDescription
        }
    }

    public func ensureCalendarEventsLoaded(covering anchorDate: Date, calendar: Calendar = .current) async {
        calendarAuthState = store.calendarAuthorizationState()
        guard calendarAuthState == .fullAccess else { return }
        let anchorStart = calendar.startOfDay(for: anchorDate)
        guard let reqStart = calendar.date(byAdding: .month, value: -1, to: anchorStart),
              let reqEnd = calendar.date(byAdding: .month, value: 2, to: anchorStart) else {
            return
        }
        if let loaded = loadedEventRange,
           !systemCalendars.isEmpty,
           loaded.start <= reqStart,
           loaded.end >= reqEnd {
            return
        }
        await refreshCalendarEvents(around: anchorDate, calendar: calendar, force: false)
    }

    private func calendarFetchRange(around anchorDate: Date, calendar: Calendar) -> (start: Date, end: Date)? {
        let todayStart = calendar.startOfDay(for: Date())
        let anchorStart = calendar.startOfDay(for: anchorDate)
        guard let baseStart = calendar.date(byAdding: .month, value: -1, to: todayStart),
              let baseEnd = calendar.date(byAdding: .month, value: 3, to: todayStart),
              let anchorMin = calendar.date(byAdding: .month, value: -1, to: anchorStart),
              let anchorMax = calendar.date(byAdding: .month, value: 2, to: anchorStart),
              let clampMin = calendar.date(byAdding: .month, value: -18, to: anchorStart),
              let clampMax = calendar.date(byAdding: .month, value: 18, to: anchorStart) else {
            return nil
        }
        return (
            start: max(clampMin, min(baseStart, anchorMin)),
            end: min(clampMax, max(baseEnd, anchorMax))
        )
    }

    private func applyCalendarSnapshot(
        calendars fetchedCalendars: [SystemCalendarInfo],
        events fetchedEvents: [CalendarEventItem],
        rangeStart: Date,
        rangeEnd: Date
    ) {
        systemCalendars = fetchedCalendars
        calendarEvents = fetchedEvents
        loadedEventRange = (start: rangeStart, end: rangeEnd)
        lastCalendarSyncedAt = Date()
        bridge.cachedSystemCalendars = fetchedCalendars
        bridge.cachedCalendarEvents = fetchedEvents
        bridge.cachedEventRangeStart = rangeStart
        bridge.cachedEventRangeEnd = rangeEnd

        let validIDs = Set(fetchedCalendars.map(\.id))
        let prunedHidden = bridge.hiddenSystemCalendarIDs.intersection(validIDs)
        if prunedHidden != bridge.hiddenSystemCalendarIDs {
            bridge.hiddenSystemCalendarIDs = prunedHidden
        }
    }

    public func refreshCalendarEvents(around anchorDate: Date = Date(), calendar: Calendar = .current, force: Bool = true) async {
        calendarAuthState = store.calendarAuthorizationState()
        guard calendarAuthState == .fullAccess else {
            systemCalendars = []
            calendarEvents = []
            loadedEventRange = nil
            bridge.cachedSystemCalendars = []
            bridge.cachedCalendarEvents = []
            bridge.cachedEventRangeStart = nil
            bridge.cachedEventRangeEnd = nil
            return
        }

        guard let range = calendarFetchRange(around: anchorDate, calendar: calendar) else {
            return
        }

        if !force,
           let loaded = loadedEventRange,
           !systemCalendars.isEmpty,
           loaded.start <= range.start,
           loaded.end >= range.end {
            return
        }

        async let fetchedCalendarsTask = store.fetchSystemCalendars()
        do {
            let fetchedEvents = try await store.fetchCalendarEvents(from: range.start, to: range.end)
            let fetchedCalendars = await fetchedCalendarsTask
            applyCalendarSnapshot(
                calendars: fetchedCalendars,
                events: fetchedEvents,
                rangeStart: range.start,
                rangeEnd: range.end
            )
        } catch {
            // Preserve reminders usability if reading calendar events fails.
            errorMessage = error.localizedDescription
        }
    }

    public func toggleSystemCalendarVisibility(_ calendarID: String) {
        if bridge.hiddenSystemCalendarIDs.contains(calendarID) {
            bridge.hiddenSystemCalendarIDs.remove(calendarID)
        } else {
            bridge.hiddenSystemCalendarIDs.insert(calendarID)
        }
    }

    public func showAllSystemCalendars() {
        bridge.hiddenSystemCalendarIDs.removeAll()
    }

    public func visibleCalendarEvents(onDay date: Date, calendar: Calendar = .current) -> [CalendarEventItem] {
        let hidden = hiddenSystemCalendarIDs
        return calendarEvents
            .filter { !hidden.contains($0.calendarID) && $0.spans(day: date, calendar: calendar) }
            .sorted(by: Self.calendarEventSort)
    }

    public func calendarEventsGroupedByDay(forDays days: [Date], calendar: Calendar = .current) -> [Date: [CalendarEventItem]] {
        let hidden = hiddenSystemCalendarIDs
        let events = calendarEvents
        guard !events.isEmpty, !days.isEmpty else { return [:] }

        let dayStarts = Array(Set(days.map { calendar.startOfDay(for: $0) })).sorted()
        guard let rangeStart = dayStarts.first,
              let lastDayStart = dayStarts.last,
              let rangeEnd = calendar.date(byAdding: .day, value: 1, to: lastDayStart) else {
            return [:]
        }
        let daySet = Set(dayStarts)

        var result: [Date: [CalendarEventItem]] = [:]
        for event in events {
            guard !hidden.contains(event.calendarID) else { continue }
            if event.isAllDay {
                let startDay = calendar.startOfDay(for: event.startDate)
                let endDay = max(startDay, calendar.startOfDay(for: event.endDate))
                guard endDay >= rangeStart, startDay < rangeEnd else { continue }
                if startDay == endDay {
                    if daySet.contains(startDay) {
                        result[startDay, default: []].append(event)
                    }
                } else {
                    for day in dayStarts where day >= startDay {
                        if day > endDay { break }
                        result[day, default: []].append(event)
                    }
                }
            } else if event.endDate <= event.startDate {
                guard event.startDate >= rangeStart, event.startDate < rangeEnd else { continue }
                let startDay = calendar.startOfDay(for: event.startDate)
                if daySet.contains(startDay) {
                    result[startDay, default: []].append(event)
                }
            } else {
                guard event.endDate > rangeStart, event.startDate < rangeEnd else { continue }
                let startDay = calendar.startOfDay(for: event.startDate)
                let rawEndDay = calendar.startOfDay(for: event.endDate)
                let lastDay = (event.endDate == rawEndDay)
                    ? (calendar.date(byAdding: .day, value: -1, to: rawEndDay) ?? rawEndDay)
                    : rawEndDay
                if startDay == lastDay {
                    if daySet.contains(startDay) {
                        result[startDay, default: []].append(event)
                    }
                } else {
                    for day in dayStarts where day >= startDay {
                        if day > lastDay { break }
                        result[day, default: []].append(event)
                    }
                }
            }
        }

        for key in result.keys {
            result[key]?.sort(by: Self.calendarEventSort)
        }
        return result
    }

    private static func calendarEventSort(_ lhs: CalendarEventItem, _ rhs: CalendarEventItem) -> Bool {
        if lhs.isAllDay != rhs.isAllDay {
            return lhs.isAllDay
        }
        if lhs.isAllDay {
            let calCmp = lhs.calendarTitle.localizedStandardCompare(rhs.calendarTitle)
            if calCmp != .orderedSame { return calCmp == .orderedAscending }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
        if lhs.startDate != rhs.startDate {
            return lhs.startDate < rhs.startDate
        }
        if lhs.endDate != rhs.endDate {
            return lhs.endDate < rhs.endDate
        }
        return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
    }

    // MARK: - List Helpers

    public var defaultList: ReminderList? {
        lists.first(where: \.isDefault) ?? lists.first
    }

    /// Lists that act as the uncategorized Inbox pool: automatically the system default
    /// plain list plus any plain list named "收件箱" / "Inbox". Project lists (`分区/项目`)
    /// and unrelated categorized Areas are never hijacked as Inbox.
    public var inboxListIDs: Set<String> {
        let currentLists = lists
        if let cache = cachedInboxListIDs {
            return cache
        }
        var ids: Set<String> = []
        for list in currentLists where !list.isProjectList && !list.isArchived && !list.isSomeday {
            let normalized = list.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if list.isDefault || Self.inboxTitleNames.contains(normalized) {
                ids.insert(list.id)
            }
        }
        cachedInboxListIDs = ids
        return ids
    }

    private var inactiveListIDs: Set<String> {
        let currentLists = lists
        if let cache = cachedInactiveListIDs {
            return cache
        }
        let pool = inboxListIDs
        var ids: Set<String> = []
        for list in currentLists where !pool.contains(list.id) && (list.isArchived || list.isSomeday) {
            ids.insert(list.id)
        }
        cachedInactiveListIDs = ids
        return ids
    }

    private var openReminders: [ReminderItem] {
        let currentReminders = reminders
        if let cache = cachedOpenReminders {
            return cache
        }
        let open = currentReminders.filter { !$0.isCompleted }
        cachedOpenReminders = open
        return open
    }

    private var openRemindersByListID: [String: [ReminderItem]] {
        _ = reminders
        if let cache = cachedOpenRemindersByListID {
            return cache
        }
        var map: [String: [ReminderItem]] = [:]
        for item in openReminders {
            map[item.listID, default: []].append(item)
        }
        cachedOpenRemindersByListID = map
        return map
    }

    private var openCountByListID: [String: Int] {
        _ = reminders
        if let cache = cachedOpenCountByListID {
            return cache
        }
        var map: [String: Int] = [:]
        for item in openReminders {
            map[item.listID, default: 0] &+= 1
        }
        cachedOpenCountByListID = map
        return map
    }

    public func openTagCounts() -> [String: Int] {
        _ = reminders
        if let cache = cachedOpenTagCounts {
            return cache
        }
        var counts: [String: Int] = [:]
        for item in openReminders {
            guard !item.tags.isEmpty else { continue }
            if item.tags.count == 1 {
                counts[item.tags[0].lowercased(), default: 0] &+= 1
            } else {
                var seen: Set<String> = []
                seen.reserveCapacity(item.tags.count)
                for tag in item.tags {
                    let key = tag.lowercased()
                    if seen.insert(key).inserted {
                        counts[key, default: 0] &+= 1
                    }
                }
            }
        }
        cachedOpenTagCounts = counts
        return counts
    }

    public func openCount(forTag tag: String) -> Int {
        openTagCounts()[tag.lowercased()] ?? 0
    }

    /// Primary writable destination list when creating a new Inbox item or moving back to Inbox.
    /// Skips read-only lists and never hijacks a categorized Area when the default list is a project list.
    public var primaryInboxList: ReminderList? {
        let writablePlain = lists.filter { !$0.isProjectList && !$0.isArchived && !$0.isSomeday && $0.allowsContentModifications }
        if let chinese = writablePlain.first(where: { $0.title.trimmingCharacters(in: .whitespacesAndNewlines) == "收件箱" }) {
            return chinese
        }
        if let english = writablePlain.first(where: { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "inbox" }) {
            return english
        }
        if let def = lists.first(where: \.isDefault), !def.isProjectList, !def.isArchived, !def.isSomeday, def.allowsContentModifications {
            return def
        }
        return nil
    }

    /// User lists representing categorized Areas and Projects (excludes Inbox-pool lists).
    public var categorizedLists: [ReminderList] {
        let currentLists = lists
        if let cache = cachedCategorizedLists {
            return cache
        }
        let pool = inboxListIDs
        let filtered = currentLists.filter { !pool.contains($0.id) }
        cachedCategorizedLists = filtered
        return filtered
    }

    // MARK: - Sub-To-Do Hierarchy (Stored via [parent:<externalID>] in EKReminder.notes)

    private func ensureSubtaskCaches() {
        let currentReminders = reminders
        if cachedReminderByLinkID != nil,
           cachedChildrenByParentID != nil,
           cachedSubtaskProgressByParentID != nil {
            return
        }

        var byLinkID: [String: ReminderItem] = Dictionary(minimumCapacity: currentReminders.count * 2)
        for item in currentReminders {
            byLinkID[item.id] = item
            let stable = item.stableLinkID
            if byLinkID[stable] == nil {
                byLinkID[stable] = item
            }
        }

        // Resolve parent -> children while guarding against self-links and cycles.
        var resolvedParentByChildID: [String: String] = [:]
        for item in currentReminders {
            guard let rawParentID = item.parentReminderID,
                  let parent = byLinkID[rawParentID],
                  parent.id != item.id else {
                continue
            }
            resolvedParentByChildID[item.id] = parent.id
        }

        func formsCycle(childID: String, startParentID: String) -> Bool {
            var current: String? = startParentID
            var seen: Set<String> = [childID]
            while let pid = current {
                if !seen.insert(pid).inserted {
                    return true
                }
                current = resolvedParentByChildID[pid]
            }
            return false
        }

        var childrenMap: [String: [ReminderItem]] = [:]
        var progressMap: [String: (completed: Int, total: Int)] = [:]

        for item in currentReminders {
            guard let parentID = resolvedParentByChildID[item.id],
                  !formsCycle(childID: item.id, startParentID: parentID) else {
                continue
            }
            childrenMap[parentID, default: []].append(item)
            if !item.isCanceled {
                var entry = progressMap[parentID] ?? (0, 0)
                entry.total &+= 1
                if item.isCompleted {
                    entry.completed &+= 1
                }
                progressMap[parentID] = entry
            }
        }

        for parentID in childrenMap.keys {
            childrenMap[parentID]?.sort { lhs, rhs in
                if lhs.isCompleted != rhs.isCompleted {
                    return !lhs.isCompleted
                }
                if lhs.isCompleted {
                    return (lhs.completionDate ?? .distantPast) > (rhs.completionDate ?? .distantPast)
                }
                return Self.defaultSort(lhs, rhs)
            }
        }

        cachedReminderByLinkID = byLinkID
        cachedChildrenByParentID = childrenMap
        cachedSubtaskProgressByParentID = progressMap
    }

    public func parentReminder(of item: ReminderItem) -> ReminderItem? {
        guard let rawParentID = item.parentReminderID, !rawParentID.isEmpty else { return nil }
        ensureSubtaskCaches()
        guard let parent = cachedReminderByLinkID?[rawParentID], parent.id != item.id else {
            return nil
        }
        return parent
    }

    private func isSubtaskBelongingToNonInboxParent(_ item: ReminderItem) -> Bool {
        guard let parent = parentReminder(of: item), !parent.isCompleted else { return false }
        let pool = inboxListIDs
        let parentInInbox = pool.contains(parent.listID)
            && parent.dueDate == nil
            && parent.startDate == nil
            && !parent.isSomeday
            && !parent.isAnytimeExplicit
        return !parentInInbox
    }

    public func directSubtasks(of parentID: String, includeCompleted: Bool = true) -> [ReminderItem] {
        ensureSubtaskCaches()
        let children = cachedChildrenByParentID?[parentID] ?? []
        if includeCompleted {
            return children
        }
        return children.filter { !$0.isCompleted }
    }

    public func allDescendantSubtasks(of parentID: String) -> [ReminderItem] {
        ensureSubtaskCaches()
        var result: [ReminderItem] = []
        var visited: Set<String> = [parentID]
        var queue: [String] = [parentID]
        while !queue.isEmpty {
            let current = queue.removeFirst()
            for child in cachedChildrenByParentID?[current] ?? [] {
                if visited.insert(child.id).inserted {
                    result.append(child)
                    queue.append(child.id)
                }
            }
        }
        return result
    }

    public func subtaskProgress(for parentID: String) -> (completed: Int, total: Int) {
        ensureSubtaskCaches()
        return cachedSubtaskProgressByParentID?[parentID] ?? (0, 0)
    }

    public func isSubtasksCollapsed(for parentID: String) -> Bool {
        bridge.collapsedSubtaskParentIDs.contains(parentID)
    }

    public func toggleSubtasksCollapsed(for parentID: String) {
        if bridge.collapsedSubtaskParentIDs.contains(parentID) {
            bridge.collapsedSubtaskParentIDs.remove(parentID)
        } else {
            bridge.collapsedSubtaskParentIDs.insert(parentID)
        }
    }

    private func wouldCreateCycle(childID: String, newParentID: String) -> Bool {
        if childID == newParentID { return true }
        ensureSubtaskCaches()
        var current: String? = newParentID
        var visited: Set<String> = [childID]
        while let pid = current {
            if !visited.insert(pid).inserted {
                return true
            }
            if let parent = cachedReminderByLinkID?[pid],
               let rawGrand = parent.parentReminderID {
                current = cachedReminderByLinkID?[rawGrand]?.id
            } else {
                current = nil
            }
        }
        return false
    }

    public func displayEntries(
        for baseItems: [ReminderItem],
        includeCompletedChildren: Bool,
        allowNesting: Bool = true,
        applyTagFilterToChildren: Bool = true
    ) -> [TaskDisplayEntry] {
        guard !baseItems.isEmpty else { return [] }
        ensureSubtaskCaches()

        func makeEntry(
            _ item: ReminderItem,
            depth: Int,
            isNested: Bool
        ) -> TaskDisplayEntry {
            let progress = cachedSubtaskProgressByParentID?[item.id] ?? (0, 0)
            let parent = parentReminder(of: item)
            return TaskDisplayEntry(
                item: item,
                depth: depth,
                parentReminder: parent,
                isNestedUnderParent: isNested,
                subtaskCount: progress.total,
                completedSubtaskCount: progress.completed,
                isSubtasksCollapsed: bridge.collapsedSubtaskParentIDs.contains(item.id)
            )
        }

        guard allowNesting else {
            return baseItems.map { makeEntry($0, depth: 0, isNested: false) }
        }

        let baseIDSet = Set(baseItems.map(\.id))
        let inactive = inactiveListIDs
        var emitted: Set<String> = []
        var result: [TaskDisplayEntry] = []
        result.reserveCapacity(baseItems.count)

        func emitNode(_ item: ReminderItem, depth: Int, isNested: Bool) {
            guard emitted.insert(item.id).inserted else { return }
            result.append(makeEntry(item, depth: depth, isNested: isNested))
            guard !bridge.collapsedSubtaskParentIDs.contains(item.id) else { return }

            let rawChildren = cachedChildrenByParentID?[item.id] ?? []
            guard !rawChildren.isEmpty else { return }
            for child in rawChildren {
                guard !emitted.contains(child.id) else { continue }
                if !includeCompletedChildren && child.isCompleted { continue }
                if !baseIDSet.contains(child.id) && inactive.contains(child.listID) { continue }
                if applyTagFilterToChildren && !matchesTagFilter(child) { continue }
                emitNode(child, depth: min(2, depth + 1), isNested: true)
            }
        }

        // First emit roots (items whose parent is not also present in this section).
        for item in baseItems {
            if let parent = parentReminder(of: item), baseIDSet.contains(parent.id) {
                continue
            }
            emitNode(item, depth: 0, isNested: false)
        }

        // Safety fallback for any un-emitted item (e.g., if a cycle slipped in).
        for item in baseItems where !emitted.contains(item.id) {
            emitNode(item, depth: 0, isNested: false)
        }

        return result
    }

    @discardableResult
    public func createSubtask(title: String, parentID: String) async -> ReminderItem? {
        guard authState == .fullAccess else { return nil }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, let parent = reminder(for: parentID) else { return nil }
        if let parentList = list(for: parent.listID), !parentList.allowsContentModifications {
            errorMessage = RemindersStoreError.listNotModifiable.localizedDescription
            return nil
        }

        var draft = ReminderDraft(
            title: cleanTitle,
            listID: parent.listID,
            parentReminderID: parent.stableLinkID
        )
        draft.recognizeSchedule()
        do {
            let created = try await store.createReminder(draft)
            reminders.append(created)
            bridge.collapsedSubtaskParentIDs.remove(parent.id)
            errorMessage = nil
            let msg = "已添加子待办「\(cleanTitle)」"
            recordUndo(description: msg, snapshots: [UndoSnapshot(previous: nil, after: created)])
            showToast(UndoToast(message: msg, canUndo: true))
            return created
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func setParentReminder(childIDs: [String], parentID: String?) async {
        guard authState == .fullAccess, !childIDs.isEmpty else { return }

        if let parentID {
            guard let parent = reminder(for: parentID) else { return }
            if let parentList = list(for: parent.listID), !parentList.allowsContentModifications {
                errorMessage = RemindersStoreError.listNotModifiable.localizedDescription
                return
            }
            let targetListIsCategorized = !inboxListIDs.contains(parent.listID)
            var snapshots: [UndoSnapshot] = []
            for childID in childIDs {
                guard !wouldCreateCycle(childID: childID, newParentID: parent.id),
                      var child = reminder(for: childID) else {
                    continue
                }
                if child.parentReminderID == parent.stableLinkID && child.listID == parent.listID {
                    continue
                }
                let previous = child
                child.parentReminderID = parent.stableLinkID
                child.listID = parent.listID
                if targetListIsCategorized {
                    child.setAnytimeTag(false)
                }
                if await saveItemResult(child) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: childID) ?? child))
                }
            }
            if !snapshots.isEmpty {
                bridge.collapsedSubtaskParentIDs.remove(parent.id)
                let msg = snapshots.count == 1
                    ? "已设为「\(parent.title)」的子待办"
                    : "已将 \(snapshots.count) 项设为「\(parent.title)」的子待办"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }
        } else {
            var snapshots: [UndoSnapshot] = []
            for childID in childIDs {
                guard var child = reminder(for: childID), child.isSubtask else { continue }
                let previous = child
                child.parentReminderID = nil
                if await saveItemResult(child) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: childID) ?? child))
                }
            }
            if !snapshots.isEmpty {
                let msg = snapshots.count == 1 ? "已移出为独立待办" : "已将 \(snapshots.count) 项移出为独立待办"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }
        }
    }

    public func detachSelectedFromParent() async {
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        await setParentReminder(childIDs: targets, parentID: nil)
    }

    public func requestAddSubtaskToSelected() {
        guard let id = selectedReminderID ?? activeSelectedIDs.first else { return }
        if expandedReminderID != id {
            expandedReminderID = id
        }
        subtaskAddTrigger = UUID()
    }

    public func navigateToParent(of childID: String) {
        guard let child = reminder(for: childID),
              let parent = parentReminder(of: child) else {
            return
        }
        let dest = destinationForReminder(parent)
        preserveSelectionOnNextNavigation = true
        selectedDestination = dest
        selectSingle(id: parent.id)
        expandedReminderID = parent.id
    }

    private func moveDescendants(
        of parentID: String,
        toListID targetListID: String,
        excluding: Set<String>,
        clearAnytimeIfCategorized: Bool,
        snapshots: inout [UndoSnapshot]
    ) async {
        let descendants = allDescendantSubtasks(of: parentID)
        for var child in descendants where !excluding.contains(child.id) && child.listID != targetListID {
            let previous = child
            child.listID = targetListID
            if clearAnytimeIfCategorized {
                child.setAnytimeTag(false)
            }
            if await saveItemResult(child) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: child.id) ?? child))
            }
        }
    }

    private func detachDirectChildren(
        of deletedParentIDs: Set<String>,
        snapshots: inout [UndoSnapshot]
    ) async {
        for parentID in deletedParentIDs {
            let children = directSubtasks(of: parentID, includeCompleted: true)
            for var child in children where !deletedParentIDs.contains(child.id) {
                let previous = child
                child.parentReminderID = nil
                if await saveItemResult(child) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: child.id) ?? child))
                }
            }
        }
    }

    /// Strict Things 3 Inbox rule: incomplete, uncategorized (in Inbox pool),
    /// no due/start date, not Someday, and not explicitly moved to Anytime.
    public func isInInbox(_ item: ReminderItem) -> Bool {
        guard !item.isCompleted else { return false }
        guard inboxListIDs.contains(item.listID) else { return false }
        guard item.dueDate == nil && item.startDate == nil else { return false }
        guard !item.isSomeday && !item.isAnytimeExplicit else { return false }
        guard !isSubtaskBelongingToNonInboxParent(item) else { return false }
        return true
    }

    // MARK: - Archive State & Predicates (100% derived from Apple Reminders list titles)

    public func isAreaArchived(_ areaName: String) -> Bool {
        guard let group = areaGroup(named: areaName) else { return false }
        let all = group.directLists + group.projectLists
        let hasActive = all.contains { !$0.isArchived && !$0.isSomeday }
        let hasArchived = all.contains(where: \.isArchived)
        return !hasActive && hasArchived
    }

    public func isProjectDirectlyArchived(_ listID: String) -> Bool {
        projectList(for: listID)?.isArchived ?? false
    }

    public func isProjectArchived(_ proj: ReminderList) -> Bool {
        proj.isArchived
    }

    public func isProjectSomeday(_ proj: ReminderList) -> Bool {
        proj.isSomeday
    }

    public func isListArchived(_ listID: String) -> Bool {
        if inboxListIDs.contains(listID) {
            return false
        }
        guard let candidate = list(for: listID) else { return false }
        return candidate.isArchived
    }

    public func isListSomeday(_ listID: String) -> Bool {
        if inboxListIDs.contains(listID) {
            return false
        }
        guard let candidate = list(for: listID) else { return false }
        return candidate.isSomeday
    }

    public func isListInactive(_ listID: String) -> Bool {
        isListArchived(listID) || isListSomeday(listID)
    }

    public var somedayProjectLists: [ReminderList] {
        _ = lists
        if let cache = cachedSomedayProjectLists {
            return cache
        }
        let result = categorizedLists
            .filter { $0.isProjectList && $0.isSomeday && !$0.isArchived }
            .sorted { lhs, rhs in
                if lhs.hasArea != rhs.hasArea { return !lhs.hasArea }
                let areaCmp = lhs.areaName.localizedStandardCompare(rhs.areaName)
                if areaCmp != .orderedSame { return areaCmp == .orderedAscending }
                return lhs.displayTitle.localizedStandardCompare(rhs.displayTitle) == .orderedAscending
            }
        cachedSomedayProjectLists = result
        return result
    }

    // MARK: - Areas & Projects (Pure-Text "分区/项目", "项目/独立项目" & "已归档/..." Native Lists)

    private func ensureAreaGroupCaches() {
        _ = lists
        let currentOrder = bridge.manualAreaOrder
        let currentProjectOrder = bridge.manualProjectOrderByArea
        if cachedAllAreaGroups != nil,
           cachedAreaGroupByLowerName != nil,
           cachedActiveAreaGroups != nil,
           cachedStandaloneProjects != nil,
           cachedAreaOrderSnapshot == currentOrder,
           cachedProjectOrderSnapshot == currentProjectOrder {
            return
        }

        let cat = categorizedLists
        var orderedKeys: [String] = []
        var displayNameByKey: [String: String] = [:]
        var directListsByKey: [String: [ReminderList]] = [:]
        var projectListsByKey: [String: [ReminderList]] = [:]
        var activeStandalone: [ReminderList] = []

        for list in cat {
            if list.isStandaloneProject {
                if !list.isArchived && !list.isSomeday {
                    activeStandalone.append(list)
                }
                continue
            }
            let name = list.areaName
            guard !name.isEmpty else { continue }
            let key = name.lowercased()
            if displayNameByKey[key] == nil {
                displayNameByKey[key] = name
                orderedKeys.append(key)
            }
            if list.isProjectList {
                projectListsByKey[key, default: []].append(list)
            } else {
                directListsByKey[key, default: []].append(list)
            }
        }

        let sortedStandalone = activeStandalone.sorted {
            $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending
        }
        let orderedStandalone = applyManualProjectOrder(
            sortedStandalone,
            manualOrder: currentProjectOrder[Self.standaloneProjectOrderKey] ?? []
        )

        let sortedGroups = orderedKeys.map { key in
            let name = displayNameByKey[key] ?? key
            let directs = (directListsByKey[key] ?? []).sorted {
                if $0.isArchived != $1.isArchived {
                    return !$0.isArchived
                }
                if $0.sourceTitle != $1.sourceTitle {
                    return $0.sourceTitle.localizedStandardCompare($1.sourceTitle) == .orderedAscending
                }
                return $0.id < $1.id
            }
            let sortedProjects = (projectListsByKey[key] ?? []).sorted {
                $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending
            }
            let projects = applyManualProjectOrder(sortedProjects, manualOrder: currentProjectOrder[key] ?? [])
            return AreaGroup(name: name, directLists: directs, projectLists: projects)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        let orderedGroups = applyManualAreaOrder(sortedGroups, manualOrder: currentOrder)

        var byLower: [String: AreaGroup] = Dictionary(minimumCapacity: orderedGroups.count)
        var active: [AreaGroup] = []
        active.reserveCapacity(orderedGroups.count)
        for group in orderedGroups {
            byLower[group.name.lowercased()] = group
            let activeDirects = group.directLists.filter { !$0.isArchived && !$0.isSomeday }
            let activeProjects = group.projectLists.filter { !$0.isArchived && !$0.isSomeday }
            if !activeDirects.isEmpty || !activeProjects.isEmpty {
                active.append(AreaGroup(name: group.name, directLists: activeDirects, projectLists: activeProjects))
            }
        }

        cachedAllAreaGroups = orderedGroups
        cachedAreaGroupByLowerName = byLower
        cachedActiveAreaGroups = active
        cachedStandaloneProjects = orderedStandalone
        cachedAreaOrderSnapshot = currentOrder
        cachedProjectOrderSnapshot = currentProjectOrder
    }

    public var standaloneProjects: [ReminderList] {
        ensureAreaGroupCaches()
        return cachedStandaloneProjects ?? []
    }

    public var allAreaGroups: [AreaGroup] {
        ensureAreaGroupCaches()
        return cachedAllAreaGroups ?? []
    }

    public var areaGroups: [AreaGroup] {
        ensureAreaGroupCaches()
        return cachedActiveAreaGroups ?? []
    }

    public var archivedAreaGroups: [AreaGroup] {
        ensureAreaGroupCaches()
        if let cache = cachedArchivedAreaGroups {
            return cache
        }
        let result = allAreaGroups.compactMap { group -> AreaGroup? in
            let hasActive = group.directLists.contains { !$0.isArchived && !$0.isSomeday }
                || group.projectLists.contains { !$0.isArchived && !$0.isSomeday }
            let archivedDirects = group.directLists.filter(\.isArchived)
            let archivedProjects = group.projectLists.filter(\.isArchived)
            guard !hasActive && (!archivedDirects.isEmpty || !archivedProjects.isEmpty) else { return nil }
            return AreaGroup(name: group.name, directLists: archivedDirects, projectLists: archivedProjects)
        }
        cachedArchivedAreaGroups = result
        return result
    }

    public var archivedStandaloneProjects: [ReminderList] {
        _ = lists
        if let cache = cachedArchivedStandaloneProjects {
            return cache
        }
        let result = categorizedLists
            .filter { $0.isProjectList && $0.isArchived && (!$0.hasArea || !isAreaArchived($0.areaName)) }
            .sorted { lhs, rhs in
                if lhs.hasArea != rhs.hasArea { return !lhs.hasArea }
                let areaCmp = lhs.areaName.localizedStandardCompare(rhs.areaName)
                if areaCmp != .orderedSame { return areaCmp == .orderedAscending }
                return lhs.displayTitle.localizedStandardCompare(rhs.displayTitle) == .orderedAscending
            }
        cachedArchivedStandaloneProjects = result
        return result
    }

    public var archivedTotalCount: Int {
        archivedAreaGroups.count + archivedStandaloneProjects.count
    }

    public var activeCategorizedLists: [ReminderList] {
        _ = lists
        if let cache = cachedActiveCategorizedLists {
            return cache
        }
        let inactive = inactiveListIDs
        let result = categorizedLists.filter { !inactive.contains($0.id) }
        cachedActiveCategorizedLists = result
        return result
    }

    public var allProjectLists: [ReminderList] {
        _ = lists
        if let cache = cachedAllProjectLists {
            return cache
        }
        let result = categorizedLists
            .filter { $0.isProjectList && !$0.isArchived && !$0.isSomeday }
            .sorted { lhs, rhs in
                if lhs.hasArea != rhs.hasArea { return !lhs.hasArea }
                let areaCmp = lhs.areaName.localizedStandardCompare(rhs.areaName)
                if areaCmp != .orderedSame { return areaCmp == .orderedAscending }
                return lhs.displayTitle.localizedStandardCompare(rhs.displayTitle) == .orderedAscending
            }
        cachedAllProjectLists = result
        return result
    }

    public var allProjectListsIncludingArchived: [ReminderList] {
        categorizedLists
            .filter(\.isProjectList)
            .sorted { lhs, rhs in
                if lhs.hasArea != rhs.hasArea { return !lhs.hasArea }
                let areaCmp = lhs.areaName.localizedStandardCompare(rhs.areaName)
                if areaCmp != .orderedSame { return areaCmp == .orderedAscending }
                return lhs.displayTitle.localizedStandardCompare(rhs.displayTitle) == .orderedAscending
            }
    }

    public func areaGroup(named name: String) -> AreaGroup? {
        ensureAreaGroupCaches()
        return cachedAreaGroupByLowerName?[name.lowercased()]
    }

    public func projectList(for id: String) -> ReminderList? {
        guard let candidate = list(for: id), candidate.isProjectList else { return nil }
        return candidate
    }

    public func toggleAreaCollapsed(_ areaName: String) {
        if let existing = collapsedAreaIDs.first(where: { $0.caseInsensitiveCompare(areaName) == .orderedSame }) {
            collapsedAreaIDs.remove(existing)
        } else {
            collapsedAreaIDs.insert(areaName)
        }
    }

    public func areaDirectTasks(for areaName: String, includeCompleted: Bool = false) -> [ReminderItem] {
        guard let group = areaGroup(named: areaName), !group.directLists.isEmpty else { return [] }
        let directIDs = Set(group.directLists.map(\.id))
        let bucketKey = "area:\(group.name.lowercased())"
        return reminders(inListIDs: directIDs, includeCompleted: includeCompleted, bucketKey: bucketKey)
    }

    public func projectTasks(for listID: String, includeCompleted: Bool = false) -> [ReminderItem] {
        reminders(for: listID, includeCompleted: includeCompleted)
    }

    public func areaOpenCount(for areaName: String) -> Int {
        guard let group = areaGroup(named: areaName) else { return 0 }
        let allLists = group.directLists + group.projectLists
        let hasActive = allLists.contains { !$0.isArchived && !$0.isSomeday }
        let hasArchived = allLists.contains(where: \.isArchived)
        let isArchived = !hasActive && hasArchived
        let listsToCount = isArchived
            ? allLists
            : allLists.filter { !$0.isArchived && !$0.isSomeday }
        let counts = openCountByListID
        var total = 0
        for list in listsToCount {
            total &+= counts[list.id] ?? 0
        }
        return total
    }

    public func list(for id: String) -> ReminderList? {
        let currentLists = lists
        if let cache = cachedListsByID {
            return cache[id]
        }
        var dict: [String: ReminderList] = Dictionary(minimumCapacity: currentLists.count)
        for item in currentLists {
            dict[item.id] = item
        }
        cachedListsByID = dict
        return dict[id]
    }

    public func listProgress(for listID: String) -> (completed: Int, total: Int) {
        let currentReminders = reminders
        if let cache = cachedProgressByListID {
            return cache[listID] ?? (0, 0)
        }
        var map: [String: (completed: Int, total: Int)] = [:]
        for item in currentReminders where !item.isCanceled {
            var entry = map[item.listID] ?? (0, 0)
            entry.total += 1
            if item.isCompleted {
                entry.completed += 1
            }
            map[item.listID] = entry
        }
        cachedProgressByListID = map
        return map[listID] ?? (0, 0)
    }

    public func listCompletionPercentage(for listID: String) -> Int {
        let progress = listProgress(for: listID)
        guard progress.total > 0 else { return 0 }
        if progress.completed == 0 { return 0 }
        if progress.completed == progress.total { return 100 }
        let raw = Int((Double(progress.completed) / Double(progress.total) * 100.0).rounded())
        return min(99, max(1, raw))
    }

    // MARK: - Manual Reordering

    private func applyManualAreaOrder(_ groups: [AreaGroup], manualOrder: [String]) -> [AreaGroup] {
        guard !manualOrder.isEmpty else { return groups }
        var rankByKey: [String: Int] = [:]
        for (idx, name) in manualOrder.enumerated() {
            let key = name.lowercased()
            if rankByKey[key] == nil {
                rankByKey[key] = idx
            }
        }
        return groups.enumerated().sorted { lhs, rhs in
            let lRank = rankByKey[lhs.element.name.lowercased()]
            let rRank = rankByKey[rhs.element.name.lowercased()]
            switch (lRank, rRank) {
            case let (l?, r?): return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    private func applyManualTaskOrder(_ items: [ReminderItem], bucketKey: String) -> [ReminderItem] {
        guard let order = bridge.manualTaskOrderByBucket[bucketKey], !order.isEmpty else {
            return items
        }
        var rankByID: [String: Int] = [:]
        for (idx, id) in order.enumerated() {
            if rankByID[id] == nil {
                rankByID[id] = idx
            }
        }
        return items.enumerated().sorted { lhs, rhs in
            let lRank = rankByID[lhs.element.id]
            let rRank = rankByID[rhs.element.id]
            switch (lRank, rRank) {
            case let (l?, r?): return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    private func currentOrderBucketKey() -> String {
        switch selectedDestination {
        case .area(let areaName):
            return "area:\(areaName.lowercased())"
        default:
            return selectedDestination.id
        }
    }

    private func applyManualProjectOrder(_ projects: [ReminderList], manualOrder: [String]) -> [ReminderList] {
        guard !manualOrder.isEmpty else { return projects }
        var rankByID: [String: Int] = [:]
        for (idx, id) in manualOrder.enumerated() {
            if rankByID[id] == nil {
                rankByID[id] = idx
            }
        }
        return projects.enumerated().sorted { lhs, rhs in
            let lRank = rankByID[lhs.element.id]
            let rRank = rankByID[rhs.element.id]
            switch (lRank, rRank) {
            case let (l?, r?): return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    public func reorderProject(moving sourceProjectID: String, to targetProjectID: String, inArea areaName: String? = nil) {
        let trimmedArea = areaName.map { ReminderList.sanitizedAreaName($0) } ?? ""
        let orderKey = trimmedArea.isEmpty ? Self.standaloneProjectOrderKey : trimmedArea.lowercased()
        let projects: [ReminderList]
        if trimmedArea.isEmpty {
            projects = standaloneProjects
        } else {
            projects = areaGroups.first(where: { $0.name.caseInsensitiveCompare(trimmedArea) == .orderedSame })?.projectLists
                ?? areaGroup(named: trimmedArea)?.projectLists
                ?? []
        }
        var order = projects.map(\.id)
        guard let sourceIdx = order.firstIndex(of: sourceProjectID),
              let targetIdx = order.firstIndex(of: targetProjectID),
              sourceIdx != targetIdx else {
            return
        }
        let moved = order.remove(at: sourceIdx)
        order.insert(moved, at: targetIdx)
        bridge.manualProjectOrderByArea[orderKey] = order
    }

    public func reorderProject(id sourceProjectID: String, beforeID targetProjectID: String?, inArea areaName: String? = nil) {
        if let targetProjectID {
            reorderProject(moving: sourceProjectID, to: targetProjectID, inArea: areaName)
            return
        }
        let trimmedArea = areaName.map { ReminderList.sanitizedAreaName($0) } ?? ""
        let orderKey = trimmedArea.isEmpty ? Self.standaloneProjectOrderKey : trimmedArea.lowercased()
        let projects: [ReminderList]
        if trimmedArea.isEmpty {
            projects = standaloneProjects
        } else {
            projects = areaGroups.first(where: { $0.name.caseInsensitiveCompare(trimmedArea) == .orderedSame })?.projectLists
                ?? areaGroup(named: trimmedArea)?.projectLists
                ?? []
        }
        var order = projects.map(\.id)
        guard let sourceIdx = order.firstIndex(of: sourceProjectID),
              sourceIdx != order.count - 1 else {
            return
        }
        let moved = order.remove(at: sourceIdx)
        order.append(moved)
        bridge.manualProjectOrderByArea[orderKey] = order
    }

    public func requestMergeProject(sourceListID: String, into targetListID: String) {
        guard sourceListID != targetListID,
              let source = projectList(for: sourceListID),
              let target = projectList(for: targetListID) else {
            return
        }
        let count = reminders.filter { $0.listID == sourceListID }.count
        pendingMergeRequest = ProjectMergeRequest(
            sourceListID: sourceListID,
            sourceTitle: source.displayTitle,
            targetListID: targetListID,
            targetTitle: target.displayTitle,
            taskCount: count
        )
    }

    public func reorderArea(moving sourceAreaName: String, to targetAreaName: String) {
        var order = areaGroups.map(\.name)
        guard let sourceIdx = order.firstIndex(where: { $0.caseInsensitiveCompare(sourceAreaName) == .orderedSame }),
              let targetIdx = order.firstIndex(where: { $0.caseInsensitiveCompare(targetAreaName) == .orderedSame }),
              sourceIdx != targetIdx else {
            return
        }
        let moved = order.remove(at: sourceIdx)
        order.insert(moved, at: targetIdx)
        bridge.manualAreaOrder = order
    }

    public func reorderArea(named sourceAreaName: String, before targetAreaName: String?) {
        if let targetAreaName {
            reorderArea(moving: sourceAreaName, to: targetAreaName)
            return
        }
        var order = areaGroups.map(\.name)
        guard let sourceIdx = order.firstIndex(where: { $0.caseInsensitiveCompare(sourceAreaName) == .orderedSame }),
              sourceIdx != order.count - 1 else {
            return
        }
        let moved = order.remove(at: sourceIdx)
        order.append(moved)
        bridge.manualAreaOrder = order
    }

    public func reorderTask(id: String, beforeID: String?, inBucket bucketKey: String? = nil) {
        let key = bucketKey ?? currentOrderBucketKey()
        var ordered = visibleOrderedItemIDs()
        if let existing = bridge.manualTaskOrderByBucket[key], !existing.isEmpty, bucketKey != nil && bucketKey != currentOrderBucketKey() {
            ordered = existing
        }
        guard let sourceIdx = ordered.firstIndex(of: id) else {
            if !ordered.contains(id) {
                ordered.append(id)
                bridge.manualTaskOrderByBucket[key] = ordered
            }
            return
        }
        if let beforeID {
            guard let targetIdx = ordered.firstIndex(of: beforeID), sourceIdx != targetIdx else {
                return
            }
            let moved = ordered.remove(at: sourceIdx)
            ordered.insert(moved, at: targetIdx)
        } else {
            guard sourceIdx != ordered.count - 1 else {
                return
            }
            let moved = ordered.remove(at: sourceIdx)
            ordered.append(moved)
        }
        bridge.manualTaskOrderByBucket[key] = ordered
    }

    public func moveSelectedOrder(delta: Int) {
        guard delta != 0 else { return }
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        var ordered = visibleOrderedItemIDs()
        guard ordered.count > 1 else { return }
        let selectedSet = Set(targets)
        var changed = false

        if delta < 0 {
            for idx in 1..<ordered.count {
                if selectedSet.contains(ordered[idx]) && !selectedSet.contains(ordered[idx - 1]) {
                    ordered.swapAt(idx, idx - 1)
                    changed = true
                }
            }
        } else {
            for idx in stride(from: ordered.count - 2, through: 0, by: -1) {
                if selectedSet.contains(ordered[idx]) && !selectedSet.contains(ordered[idx + 1]) {
                    ordered.swapAt(idx, idx + 1)
                    changed = true
                }
            }
        }

        if changed {
            bridge.manualTaskOrderByBucket[currentOrderBucketKey()] = ordered
        }
    }

    // MARK: - Calendar Queries & Mutations

    public func reminders(onDay date: Date, includeCompleted: Bool = true, calendar: Calendar = .current) -> [ReminderItem] {
        let inactive = inactiveListIDs
        let source = includeCompleted ? reminders : openReminders
        let matching = source.filter { item in
            guard !inactive.contains(item.listID) else { return false }
            guard let schedule = item.effectiveScheduleDate else { return false }
            return calendar.isDate(schedule, inSameDayAs: date)
        }
        let open = matching
            .filter { !$0.isCompleted }
            .sorted { Self.todaySort($0, $1, now: date, calendar: calendar) }
        guard includeCompleted else { return open }
        let done = matching
            .filter(\.isCompleted)
            .sorted { ($0.completionDate ?? .distantPast) > ($1.completionDate ?? .distantPast) }
        return open + done
    }

    public func remindersGroupedByDay(
        forDays days: [Date],
        includeCompleted: Bool = true,
        calendar: Calendar = .current
    ) -> [Date: [ReminderItem]] {
        let targetDays = Set(days.map { calendar.startOfDay(for: $0) })
        guard let minDay = targetDays.min(),
              let maxDay = targetDays.max(),
              let maxDayEnd = calendar.date(byAdding: .day, value: 1, to: maxDay) else {
            return [:]
        }
        return remindersGroupedByDay(
            rangeStart: minDay,
            rangeEnd: maxDayEnd,
            filterDays: targetDays,
            includeCompleted: includeCompleted,
            calendar: calendar
        )
    }

    public func remindersGroupedByDay(
        forMonthContaining monthDate: Date,
        includeCompleted: Bool = true,
        calendar: Calendar = .current
    ) -> [Date: [ReminderItem]] {
        let comps = calendar.dateComponents([.year, .month], from: monthDate)
        guard let monthStart = calendar.date(from: comps),
              let monthEnd = calendar.date(byAdding: .month, value: 1, to: monthStart),
              let rangeStart = calendar.date(byAdding: .day, value: -7, to: monthStart),
              let rangeEnd = calendar.date(byAdding: .day, value: 14, to: monthEnd) else {
            return [:]
        }
        return remindersGroupedByDay(
            rangeStart: rangeStart,
            rangeEnd: rangeEnd,
            filterDays: nil,
            includeCompleted: includeCompleted,
            calendar: calendar
        )
    }

    private func remindersGroupedByDay(
        rangeStart: Date,
        rangeEnd: Date,
        filterDays: Set<Date>?,
        includeCompleted: Bool,
        calendar: Calendar
    ) -> [Date: [ReminderItem]] {
        let inactive = inactiveListIDs
        let source = includeCompleted ? reminders : openReminders
        var buckets: [Date: [ReminderItem]] = [:]
        for item in source {
            guard !inactive.contains(item.listID) else { continue }
            guard let schedule = item.effectiveScheduleDate else { continue }
            guard schedule >= rangeStart && schedule < rangeEnd else { continue }
            let dayStart = calendar.startOfDay(for: schedule)
            if let filterDays, !filterDays.contains(dayStart) { continue }
            buckets[dayStart, default: []].append(item)
        }
        for key in buckets.keys {
            buckets[key]?.sort { lhs, rhs in
                if lhs.isCompleted != rhs.isCompleted {
                    return !lhs.isCompleted
                }
                return Self.todaySort(lhs, rhs, now: key, calendar: calendar)
            }
        }
        return buckets
    }

    public func createTask(onDay date: Date, calendar: Calendar = .current) async {
        guard authState == .fullAccess else { return }
        let dayStart = calendar.startOfDay(for: date)
        calendarSelectedDate = dayStart
        let draft = ReminderDraft(
            title: "新待办事项",
            listID: primaryInboxList?.id,
            dueDate: dayStart
        )
        do {
            let created = try await store.createReminder(draft)
            reminders.insert(created, at: 0)
            selectedReminderID = created.id
            newEntryID = created.id
            expandedReminderID = created.id
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func rescheduleTasks(ids: [String], toDay date: Date, calendar: Calendar = .current) async -> Int {
        let targetDay = calendar.startOfDay(for: date)
        var snapshots: [UndoSnapshot] = []
        var changed = 0
        for id in ids {
            guard var item = reminder(for: id) else { continue }
            let previous = item
            let existingSchedule = item.effectiveScheduleDate
            let newDue: Date
            if item.hasDueTime, let existingSchedule {
                var dayComps = calendar.dateComponents([.year, .month, .day], from: targetDay)
                let timeComps = calendar.dateComponents([.hour, .minute], from: existingSchedule)
                dayComps.hour = timeComps.hour
                dayComps.minute = timeComps.minute
                newDue = calendar.date(from: dayComps) ?? targetDay
            } else {
                newDue = targetDay
            }
            if item.dueDate == nil && item.startDate != nil {
                item.startDate = nil
            }
            item.dueDate = newDue
            item.setEveningTag(false)
            item.setSomeday(false)
            item.setAnytimeTag(false)
            if await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                changed += 1
            }
        }
        if changed > 0 {
            let msg = "已将 \(changed) 项安排到 \(Self.monthDayFormatter.string(from: targetDay))"
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
        return changed
    }

    // MARK: - Drag & Drop Handlers

    @discardableResult
    public func handleDrop(
        _ payload: DragPayload,
        ontoSmartList smart: SmartList,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async -> Bool {
        if case .project(let sourceListID) = payload {
            if smart == .someday {
                await setProjectSomeday(listID: sourceListID, isSomeday: true)
                return errorMessage == nil
            }
            if smart == .anytime, projectList(for: sourceListID)?.isSomeday == true {
                await setProjectSomeday(listID: sourceListID, isSomeday: false)
                return errorMessage == nil
            }
            return false
        }
        guard case .tasks(let ids) = payload, !ids.isEmpty else { return false }
        let today = calendar.startOfDay(for: now)
        var moved = 0
        var snapshots: [UndoSnapshot] = []

        switch smart {
        case .inbox:
            guard let targetID = primaryInboxList?.id else { return false }
            let idSet = Set(ids)
            for id in ids {
                guard var item = reminder(for: id) else { continue }
                let previous = item
                item.listID = targetID
                item.dueDate = nil
                item.hasDueTime = false
                item.startDate = nil
                item.recurrenceRule = nil
                item.setEveningTag(false)
                item.setSomeday(false)
                item.setAnytimeTag(false)
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                    moved += 1
                    await moveDescendants(
                        of: id,
                        toListID: targetID,
                        excluding: idSet,
                        clearAnytimeIfCategorized: false,
                        snapshots: &snapshots
                    )
                }
            }
            if moved > 0 {
                let msg = "已移动 \(moved) 项到「收件箱」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }
            return moved > 0

        case .today:
            for id in ids {
                guard var item = reminder(for: id) else { continue }
                let previous = item
                item.dueDate = Self.alignedDate(on: today, preservingTimeFrom: item, calendar: calendar)
                item.startDate = nil
                item.setEveningTag(false)
                item.setSomeday(false)
                item.setAnytimeTag(false)
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                    moved += 1
                }
            }
            if moved > 0 {
                let msg = "已将 \(moved) 项安排到「今天」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }
            return moved > 0

        case .upcoming:
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return false }
            for id in ids {
                guard var item = reminder(for: id) else { continue }
                let previous = item
                item.dueDate = Self.alignedDate(on: tomorrow, preservingTimeFrom: item, calendar: calendar)
                item.startDate = nil
                item.setEveningTag(false)
                item.setSomeday(false)
                item.setAnytimeTag(false)
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                    moved += 1
                }
            }
            if moved > 0 {
                let msg = "已将 \(moved) 项安排到「明天」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }
            return moved > 0

        case .anytime:
            let pool = inboxListIDs
            for id in ids {
                guard var item = reminder(for: id) else { continue }
                let previous = item
                item.dueDate = nil
                item.hasDueTime = false
                item.startDate = nil
                item.recurrenceRule = nil
                item.setEveningTag(false)
                item.setSomeday(false)
                item.setAnytimeTag(pool.contains(item.listID))
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                    moved += 1
                }
            }
            if moved > 0 {
                let msg = "已将 \(moved) 项移动到「随时」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }
            return moved > 0

        case .someday:
            for id in ids {
                guard var item = reminder(for: id) else { continue }
                let previous = item
                item.dueDate = nil
                item.hasDueTime = false
                item.startDate = nil
                item.recurrenceRule = nil
                item.setEveningTag(false)
                item.setAnytimeTag(false)
                item.setSomeday(true)
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                    moved += 1
                }
            }
            if moved > 0 {
                let msg = "已将 \(moved) 项移动到「某天」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }
            return moved > 0

        case .logbook:
            for id in ids {
                guard var item = reminder(for: id), !item.isCompleted else { continue }
                let previous = item
                item.isCompleted = true
                item.completionDate = now
                item.setCanceled(false)
                if expandedReminderID == id {
                    expandedReminderID = nil
                }
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                    moved += 1
                }
            }
            if moved > 0 {
                let msg = "已完成 \(moved) 项待办"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }
            return moved > 0

        case .calendar, .matrix:
            return false
        }
    }

    @discardableResult
    public func handleDrop(_ payload: DragPayload, ontoArea areaName: String) async -> Bool {
        switch payload {
        case .project(let sourceListID):
            guard let source = projectList(for: sourceListID),
                  source.areaName.caseInsensitiveCompare(areaName) != .orderedSame else {
                return false
            }
            await moveProject(listID: sourceListID, toAreaName: areaName)
            return true
        case .tasks(let ids):
            guard !ids.isEmpty else { return false }
            let existingDirectIDs = Set(areaGroup(named: areaName)?.directLists.map(\.id) ?? [])
            let candidates = ids.compactMap { id -> ReminderItem? in
                guard let item = reminder(for: id), !existingDirectIDs.contains(item.listID) else {
                    return nil
                }
                return item
            }
            guard !candidates.isEmpty else { return false }
            guard let direct = await ensureDirectList(forArea: areaName) else { return false }

            var moved = 0
            var snapshots: [UndoSnapshot] = []
            let idSet = Set(candidates.map(\.id))
            for var item in candidates where item.listID != direct.id {
                let previous = item
                item.listID = direct.id
                item.setAnytimeTag(false)
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: item.id) ?? item))
                    moved += 1
                    await moveDescendants(
                        of: item.id,
                        toListID: direct.id,
                        excluding: idSet,
                        clearAnytimeIfCategorized: true,
                        snapshots: &snapshots
                    )
                }
            }
            if moved > 0 {
                let msg = "已移动 \(moved) 项到分区「\(areaName)」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }
            return moved > 0
        }
    }

    @discardableResult
    public func handleDrop(_ payload: DragPayload, ontoProject targetListID: String) async -> Bool {
        guard let target = projectList(for: targetListID) else { return false }
        switch payload {
        case .tasks(let ids):
            guard !ids.isEmpty else { return false }
            var moved = 0
            var snapshots: [UndoSnapshot] = []
            let idSet = Set(ids)
            for id in ids {
                guard var item = reminder(for: id), item.listID != targetListID else { continue }
                let previous = item
                item.listID = targetListID
                item.setAnytimeTag(false)
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                    moved += 1
                    await moveDescendants(
                        of: id,
                        toListID: targetListID,
                        excluding: idSet,
                        clearAnytimeIfCategorized: true,
                        snapshots: &snapshots
                    )
                }
            }
            if moved > 0 {
                let msg = "已移动 \(moved) 项到项目「\(target.displayTitle)」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }
            return moved > 0
        case .project(let sourceListID):
            guard sourceListID != targetListID, let source = projectList(for: sourceListID) else { return false }
            if source.areaName.caseInsensitiveCompare(target.areaName) != .orderedSame {
                await moveProject(listID: sourceListID, toAreaName: target.hasArea ? target.areaName : nil)
            } else {
                let count = reminders.filter { $0.listID == sourceListID }.count
                pendingMergeRequest = ProjectMergeRequest(
                    sourceListID: sourceListID,
                    sourceTitle: source.displayTitle,
                    targetListID: targetListID,
                    targetTitle: target.displayTitle,
                    taskCount: count
                )
            }
            return true
        }
    }

    @discardableResult
    public func handleDrop(_ payload: DragPayload, ontoCalendarDay date: Date, calendar: Calendar = .current) async -> Bool {
        guard case .tasks(let ids) = payload, !ids.isEmpty else { return false }
        let changed = await rescheduleTasks(ids: ids, toDay: date, calendar: calendar)
        return changed > 0
    }

    public var currentTitle: String {
        switch selectedDestination {
        case .smart(let smart): return smart.title
        case .area(let areaName): return areaName
        case .project(let listID): return list(for: listID)?.displayTitle ?? "项目"
        }
    }

    public var currentAccentHex: String {
        switch selectedDestination {
        case .smart(let smart): return smart.accentColorHex
        case .area(let areaName): return areaGroup(named: areaName)?.colorHex ?? "#509CFF"
        case .project(let listID): return list(for: listID)?.colorHex ?? "#509CFF"
        }
    }

    public var currentEmptyMessage: String {
        switch selectedDestination {
        case .smart(let smart): return smart.emptyMessage
        case .area: return "此分区暂无项目或待办"
        case .project: return "此项目暂无待办事项"
        }
    }

    public func reminder(for id: String?) -> ReminderItem? {
        guard let id else { return nil }
        let currentReminders = reminders
        if let cache = cachedReminderByID {
            return cache[id]
        }
        var map: [String: ReminderItem] = Dictionary(minimumCapacity: currentReminders.count)
        for item in currentReminders {
            map[item.id] = item
        }
        cachedReminderByID = map
        return map[id]
    }

    // MARK: - Smart List Queries (Deterministic for Testing)

    public func inboxReminders(now: Date = Date(), calendar: Calendar = .current) -> [ReminderItem] {
        let pool = inboxListIDs
        let items = openReminders
            .filter { item in
                pool.contains(item.listID)
                    && item.dueDate == nil && item.startDate == nil
                    && !item.isSomeday && !item.isAnytimeExplicit
                    && !isSubtaskBelongingToNonInboxParent(item)
            }
            .sorted(by: Self.defaultSort)
        return applyManualTaskOrder(items, bucketKey: SidebarDestination.smart(.inbox).id)
    }

    public func todayDaytimeReminders(now: Date = Date(), calendar: Calendar = .current) -> [ReminderItem] {
        let inactive = inactiveListIDs
        let items = openReminders
            .filter { item in
                guard !inactive.contains(item.listID) else { return false }
                let overdue = item.isOverdue(now: now, calendar: calendar)
                let dueToday = item.isDueToday(now: now, calendar: calendar)
                return (overdue || dueToday) && !item.isEvening(now: now, calendar: calendar)
            }
            .sorted { lhs, rhs in
                Self.todaySort(lhs, rhs, now: now, calendar: calendar)
            }
        return applyManualTaskOrder(items, bucketKey: SidebarDestination.smart(.today).id)
    }

    public func todayEveningReminders(now: Date = Date(), calendar: Calendar = .current) -> [ReminderItem] {
        let inactive = inactiveListIDs
        let items = openReminders
            .filter { !inactive.contains($0.listID) && $0.isEvening(now: now, calendar: calendar) }
            .sorted { lhs, rhs in
                Self.todaySort(lhs, rhs, now: now, calendar: calendar)
            }
        return applyManualTaskOrder(items, bucketKey: SidebarDestination.smart(.today).id)
    }

    private func sidebarCountsForCurrentDay(now: Date, calendar: Calendar) -> SidebarCountsSnapshot? {
        _ = lists
        _ = reminders
        let isDefaultCalendar = (calendar == .current)
        let startOfToday = calendar.startOfDay(for: now)
        if isDefaultCalendar, let cached = cachedSidebarCounts, cached.dayStart == startOfToday {
            return cached
        }
        guard let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return nil
        }

        let pool = inboxListIDs
        let inactive = inactiveListIDs
        var activeAreaListIDs: Set<String> = []
        for proj in standaloneProjects { activeAreaListIDs.insert(proj.id) }
        for area in areaGroups {
            for list in area.directLists { activeAreaListIDs.insert(list.id) }
            for proj in area.projectLists { activeAreaListIDs.insert(proj.id) }
        }

        var inboxCount = 0
        var todayCount = 0
        var overdueCount = 0
        var upcomingCount = 0
        var anytimeCount = 0
        var somedayCount = somedayProjectLists.count

        for item in openReminders {
            let inPool = pool.contains(item.listID)
            let isInactive = inactive.contains(item.listID)
            let schedule = item.effectiveScheduleDate

            if inPool && schedule == nil && !item.isSomeday && !item.isAnytimeExplicit
                && !isSubtaskBelongingToNonInboxParent(item) {
                inboxCount &+= 1
            }

            if !isInactive, let schedule {
                if schedule < startOfToday {
                    overdueCount &+= 1
                    todayCount &+= 1
                } else if schedule < startOfTomorrow {
                    todayCount &+= 1
                } else {
                    upcomingCount &+= 1
                }
            }

            if !item.isSomeday && (schedule == nil || schedule! < startOfTomorrow) {
                if inPool {
                    if schedule != nil || item.isAnytimeExplicit {
                        anytimeCount &+= 1
                    }
                } else if activeAreaListIDs.contains(item.listID) {
                    anytimeCount &+= 1
                }
            }

            if item.isSomeday && !isInactive {
                somedayCount &+= 1
            }
        }

        let snapshot = SidebarCountsSnapshot(
            dayStart: startOfToday,
            inbox: inboxCount,
            today: todayCount,
            overdue: overdueCount,
            upcoming: upcomingCount,
            anytime: anytimeCount,
            someday: somedayCount
        )
        if isDefaultCalendar && calendar.isDateInToday(now) {
            cachedSidebarCounts = snapshot
        }
        return snapshot
    }

    public func overdueCountForToday(now: Date = Date(), calendar: Calendar = .current) -> Int {
        if let snapshot = sidebarCountsForCurrentDay(now: now, calendar: calendar) {
            return snapshot.overdue
        }
        let inactive = inactiveListIDs
        let startOfToday = calendar.startOfDay(for: now)
        var count = 0
        for item in openReminders {
            if !inactive.contains(item.listID),
               let schedule = item.effectiveScheduleDate,
               schedule < startOfToday {
                count &+= 1
            }
        }
        return count
    }

    public func upcomingSections(now: Date = Date(), calendar: Calendar = .current) -> [ReminderSection] {
        let inactive = inactiveListIDs
        let startOfToday = calendar.startOfDay(for: now)
        guard let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return []
        }

        // Precompute boundaries for the next 7 calendar days (offsets 1...7).
        var dayStarts: [Date] = []
        dayStarts.reserveCapacity(8)
        for offset in 1...8 {
            if let d = calendar.date(byAdding: .day, value: offset, to: startOfToday) {
                dayStarts.append(d)
            }
        }
        let sevenDayEnd = dayStarts.count == 8 ? dayStarts[7] : nil

        var dayBuckets: [Int: [ReminderItem]] = [:]
        var monthBuckets: [Date: [ReminderItem]] = [:]

        for item in openReminders {
            guard !inactive.contains(item.listID),
                  let schedule = item.effectiveScheduleDate,
                  schedule >= startOfTomorrow else {
                continue
            }
            if let sevenDayEnd, schedule < sevenDayEnd {
                var matchedOffset: Int?
                for idx in 0..<7 where idx + 1 < dayStarts.count {
                    if schedule >= dayStarts[idx] && schedule < dayStarts[idx + 1] {
                        matchedOffset = idx + 1
                        break
                    }
                }
                if let offset = matchedOffset {
                    dayBuckets[offset, default: []].append(item)
                    continue
                }
            }
            let comps = calendar.dateComponents([.year, .month], from: schedule)
            if let monthStart = calendar.date(from: comps) {
                monthBuckets[monthStart, default: []].append(item)
            }
        }

        guard !dayBuckets.isEmpty || !monthBuckets.isEmpty else { return [] }

        var sections: [ReminderSection] = []
        for offset in 1...7 {
            guard let rawItems = dayBuckets[offset], !rawItems.isEmpty,
                  offset - 1 < dayStarts.count else { continue }
            let dayStart = dayStarts[offset - 1]
            let dayItems = rawItems.sorted(by: Self.chronologicalSort)

            let title: String
            let subtitle: String?
            if offset == 1 {
                title = "明天"
                subtitle = "\(Self.monthDayFormatter.string(from: dayStart)) · \(Self.weekdayFormatter.string(from: dayStart))"
            } else {
                title = Self.monthDayFormatter.string(from: dayStart)
                subtitle = Self.weekdayFormatter.string(from: dayStart)
            }

            sections.append(
                ReminderSection(
                    id: "day:\(offset)",
                    title: title,
                    subtitle: subtitle,
                    date: dayStart,
                    items: dayItems
                )
            )
        }

        for monthStart in monthBuckets.keys.sorted() {
            let items = (monthBuckets[monthStart] ?? []).sorted(by: Self.chronologicalSort)
            sections.append(
                ReminderSection(
                    id: "month:\(monthStart.timeIntervalSince1970)",
                    title: Self.yearMonthFormatter.string(from: monthStart),
                    items: items
                )
            )
        }

        return sections
    }

    public func anytimeSections(now: Date = Date(), calendar: Calendar = .current) -> [ReminderSection] {
        let pool = inboxListIDs
        let startOfToday = calendar.startOfDay(for: now)
        guard let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return []
        }

        var unfiledItems: [ReminderItem] = []
        var itemsByListID: [String: [ReminderItem]] = [:]
        for item in openReminders {
            guard !item.isSomeday else { continue }
            let schedule = item.effectiveScheduleDate
            if let schedule, schedule >= startOfTomorrow { continue }
            if pool.contains(item.listID) {
                if schedule != nil || item.isAnytimeExplicit {
                    unfiledItems.append(item)
                }
            } else {
                itemsByListID[item.listID, default: []].append(item)
            }
        }

        var sections: [ReminderSection] = []
        if !unfiledItems.isEmpty {
            unfiledItems.sort(by: Self.defaultSort)
            sections.append(
                ReminderSection(
                    id: "anytime:unfiled",
                    title: "未分区",
                    accentHex: SmartList.anytime.accentColorHex,
                    listID: nil,
                    items: applyManualTaskOrder(unfiledItems, bucketKey: SidebarDestination.smart(.anytime).id)
                )
            )
        }

        for proj in standaloneProjects {
            guard var projItems = itemsByListID[proj.id], !projItems.isEmpty else { continue }
            projItems.sort(by: Self.defaultSort)
            sections.append(
                ReminderSection(
                    id: "anytime:project:\(proj.id)",
                    title: proj.displayTitle,
                    subtitle: nil,
                    accentHex: proj.colorHex,
                    listID: proj.id,
                    items: applyManualTaskOrder(projItems, bucketKey: SidebarDestination.project(proj.id).id)
                )
            )
        }

        for area in areaGroups {
            if !area.directLists.isEmpty {
                var directItems: [ReminderItem] = []
                for direct in area.directLists {
                    if let bucket = itemsByListID[direct.id] {
                        directItems.append(contentsOf: bucket)
                    }
                }
                if !directItems.isEmpty {
                    directItems.sort(by: Self.defaultSort)
                    sections.append(
                        ReminderSection(
                            id: "anytime:area:\(area.name.lowercased())",
                            title: area.name,
                            accentHex: area.colorHex,
                            listID: nil,
                            items: applyManualTaskOrder(directItems, bucketKey: "area:\(area.name.lowercased())")
                        )
                    )
                }
            }

            for proj in area.projectLists {
                guard var projItems = itemsByListID[proj.id], !projItems.isEmpty else { continue }
                projItems.sort(by: Self.defaultSort)
                sections.append(
                    ReminderSection(
                        id: "anytime:project:\(proj.id)",
                        title: proj.displayTitle,
                        subtitle: area.name,
                        accentHex: proj.colorHex,
                        listID: proj.id,
                        items: applyManualTaskOrder(projItems, bucketKey: SidebarDestination.project(proj.id).id)
                    )
                )
            }
        }
        return sections
    }

    public func somedayReminders() -> [ReminderItem] {
        let inactive = inactiveListIDs
        let items = openReminders
            .filter { !inactive.contains($0.listID) && $0.isSomeday }
            .sorted(by: Self.defaultSort)
        return applyManualTaskOrder(items, bucketKey: SidebarDestination.smart(.someday).id)
    }

    private var sortedCompletedReminders: [ReminderItem] {
        let currentReminders = reminders
        if let cache = cachedSortedCompletedReminders {
            return cache
        }
        let sorted = currentReminders
            .filter(\.isCompleted)
            .sorted { ($0.completionDate ?? .distantPast) > ($1.completionDate ?? .distantPast) }
        cachedSortedCompletedReminders = sorted
        return sorted
    }

    public var totalCompletedCount: Int {
        sortedCompletedReminders.count
    }

    public func loadMoreLogbookItems() {
        logbookDisplayLimit += max(1, logbookPageSize)
    }

    public func resetLogbookPagination() {
        logbookDisplayLimit = max(1, logbookPageSize)
    }

    public func logbookPage(
        limit: Int? = nil,
        applySelectedTagFilter: Bool = true,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> LogbookPage {
        let effectiveLimit = max(1, limit ?? logbookDisplayLimit)
        let matching = applySelectedTagFilter
            ? sortedCompletedReminders.filter(matchesTagFilter)
            : sortedCompletedReminders
        guard !matching.isEmpty else {
            return LogbookPage(sections: [], displayedCount: 0, totalCount: 0)
        }
        let slice = Array(matching.prefix(effectiveLimit))
        let sections = groupLogbookItems(slice, now: now, calendar: calendar)
        return LogbookPage(
            sections: sections,
            displayedCount: slice.count,
            totalCount: matching.count
        )
    }

    public func logbookSections(now: Date = Date(), calendar: Calendar = .current) -> [ReminderSection] {
        groupLogbookItems(sortedCompletedReminders, now: now, calendar: calendar)
    }

    private func groupLogbookItems(
        _ completed: [ReminderItem],
        now: Date,
        calendar: Calendar
    ) -> [ReminderSection] {
        guard !completed.isEmpty else { return [] }

        var todayItems: [ReminderItem] = []
        var yesterdayItems: [ReminderItem] = []
        var monthBuckets: [Date: [ReminderItem]] = [:]

        for item in completed {
            let date = item.completionDate ?? .distantPast
            if calendar.isDate(date, inSameDayAs: now) {
                todayItems.append(item)
            } else if calendar.isDateInYesterday(date) {
                yesterdayItems.append(item)
            } else if date > Date(timeIntervalSince1970: 0) {
                let comps = calendar.dateComponents([.year, .month], from: date)
                let monthKey = calendar.date(from: comps) ?? .distantPast
                monthBuckets[monthKey, default: []].append(item)
            } else {
                monthBuckets[.distantPast, default: []].append(item)
            }
        }

        var sections: [ReminderSection] = []
        if !todayItems.isEmpty {
            sections.append(ReminderSection(id: "log:today", title: "今天", items: todayItems))
        }
        if !yesterdayItems.isEmpty {
            sections.append(ReminderSection(id: "log:yesterday", title: "昨天", items: yesterdayItems))
        }
        for key in monthBuckets.keys.sorted(by: >) {
            let title = key == .distantPast ? "更早" : Self.yearMonthFormatter.string(from: key)
            sections.append(ReminderSection(id: "log:\(key.timeIntervalSince1970)", title: title, items: monthBuckets[key] ?? []))
        }
        return sections
    }

    private func reminders(inListIDs listIDs: Set<String>, includeCompleted: Bool, bucketKey: String) -> [ReminderItem] {
        let byList = openRemindersByListID
        var open: [ReminderItem] = []
        for listID in listIDs {
            if let bucket = byList[listID] {
                open.append(contentsOf: bucket)
            }
        }
        open.sort(by: Self.defaultSort)
        let orderedOpen = applyManualTaskOrder(open, bucketKey: bucketKey)
        guard includeCompleted else { return orderedOpen }
        let completed = sortedCompletedReminders.filter { listIDs.contains($0.listID) }
        return orderedOpen + completed
    }

    public func reminders(for listID: String, includeCompleted: Bool) -> [ReminderItem] {
        reminders(inListIDs: [listID], includeCompleted: includeCompleted, bucketKey: SidebarDestination.project(listID).id)
    }

    public static func dockBadgeLabel(for count: Int) -> String? {
        count > 0 ? "\(count)" : nil
    }

    public static func todayBadgeCount(
        lists: [ReminderList],
        reminders: [ReminderItem],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        var inboxIDs: Set<String> = []
        for list in lists where !list.isProjectList && !list.isArchived && !list.isSomeday {
            let normalized = list.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if list.isDefault || Self.inboxTitleNames.contains(normalized) {
                inboxIDs.insert(list.id)
            }
        }
        var inactiveIDs: Set<String> = []
        for list in lists where !inboxIDs.contains(list.id) && (list.isArchived || list.isSomeday) {
            inactiveIDs.insert(list.id)
        }
        let startOfToday = calendar.startOfDay(for: now)
        guard let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return 0
        }
        var count = 0
        for item in reminders where !item.isCompleted && !inactiveIDs.contains(item.listID) {
            if let schedule = item.effectiveScheduleDate, schedule < startOfTomorrow {
                count &+= 1
            }
        }
        return count
    }

    public func dockBadgeLabel(now: Date = Date(), calendar: Calendar = .current) -> String? {
        let count = authState == .fullAccess
            ? sidebarBadgeCount(for: .today, now: now, calendar: calendar)
            : 0
        return Self.dockBadgeLabel(for: count)
    }

    private func syncBridgeTodayBadgeCount(now: Date = Date(), calendar: Calendar = .current) {
        guard !isApplyingBulkSnapshot else { return }
        let count = authState == .fullAccess
            ? sidebarBadgeCount(for: .today, now: now, calendar: calendar)
            : 0
        bridge.updateTodayBadgeCount(count)
    }

    public func sidebarBadgeCount(for smartList: SmartList, now: Date = Date(), calendar: Calendar = .current) -> Int {
        switch smartList {
        case .calendar, .matrix, .logbook:
            return 0
        case .inbox, .today, .upcoming, .anytime, .someday:
            guard let snapshot = sidebarCountsForCurrentDay(now: now, calendar: calendar) else {
                return 0
            }
            switch smartList {
            case .inbox: return snapshot.inbox
            case .today: return snapshot.today
            case .upcoming: return snapshot.upcoming
            case .anytime: return snapshot.anytime
            case .someday: return snapshot.someday
            case .calendar, .matrix, .logbook: return 0
            }
        }
    }

    // Each reminder belongs to exactly one quadrant, including subtasks with
    // priorities different from their parent. History is collapsed per window.
    public var expandedMatrixHistory: Set<TaskPriority> = []

    public func matrixSections(applyFilter: Bool = true) -> [MatrixSection] {
        let inactive = inactiveListIDs
        var open: [TaskPriority: [ReminderItem]] = [:]
        var history: [TaskPriority: [ReminderItem]] = [:]
        var counts: [TaskPriority: Int] = [:]
        for item in reminders where !inactive.contains(item.listID) && !item.isSomeday {
            guard !applyFilter || matchesTagFilter(item) else { continue }
            if item.isCompleted || item.isCanceled {
                counts[item.priority, default: 0] += 1
                if expandedMatrixHistory.contains(item.priority) {
                    history[item.priority, default: []].append(item)
                }
            } else {
                open[item.priority, default: []].append(item)
            }
        }
        return MatrixSection.order.map { priority in
            MatrixSection(
                priority: priority,
                open: (open[priority] ?? []).sorted(by: Self.defaultSort),
                history: (history[priority] ?? []).sorted {
                    ($0.completionDate ?? .distantPast) > ($1.completionDate ?? .distantPast)
                },
                historyCount: counts[priority, default: 0]
            )
        }
    }

    // MARK: - Current Destination View Items & Tags

    public func unfilteredItemsForCurrentView(now: Date = Date(), calendar: Calendar = .current) -> [ReminderItem] {
        switch selectedDestination {
        case .smart(.inbox):
            return inboxReminders(now: now, calendar: calendar)
        case .smart(.today):
            return todayDaytimeReminders(now: now, calendar: calendar) + todayEveningReminders(now: now, calendar: calendar)
        case .smart(.upcoming):
            return upcomingSections(now: now, calendar: calendar).flatMap(\.items)
        case .smart(.matrix):
            return matrixSections(applyFilter: false).flatMap(\.visibleItems)
        case .smart(.calendar):
            return reminders(onDay: calendarSelectedDate, includeCompleted: showCompletedInUserList, calendar: calendar)
        case .smart(.anytime):
            return anytimeSections(now: now, calendar: calendar).flatMap(\.items)
        case .smart(.someday):
            return somedayReminders()
        case .smart(.logbook):
            return Array(sortedCompletedReminders.prefix(max(1, logbookDisplayLimit)))
        case .area(let areaName):
            return areaDirectTasks(for: areaName, includeCompleted: showCompletedInUserList)
        case .project(let listID):
            return projectTasks(for: listID, includeCompleted: showCompletedInUserList)
        }
    }

    public func availableTagsForCurrentView(now: Date = Date(), calendar: Calendar = .current) -> [String] {
        if selectedDestination == .smart(.logbook) {
            _ = reminders
            if let cache = cachedLogbookTags {
                return cache
            }
            var tags: Set<String> = []
            for item in sortedCompletedReminders {
                for tag in item.displayTags {
                    tags.insert(tag)
                }
            }
            let sorted = tags.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            cachedLogbookTags = sorted
            return sorted
        }
        var tags: Set<String> = []
        for item in unfilteredItemsForCurrentView(now: now, calendar: calendar) {
            for tag in item.displayTags {
                tags.insert(tag)
            }
        }
        return tags.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public var allKnownTags: [String] {
        let currentReminders = reminders
        if let cache = cachedAllKnownTags {
            return cache
        }
        var tags: Set<String> = []
        for item in currentReminders {
            for tag in item.displayTags {
                tags.insert(tag)
            }
        }
        let sorted = tags.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        cachedAllKnownTags = sorted
        return sorted
    }

    public func matchesTagFilter(_ item: ReminderItem) -> Bool {
        guard let filter = selectedTagFilter else { return true }
        return item.tags.contains { $0.caseInsensitiveCompare(filter) == .orderedSame }
    }

    public func visibleOrderedItemIDs(now: Date = Date(), calendar: Calendar = .current) -> [String] {
        if selectedDestination == .smart(.logbook) {
            return logbookPage(
                limit: logbookDisplayLimit,
                applySelectedTagFilter: true,
                now: now,
                calendar: calendar
            ).sections.flatMap(\.items).map(\.id)
        }
        switch selectedDestination {
        case .smart(.inbox):
            let items = inboxReminders(now: now, calendar: calendar).filter(matchesTagFilter)
            return displayEntries(for: items, includeCompletedChildren: false).map(\.id)
        case .smart(.today):
            let daytime = todayDaytimeReminders(now: now, calendar: calendar).filter(matchesTagFilter)
            let evening = todayEveningReminders(now: now, calendar: calendar).filter(matchesTagFilter)
            return displayEntries(for: daytime, includeCompletedChildren: false).map(\.id)
                + displayEntries(for: evening, includeCompletedChildren: false).map(\.id)
        case .smart(.upcoming):
            return upcomingSections(now: now, calendar: calendar)
                .flatMap { section in
                    let items = section.items.filter(matchesTagFilter)
                    return items.isEmpty ? [] : displayEntries(for: items, includeCompletedChildren: false).map(\.id)
                }
        case .smart(.anytime):
            return anytimeSections(now: now, calendar: calendar)
                .flatMap { section in
                    let items = section.items.filter(matchesTagFilter)
                    return items.isEmpty ? [] : displayEntries(for: items, includeCompletedChildren: false).map(\.id)
                }
        case .smart(.someday):
            let items = somedayReminders().filter(matchesTagFilter)
            return displayEntries(for: items, includeCompletedChildren: false).map(\.id)
        case .smart(.matrix):
            return matrixSections().flatMap(\.visibleItems).map(\.id)
        case .smart(.calendar):
            let items = reminders(onDay: calendarSelectedDate, includeCompleted: showCompletedInUserList, calendar: calendar).filter(matchesTagFilter)
            return displayEntries(for: items, includeCompletedChildren: showCompletedInUserList).map(\.id)
        case .area(let areaName):
            let items = areaDirectTasks(for: areaName, includeCompleted: showCompletedInUserList).filter(matchesTagFilter)
            return displayEntries(for: items, includeCompletedChildren: showCompletedInUserList).map(\.id)
        case .project(let listID):
            let items = projectTasks(for: listID, includeCompleted: showCompletedInUserList).filter(matchesTagFilter)
            return displayEntries(for: items, includeCompletedChildren: showCompletedInUserList).map(\.id)
        case .smart(.logbook):
            return []
        }
    }

    public func bestDestination(forTag tag: String, now: Date = Date(), calendar: Calendar = .current) -> SidebarDestination {
        let matching = reminders.filter { item in
            !item.isCompleted && item.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
        }
        guard !matching.isEmpty else { return .smart(.anytime) }

        let pool = inboxListIDs
        let listIDs = Set(matching.map(\.listID))
        if listIDs.count == 1, let singleListID = listIDs.first, !pool.contains(singleListID),
           let singleList = list(for: singleListID) {
            return singleList.isProjectList ? .project(singleList.id) : .area(singleList.areaName)
        }

        let areaNames = Set(matching.compactMap { item -> String? in
            guard !pool.contains(item.listID), let parent = list(for: item.listID), !parent.areaName.isEmpty else { return nil }
            return parent.areaName.lowercased()
        })
        if areaNames.count == 1, matching.allSatisfy({ !pool.contains($0.listID) && (list(for: $0.listID)?.hasArea == true) }),
           let first = matching.first, let parent = list(for: first.listID) {
            return .area(parent.areaName)
        }

        if matching.contains(where: { $0.isOverdue(now: now, calendar: calendar) || $0.isDueToday(now: now, calendar: calendar) }) {
            return .smart(.today)
        }
        if matching.contains(where: { $0.isUpcoming(now: now, calendar: calendar) }) {
            return .smart(.upcoming)
        }
        if matching.allSatisfy(\.isSomeday) {
            return .smart(.someday)
        }
        return .smart(.anytime)
    }

    // MARK: - Quick Find

    public func quickFindResults(
        query: String,
        filter: QuickFindFilter = QuickFindFilter(),
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [QuickFindMatch] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var matches: [QuickFindMatch] = []

        if filter.isActive {
            let matchesFilter = filter.predicate(now: now, calendar: calendar)
            let inactive = inactiveListIDs
            return openReminders.filter { item in
                !inactive.contains(item.listID) && matchesFilter(item)
                    && (trimmed.isEmpty || matchesSearch(item, query: trimmed))
            }
            .sorted(by: Self.defaultSort)
            .map(reminderMatch)
        }

        // 1. Smart lists & User lists
        for smart in SmartList.allCases {
            if trimmed.isEmpty || smart.title.lowercased().contains(trimmed) {
                matches.append(
                    .destination(
                        .smart(smart),
                        title: smart.title,
                        subtitle: "智能列表",
                        colorHex: smart.accentColorHex,
                        systemImage: smart.systemImage
                    )
                )
            }
        }
        for area in areaGroups {
            if trimmed.isEmpty || area.name.lowercased().contains(trimmed) {
                matches.append(
                    .destination(
                        .area(area.name),
                        title: area.name,
                        subtitle: "分区",
                        colorHex: area.colorHex,
                        systemImage: "shippingbox"
                    )
                )
            }
        }
        for proj in allProjectLists {
            if trimmed.isEmpty
                || proj.displayTitle.lowercased().contains(trimmed)
                || proj.areaName.lowercased().contains(trimmed)
                || proj.title.lowercased().contains(trimmed) {
                matches.append(
                    .destination(
                        .project(proj.id),
                        title: proj.displayTitle,
                        subtitle: proj.hasArea ? "项目 · \(proj.areaName)" : "项目",
                        colorHex: proj.colorHex,
                        systemImage: "circle.dotted"
                    )
                )
            }
        }

        if !trimmed.isEmpty {
            for proj in somedayProjectLists {
                if proj.displayTitle.lowercased().contains(trimmed)
                    || proj.areaName.lowercased().contains(trimmed)
                    || proj.title.lowercased().contains(trimmed) {
                    matches.append(
                        .destination(
                            .project(proj.id),
                            title: proj.displayTitle,
                            subtitle: proj.hasArea ? "某天 · \(proj.areaName)" : "某天 · 项目",
                            colorHex: SmartList.someday.accentColorHex,
                            systemImage: "circle.dashed"
                        )
                    )
                }
            }
            for area in archivedAreaGroups where area.name.lowercased().contains(trimmed) {
                matches.append(
                    .destination(
                        .area(area.name),
                        title: area.name,
                        subtitle: "已归档分区",
                        colorHex: area.colorHex,
                        systemImage: "archivebox"
                    )
                )
            }
            for proj in allProjectListsIncludingArchived where isProjectArchived(proj) {
                if proj.displayTitle.lowercased().contains(trimmed)
                    || proj.areaName.lowercased().contains(trimmed)
                    || proj.title.lowercased().contains(trimmed) {
                    matches.append(
                        .destination(
                            .project(proj.id),
                            title: proj.displayTitle,
                            subtitle: proj.hasArea ? "已归档项目 · \(proj.areaName)" : "已归档项目",
                            colorHex: proj.colorHex,
                            systemImage: "archivebox"
                        )
                    )
                }
            }
        }

        // 2. Tags (only when searching)
        if !trimmed.isEmpty {
            let tagCounts = openTagCounts()
            for tag in allKnownTags where tag.lowercased().contains(trimmed) {
                matches.append(.tag(tag, count: tagCounts[tag.lowercased()] ?? 0))
            }
        }

        // 3. Reminders (title, notes, checklist)
        let matchingReminders: [ReminderItem]
        if trimmed.isEmpty {
            let inactive = inactiveListIDs
            matchingReminders = openReminders
                .filter { !inactive.contains($0.listID) }
                .sorted(by: Self.defaultSort)
                .prefix(8)
                .map { $0 }
        } else {
            matchingReminders = reminders
                .filter { matchesSearch($0, query: trimmed) }
                .sorted { lhs, rhs in
                    if lhs.isCompleted != rhs.isCompleted {
                        return !lhs.isCompleted
                    }
                    let lTitle = lhs.title.lowercased().contains(trimmed)
                    let rTitle = rhs.title.lowercased().contains(trimmed)
                    if lTitle != rTitle {
                        return lTitle
                    }
                    return Self.defaultSort(lhs, rhs)
                }
                .prefix(25)
                .map { $0 }
        }

        matches.append(contentsOf: matchingReminders.map(reminderMatch))
        return matches
    }

    private func matchesSearch(_ item: ReminderItem, query: String) -> Bool {
        item.title.lowercased().contains(query)
            || item.notesBody.lowercased().contains(query)
            || item.checklist.contains(where: { $0.title.lowercased().contains(query) })
            || item.displayTags.contains(where: { $0.lowercased().contains(query) })
    }

    private func reminderMatch(_ item: ReminderItem) -> QuickFindMatch {
        let parentList = list(for: item.listID)
        return .reminder(
            item,
            listTitle: parentList?.qualifiedDisplayTitle ?? "提醒事项",
            listColorHex: parentList?.colorHex ?? "#509CFF"
        )
    }

    public func activateQuickFindMatch(_ match: QuickFindMatch) {
        isQuickFindPresented = false
        switch match {
        case .destination(let destination, _, _, _, _):
            selectedDestination = destination
        case .tag(let tag, _):
            selectedDestination = bestDestination(forTag: tag)
            selectedTagFilter = tag
        case .reminder(let item, _, _):
            let dest = destinationForReminder(item)
            selectedTagFilter = nil
            preserveSelectionOnNextNavigation = true
            selectedDestination = dest
            if dest == .smart(.logbook),
               let idx = sortedCompletedReminders.firstIndex(where: { $0.id == item.id }) {
                let pageSize = max(1, logbookPageSize)
                let requiredLimit = ((idx / pageSize) + 1) * pageSize
                logbookDisplayLimit = max(logbookDisplayLimit, requiredLimit)
            }
            selectSingle(id: item.id)
            expandedReminderID = item.id
        }
    }

    private func destinationForReminder(_ item: ReminderItem, now: Date = Date(), calendar: Calendar = .current) -> SidebarDestination {
        if let parent = list(for: item.listID), !inboxListIDs.contains(parent.id) {
            return parent.isProjectList ? .project(parent.id) : .area(parent.areaName)
        }
        if item.isCompleted {
            return .smart(.logbook)
        }
        if isInInbox(item) {
            return .smart(.inbox)
        }
        if item.isSomeday {
            return .smart(.someday)
        }
        if item.isOverdue(now: now, calendar: calendar) || item.isDueToday(now: now, calendar: calendar) {
            return .smart(.today)
        }
        if item.isUpcoming(now: now, calendar: calendar) {
            return .smart(.upcoming)
        }
        return .smart(.anytime)
    }

    // MARK: - Keyboard Navigation & Multi-Selection

    public var activeSelectedIDs: [String] {
        let ordered = visibleOrderedItemIDs()
        let inView = ordered.filter { selectedReminderIDs.contains($0) }
        if selectedDestination == .smart(.matrix) { return inView }
        if !inView.isEmpty {
            return inView
        }
        if let id = selectedReminderID {
            return [id]
        }
        return []
    }

    public func isSelected(_ id: String) -> Bool {
        selectedReminderIDs.contains(id) || selectedReminderID == id
    }

    public func selectSingle(id: String) {
        isUpdatingSelectionSet = true
        selectedReminderIDs = [id]
        selectedReminderID = id
        selectionAnchorID = id
        isUpdatingSelectionSet = false
    }

    public func toggleSelection(id: String) {
        isUpdatingSelectionSet = true
        if selectedReminderIDs.contains(id) {
            selectedReminderIDs.remove(id)
            if selectedReminderID == id {
                selectedReminderID = activeSelectedIDs.first
            }
            if selectionAnchorID == id {
                selectionAnchorID = selectedReminderID
            }
        } else {
            selectedReminderIDs.insert(id)
            selectedReminderID = id
            selectionAnchorID = id
        }
        isUpdatingSelectionSet = false
    }

    public func extendSelection(to id: String) {
        let ids = visibleOrderedItemIDs()
        guard let targetIdx = ids.firstIndex(of: id) else {
            selectSingle(id: id)
            return
        }
        let anchorID = selectionAnchorID ?? selectedReminderID
        guard let anchorID, let anchorIdx = ids.firstIndex(of: anchorID) else {
            selectSingle(id: id)
            return
        }
        let lower = min(anchorIdx, targetIdx)
        let upper = max(anchorIdx, targetIdx)
        isUpdatingSelectionSet = true
        selectionAnchorID = anchorID
        selectedReminderIDs = Set(ids[lower...upper])
        selectedReminderID = id
        isUpdatingSelectionSet = false
    }

    public func navigateSelection(delta: Int) {
        let ids = visibleOrderedItemIDs()
        guard !ids.isEmpty else { return }
        guard let currentID = selectedReminderID,
              let index = ids.firstIndex(of: currentID) else {
            selectSingle(id: delta >= 0 ? ids[0] : ids[ids.count - 1])
            return
        }
        let nextIndex = max(0, min(ids.count - 1, index + delta))
        selectSingle(id: ids[nextIndex])
    }

    public func selectFirst() {
        guard let first = visibleOrderedItemIDs().first else { return }
        selectSingle(id: first)
    }

    public func selectLast() {
        guard let last = visibleOrderedItemIDs().last else { return }
        selectSingle(id: last)
    }

    public func extendSelection(delta: Int) {
        let ids = visibleOrderedItemIDs()
        guard !ids.isEmpty else { return }
        guard let currentID = selectedReminderID,
              let currentIdx = ids.firstIndex(of: currentID) else {
            selectSingle(id: delta >= 0 ? ids[0] : ids[ids.count - 1])
            return
        }
        let anchorID = selectionAnchorID.flatMap { ids.contains($0) ? $0 : nil } ?? currentID
        guard let anchorIdx = ids.firstIndex(of: anchorID) else {
            selectSingle(id: currentID)
            return
        }
        let nextIndex = max(0, min(ids.count - 1, currentIdx + delta))
        let lower = min(anchorIdx, nextIndex)
        let upper = max(anchorIdx, nextIndex)
        isUpdatingSelectionSet = true
        selectionAnchorID = anchorID
        selectedReminderIDs = Set(ids[lower...upper])
        selectedReminderID = ids[nextIndex]
        isUpdatingSelectionSet = false
    }

    public func extendSelectionToEdge(top: Bool) {
        let ids = visibleOrderedItemIDs()
        guard !ids.isEmpty else { return }
        guard let currentID = selectedReminderID,
              ids.contains(currentID) else {
            selectSingle(id: top ? ids[0] : ids[ids.count - 1])
            return
        }
        let anchorID = selectionAnchorID.flatMap { ids.contains($0) ? $0 : nil } ?? currentID
        guard let anchorIdx = ids.firstIndex(of: anchorID) else {
            selectSingle(id: top ? ids[0] : ids[ids.count - 1])
            return
        }
        let targetIdx = top ? 0 : ids.count - 1
        let lower = min(anchorIdx, targetIdx)
        let upper = max(anchorIdx, targetIdx)
        isUpdatingSelectionSet = true
        selectionAnchorID = anchorID
        selectedReminderIDs = Set(ids[lower...upper])
        selectedReminderID = ids[targetIdx]
        isUpdatingSelectionSet = false
    }

    public func selectAllVisible() {
        let ids = visibleOrderedItemIDs()
        guard !ids.isEmpty else { return }
        isUpdatingSelectionSet = true
        selectedReminderIDs = Set(ids)
        if selectedReminderID == nil || !selectedReminderIDs.contains(selectedReminderID!) {
            selectedReminderID = ids.first
        }
        selectionAnchorID = selectedReminderID
        isUpdatingSelectionSet = false
    }

    public func clearSelection() {
        isUpdatingSelectionSet = true
        selectedReminderIDs = []
        selectedReminderID = nil
        selectionAnchorID = nil
        isUpdatingSelectionSet = false
    }

    public func goBack() {
        guard let previous = destinationHistory.popLast() else { return }
        destinationForwardStack.append(selectedDestination)
        isNavigatingHistory = true
        selectedDestination = previous
        isNavigatingHistory = false
    }

    public func goForward() {
        guard let next = destinationForwardStack.popLast() else { return }
        destinationHistory.append(selectedDestination)
        isNavigatingHistory = true
        selectedDestination = next
        isNavigatingHistory = false
    }

    public func allSidebarDestinations() -> [SidebarDestination] {
        var result: [SidebarDestination] = SmartList.allCases.map { .smart($0) }
        for proj in standaloneProjects {
            result.append(.project(proj.id))
        }
        for area in areaGroups {
            result.append(.area(area.name))
            let isCollapsed = collapsedAreaIDs.contains { $0.caseInsensitiveCompare(area.name) == .orderedSame }
            if !isCollapsed {
                for proj in area.projectLists {
                    result.append(.project(proj.id))
                }
            }
        }
        return result
    }

    public func navigateSidebar(delta: Int) {
        let destinations = allSidebarDestinations()
        guard !destinations.isEmpty else { return }
        guard let idx = destinations.firstIndex(of: selectedDestination) else {
            selectedDestination = destinations[0]
            return
        }
        let next = (idx + delta + destinations.count) % destinations.count
        selectedDestination = destinations[next]
    }

    public func showSelectedInParentList() {
        guard let item = reminder(for: selectedReminderID) else { return }
        preserveSelectionOnNextNavigation = true
        selectedDestination = destinationForReminder(item)
        selectSingle(id: item.id)
    }

    public func clearTagFilter() {
        selectedTagFilter = nil
    }

    public func requestAddChecklistItemToSelected() {
        guard let id = selectedReminderID ?? activeSelectedIDs.first else { return }
        if expandedReminderID != id {
            expandedReminderID = id
        }
        checklistAddTrigger = UUID()
    }

    public func saveAndCloseExpandedCard() {
        guard expandedReminderID != nil else { return }
        commitExpandedTrigger = UUID()
    }

    // MARK: - Batch & Shortcut Mutations

    public func scheduleSelectedToday(now: Date = Date(), calendar: Calendar = .current) async {
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        let today = calendar.startOfDay(for: now)
        var snapshots: [UndoSnapshot] = []
        for id in targets {
            guard var item = reminder(for: id) else { continue }
            let previous = item
            item.dueDate = Self.alignedDate(on: today, preservingTimeFrom: item, calendar: calendar)
            item.startDate = nil
            item.setEveningTag(false)
            item.setSomeday(false)
            item.setAnytimeTag(false)
            if await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
            }
        }
        if !snapshots.isEmpty {
            let msg = "已安排到「今天」"
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func scheduleSelectedEvening(now: Date = Date(), calendar: Calendar = .current) async {
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        let today = calendar.startOfDay(for: now)
        var snapshots: [UndoSnapshot] = []
        for id in targets {
            guard var item = reminder(for: id) else { continue }
            let previous = item
            item.dueDate = Self.alignedDate(on: today, preservingTimeFrom: item, calendar: calendar)
            item.startDate = nil
            item.setEveningTag(true)
            item.setSomeday(false)
            item.setAnytimeTag(false)
            if await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
            }
        }
        if !snapshots.isEmpty {
            let msg = "已安排到「今晚」"
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func scheduleSelectedAnytime() async {
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        let pool = inboxListIDs
        var snapshots: [UndoSnapshot] = []
        for id in targets {
            guard var item = reminder(for: id) else { continue }
            let previous = item
            item.dueDate = nil
            item.hasDueTime = false
            item.startDate = nil
            item.recurrenceRule = nil
            item.setEveningTag(false)
            item.setSomeday(false)
            item.setAnytimeTag(pool.contains(item.listID))
            if await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
            }
        }
        if !snapshots.isEmpty {
            let msg = "已移动到「随时」"
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func scheduleSelectedSomeday() async {
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        var snapshots: [UndoSnapshot] = []
        for id in targets {
            guard var item = reminder(for: id) else { continue }
            let previous = item
            item.dueDate = nil
            item.hasDueTime = false
            item.startDate = nil
            item.recurrenceRule = nil
            item.setEveningTag(false)
            item.setAnytimeTag(false)
            item.setSomeday(true)
            if await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
            }
        }
        if !snapshots.isEmpty {
            let msg = "已移动到「某天」"
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func shiftSelectedDueDate(days: Int, now: Date = Date(), calendar: Calendar = .current) async {
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        var snapshots: [UndoSnapshot] = []
        for id in targets {
            guard var item = reminder(for: id) else { continue }
            let previous = item
            let base = item.effectiveScheduleDate ?? calendar.startOfDay(for: now)
            if let shifted = calendar.date(byAdding: .day, value: days, to: base) {
                if item.dueDate == nil && item.startDate != nil {
                    item.startDate = nil
                }
                item.dueDate = shifted
                item.setEveningTag(false)
                item.setSomeday(false)
                item.setAnytimeTag(false)
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                }
            }
        }
        if !snapshots.isEmpty {
            let label = days > 0 ? "延后 \(days) 天" : "提前 \(-days) 天"
            let msg = "已\(label)"
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func setDeadlineOnSelected(_ date: Date?) async {
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        var snapshots: [UndoSnapshot] = []
        for id in targets {
            guard var item = reminder(for: id) else { continue }
            let previous = item
            item.deadlineDate = date
            if await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
            }
        }
        if !snapshots.isEmpty {
            let msg: String
            if let date {
                msg = "已设置截止日期 \(Self.monthDayFormatter.string(from: date))"
            } else {
                msg = "已清除截止日期"
            }
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func setPriorityOnSelected(_ priority: TaskPriority) async {
        await setPriority(priority, on: activeSelectedIDs)
    }

    @discardableResult
    public func handleDrop(_ payload: DragPayload, ontoQuadrant priority: TaskPriority) async -> Bool {
        guard authState == .fullAccess, case .tasks(let ids) = payload else { return false }
        let inactive = inactiveListIDs
        let targets = ids.filter { id in
            guard let item = reminder(for: id), !item.isCompleted, !item.isCanceled,
                  !item.isSomeday, !inactive.contains(item.listID) else { return false }
            return list(for: item.listID)?.allowsContentModifications == true
        }
        return await setPriority(priority, on: targets)
    }

    @discardableResult
    private func setPriority(_ priority: TaskPriority, on targets: [String]) async -> Bool {
        var seen = Set<String>()
        var failure: String?
        var snapshots: [UndoSnapshot] = []
        for id in targets where seen.insert(id).inserted {
            guard var item = reminder(for: id), item.priority != priority else { continue }
            let previous = item
            item.priority = priority
            if await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
            } else {
                failure = errorMessage
            }
        }
        if let failure { errorMessage = failure }
        if !snapshots.isEmpty {
            let msg = priority == .none ? "已清除优先级" : "已设为「\(priority.displayName)」优先级"
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
        return !snapshots.isEmpty
    }

    public func toggleCompleteSelected() async {
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        var snapshots: [UndoSnapshot] = []
        for id in targets {
            if let snap = await toggleCompleteInternal(id: id) {
                snapshots.append(snap)
            }
        }
        if !snapshots.isEmpty {
            let msg: String
            if snapshots.count == 1, let after = snapshots[0].after {
                msg = after.isCompleted ? "已完成「\(after.title)」" : "已重新打开「\(after.title)」"
            } else {
                msg = "已更新 \(snapshots.count) 项完成状态"
            }
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func cancelSelected() async {
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        var snapshots: [UndoSnapshot] = []
        for id in targets {
            guard var item = reminder(for: id) else { continue }
            let previous = item
            if item.isCompleted && item.isCanceled {
                item.isCompleted = false
                item.completionDate = nil
                item.setCanceled(false)
            } else {
                item.isCompleted = true
                item.completionDate = Date()
                item.setCanceled(true)
                if expandedReminderID == id {
                    expandedReminderID = nil
                }
            }
            if await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
            }
        }
        if !snapshots.isEmpty {
            let msg: String
            if snapshots.count == 1, let after = snapshots[0].after {
                msg = after.isCanceled ? "已取消「\(after.title)」" : "已恢复「\(after.title)」"
            } else {
                msg = "已更新 \(snapshots.count) 项取消状态"
            }
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func duplicateSelected() async {
        guard authState == .fullAccess else { return }
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        var createdItems: [ReminderItem] = []
        for id in targets {
            guard let item = reminder(for: id) else { continue }
            let draft = ReminderDraft(
                title: item.title,
                listID: item.listID,
                notesBody: item.notesBody,
                checklist: item.checklist.map { ChecklistItem(title: $0.title, isCompleted: $0.isCompleted) },
                tags: item.tags,
                dueDate: item.dueDate,
                hasDueTime: item.hasDueTime,
                startDate: item.startDate,
                deadlineDate: item.deadlineDate,
                priority: item.priority,
                recurrenceRule: item.recurrenceRule,
                url: item.url,
                parentReminderID: item.parentReminderID
            )
            do {
                let created = try await store.createReminder(draft)
                reminders.insert(created, at: 0)
                createdItems.append(created)
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        if let first = createdItems.first {
            let ids = createdItems.map(\.id)
            isUpdatingSelectionSet = true
            selectedReminderIDs = Set(ids)
            selectedReminderID = first.id
            selectionAnchorID = first.id
            isUpdatingSelectionSet = false
            let msg = "已复制 \(createdItems.count) 项待办"
            recordUndo(description: msg, snapshots: createdItems.map { UndoSnapshot(previous: nil, after: $0) })
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func deleteSelected() async {
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        let targetSet = Set(targets)
        var snapshots: [UndoSnapshot] = []
        await detachDirectChildren(of: targetSet, snapshots: &snapshots)
        for id in targets {
            if let snap = await deleteItemInternal(id: id) {
                snapshots.append(snap)
            }
        }
        if !snapshots.isEmpty {
            let removedCount = snapshots.filter { $0.after == nil }.count
            let msg: String
            if removedCount == 1, let removed = snapshots.first(where: { $0.after == nil })?.previous {
                msg = "已删除「\(removed.title)」"
            } else {
                msg = "已删除 \(max(1, removedCount)) 项待办"
            }
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func moveSelected(toListID: String) async {
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        let targetList = list(for: toListID)
        let targetName = targetList?.qualifiedDisplayTitle ?? "目标列表"
        let isTargetCategorized = !inboxListIDs.contains(toListID)
        let targetSet = Set(targets)
        var snapshots: [UndoSnapshot] = []
        for id in targets {
            guard var item = reminder(for: id), item.listID != toListID else { continue }
            let previous = item
            item.listID = toListID
            if isTargetCategorized {
                item.setAnytimeTag(false)
            }
            if await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                await moveDescendants(
                    of: id,
                    toListID: toListID,
                    excluding: targetSet,
                    clearAnytimeIfCategorized: isTargetCategorized,
                    snapshots: &snapshots
                )
            }
        }
        if !snapshots.isEmpty {
            let msg = "已移动 \(snapshots.count) 项到「\(targetName)」"
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func moveSelected(toAreaName areaName: String) async {
        guard let direct = await ensureDirectList(forArea: areaName) else { return }
        await moveSelected(toListID: direct.id)
    }

    public func moveSelectedToInbox() async {
        guard let targetList = primaryInboxList else { return }
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        let targetSet = Set(targets)
        var snapshots: [UndoSnapshot] = []
        for id in targets {
            guard var item = reminder(for: id) else { continue }
            let previous = item
            item.listID = targetList.id
            item.dueDate = nil
            item.hasDueTime = false
            item.startDate = nil
            item.setEveningTag(false)
            item.setSomeday(false)
            item.setAnytimeTag(false)
            if await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                await moveDescendants(
                    of: id,
                    toListID: targetList.id,
                    excluding: targetSet,
                    clearAnytimeIfCategorized: false,
                    snapshots: &snapshots
                )
            }
        }
        if !snapshots.isEmpty {
            let msg = "已移动 \(snapshots.count) 项到「收件箱」"
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    // MARK: - Area & Project List Mutations ("分区/项目" & "已归档/分区/项目")

    public func ensureDirectList(forArea areaName: String, preferredColorHex: String? = nil) async -> ReminderList? {
        let clean = ReminderList.sanitizedAreaName(areaName)
        guard !clean.isEmpty else { return nil }
        if Self.reservedAreaNames.contains(clean.lowercased()) {
            errorMessage = "分区名称不能使用保留名称「\(clean)」。"
            return nil
        }
        if let group = areaGroup(named: clean) {
            if isAreaArchived(group.name), let archivedDirect = group.directLists.first {
                return archivedDirect
            }
            if let activeDirect = group.directLists.first(where: { !$0.isArchived }) {
                return activeDirect
            }
        }
        let color = preferredColorHex ?? areaGroup(named: clean)?.colorHex ?? "#509CFF"
        do {
            let created = try await store.createList(title: clean, colorHex: color)
            lists.append(created)
            errorMessage = nil
            return created
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func createArea(name: String, colorHex: String) async {
        let clean = ReminderList.sanitizedAreaName(name)
        guard !clean.isEmpty else { return }
        if Self.reservedAreaNames.contains(clean.lowercased()) {
            errorMessage = "不能创建名为「\(clean)」的分区，该名称为系统保留名称。"
            return
        }
        if let existing = areaGroup(named: clean) {
            if isAreaArchived(existing.name) {
                await unarchiveArea(named: existing.name)
                selectedDestination = .area(existing.name)
                return
            }
            if existing.directLists.contains(where: { !$0.isArchived }) {
                selectedDestination = .area(existing.name)
                return
            }
        }
        do {
            let created = try await store.createList(title: clean, colorHex: colorHex)
            lists.append(created)
            selectedDestination = .area(clean)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func renameArea(from oldName: String, to newName: String, colorHex: String) async {
        let cleanNew = ReminderList.sanitizedAreaName(newName)
        guard !cleanNew.isEmpty, let group = areaGroup(named: oldName) else { return }
        if Self.reservedAreaNames.contains(cleanNew.lowercased()) {
            errorMessage = "分区名称不能改为保留名称「\(cleanNew)」。"
            return
        }
        let isSameArea = (cleanNew.caseInsensitiveCompare(group.name) == .orderedSame)
        if !isSameArea, areaGroup(named: cleanNew) != nil {
            errorMessage = "已存在名为「\(cleanNew)」的分区，无法重命名覆盖。"
            return
        }

        do {
            for direct in group.directLists {
                let nextDirectTitle: String
                if direct.isArchived {
                    nextDirectTitle = ReminderList.archivedTitle(for: cleanNew)
                } else if direct.isSomeday {
                    nextDirectTitle = ReminderList.somedayTitle(for: cleanNew)
                } else {
                    nextDirectTitle = cleanNew
                }
                try await store.renameList(id: direct.id, title: nextDirectTitle, colorHex: colorHex)
                if let idx = lists.firstIndex(where: { $0.id == direct.id }) {
                    lists[idx].title = nextDirectTitle
                    lists[idx].colorHex = colorHex
                }
            }
            let isVirtualArea = group.directLists.isEmpty
            for proj in group.projectLists {
                let nextFullTitle = cleanNew == group.name
                    ? proj.title
                    : ReminderList.formattedProjectListTitle(area: cleanNew, project: proj.displayTitle, archived: proj.isArchived, someday: proj.isSomeday)
                let nextColor = isVirtualArea ? colorHex : proj.colorHex
                if nextFullTitle != proj.title || nextColor != proj.colorHex {
                    try await store.renameList(id: proj.id, title: nextFullTitle, colorHex: nextColor)
                    if let idx = lists.firstIndex(where: { $0.id == proj.id }) {
                        lists[idx].title = nextFullTitle
                        lists[idx].colorHex = nextColor
                    }
                }
            }
            if cleanNew != group.name {
                if let existingCollapsed = collapsedAreaIDs.first(where: { $0.caseInsensitiveCompare(group.name) == .orderedSame }) {
                    collapsedAreaIDs.remove(existingCollapsed)
                    collapsedAreaIDs.insert(cleanNew)
                }
                if case .area(let selectedArea) = selectedDestination,
                   selectedArea.caseInsensitiveCompare(group.name) == .orderedSame {
                    selectedDestination = .area(cleanNew)
                }
                if let orderIdx = bridge.manualAreaOrder.firstIndex(where: { $0.caseInsensitiveCompare(group.name) == .orderedSame }) {
                    bridge.manualAreaOrder[orderIdx] = cleanNew
                }
                let oldKey = group.name.lowercased()
                let newKey = cleanNew.lowercased()
                if oldKey != newKey, let existingProjOrder = bridge.manualProjectOrderByArea.removeValue(forKey: oldKey) {
                    bridge.manualProjectOrderByArea[newKey] = existingProjOrder
                }
            }
            errorMessage = nil
        } catch {
            let failureMessage = error.localizedDescription
            await refresh()
            errorMessage = failureMessage
        }
    }

    public func deleteArea(named areaName: String) async {
        guard let group = areaGroup(named: areaName) else { return }
        let toDelete: [ReminderList] = group.directLists + group.projectLists
        var deletedIDs: Set<String> = []
        do {
            for target in toDelete {
                try await store.deleteList(id: target.id)
                deletedIDs.insert(target.id)
            }
            lists.removeAll { deletedIDs.contains($0.id) }
            reminders.removeAll { deletedIDs.contains($0.listID) }
            collapsedAreaIDs = collapsedAreaIDs.filter { $0.caseInsensitiveCompare(areaName) != .orderedSame }
            bridge.manualAreaOrder.removeAll { $0.caseInsensitiveCompare(areaName) == .orderedSame }
            switch selectedDestination {
            case .area(let currentName) where currentName.caseInsensitiveCompare(areaName) == .orderedSame:
                selectedDestination = .smart(.today)
            case .project(let listID) where deletedIDs.contains(listID):
                selectedDestination = .smart(.today)
            default:
                break
            }
            errorMessage = nil
        } catch {
            let failureMessage = error.localizedDescription
            await refresh()
            errorMessage = failureMessage
        }
    }

    public func createProject(title: String, inAreaName areaName: String? = nil, colorHex: String? = nil) async {
        guard authState == .fullAccess else { return }
        let cleanArea = areaName.map { ReminderList.sanitizedAreaName($0) } ?? ""
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        if !cleanArea.isEmpty && Self.reservedAreaNames.contains(cleanArea.lowercased()) {
            errorMessage = "项目不能创建在保留名称「\(cleanArea)」下。"
            return
        }
        let fullTitle = ReminderList.formattedProjectListTitle(area: cleanArea, project: cleanTitle)
        if lists.contains(where: { $0.title.caseInsensitiveCompare(fullTitle) == .orderedSame }) {
            errorMessage = "已存在同名项目列表「\(fullTitle)」。"
            return
        }
        let existingGroup = cleanArea.isEmpty ? nil : areaGroup(named: cleanArea)
        let resolvedColor = colorHex ?? existingGroup?.colorHex ?? "#509CFF"
        do {
            let created = try await store.createList(title: fullTitle, colorHex: resolvedColor)
            lists.append(created)
            // If parent area only had archived direct lists, unarchive them so the area stays unified.
            if let existingGroup,
               !existingGroup.directLists.contains(where: { !$0.isArchived }) {
                for archivedDirect in existingGroup.directLists where archivedDirect.isArchived && archivedDirect.allowsContentModifications {
                    let unarchivedTitle = ReminderList.unarchivedTitle(for: archivedDirect.title)
                    if !lists.contains(where: { $0.id != archivedDirect.id && $0.title.caseInsensitiveCompare(unarchivedTitle) == .orderedSame }) {
                        try await store.renameList(id: archivedDirect.id, title: unarchivedTitle, colorHex: archivedDirect.colorHex)
                        if let idx = lists.firstIndex(where: { $0.id == archivedDirect.id }) {
                            lists[idx].title = unarchivedTitle
                        }
                    }
                }
            }
            selectedDestination = .project(created.id)
            errorMessage = nil
            let toastMsg = cleanArea.isEmpty ? "已创建项目「\(cleanTitle)」" : "已创建项目列表「\(fullTitle)」"
            showToast(UndoToast(message: toastMsg))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func renameProject(listID: String, toNewProjectTitle newTitle: String, colorHex: String? = nil) async {
        guard let existing = projectList(for: listID) else { return }
        let cleanTitle = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let fullTitle = ReminderList.formattedProjectListTitle(area: existing.areaName, project: cleanTitle, archived: existing.isArchived, someday: existing.isSomeday)
        if lists.contains(where: { $0.id != listID && $0.title.caseInsensitiveCompare(fullTitle) == .orderedSame }) {
            errorMessage = "已存在同名项目列表「\(fullTitle)」。"
            return
        }
        let resolvedColor = colorHex ?? existing.colorHex
        await renameList(id: listID, title: fullTitle, colorHex: resolvedColor)
    }

    public func moveProject(listID: String, toAreaName targetArea: String?) async {
        guard let existing = projectList(for: listID) else { return }
        let cleanTarget = targetArea.map { ReminderList.sanitizedAreaName($0) } ?? ""
        if cleanTarget.isEmpty {
            guard existing.hasArea else { return }
            let fullTitle = ReminderList.formattedProjectListTitle(area: "", project: existing.displayTitle, archived: existing.isArchived, someday: existing.isSomeday)
            if lists.contains(where: { $0.id != listID && $0.title.caseInsensitiveCompare(fullTitle) == .orderedSame }) {
                errorMessage = "已存在同名无分区项目「\(fullTitle)」。"
                return
            }
            await renameList(id: listID, title: fullTitle, colorHex: existing.colorHex)
            if errorMessage == nil {
                let oldKey = existing.areaName.lowercased()
                if var oldOrder = bridge.manualProjectOrderByArea[oldKey] {
                    oldOrder.removeAll { $0 == listID }
                    bridge.manualProjectOrderByArea[oldKey] = oldOrder.isEmpty ? nil : oldOrder
                }
                showToast(UndoToast(message: "已将项目「\(existing.displayTitle)」移出分区"))
            }
            return
        }
        guard cleanTarget.caseInsensitiveCompare(existing.areaName) != .orderedSame else { return }
        if Self.reservedAreaNames.contains(cleanTarget.lowercased()) {
            errorMessage = "不能将项目移动到保留名称「\(cleanTarget)」下。"
            return
        }
        let fullTitle = ReminderList.formattedProjectListTitle(area: cleanTarget, project: existing.displayTitle, archived: existing.isArchived, someday: existing.isSomeday)
        if lists.contains(where: { $0.id != listID && $0.title.caseInsensitiveCompare(fullTitle) == .orderedSame }) {
            errorMessage = "目标分区已存在同名项目「\(fullTitle)」。"
            return
        }
        let resolvedColor = areaGroup(named: cleanTarget)?.colorHex ?? existing.colorHex
        await renameList(id: listID, title: fullTitle, colorHex: resolvedColor)
        if errorMessage == nil {
            let oldKey = existing.hasArea ? existing.areaName.lowercased() : Self.standaloneProjectOrderKey
            if var oldOrder = bridge.manualProjectOrderByArea[oldKey] {
                oldOrder.removeAll { $0 == listID }
                bridge.manualProjectOrderByArea[oldKey] = oldOrder.isEmpty ? nil : oldOrder
            }
            showToast(UndoToast(message: "已移动项目到「\(fullTitle)」"))
        }
    }

    public func deleteProject(listID: String) async {
        await deleteList(id: listID)
    }

    @discardableResult
    public func convertReminderToProject(id: String, draftOverride: ReminderItem? = nil) async -> ReminderList? {
        guard authState == .fullAccess else { return nil }
        guard let stored = reminder(for: id) else { return nil }
        let source = draftOverride ?? stored

        if let parent = list(for: source.listID), !parent.allowsContentModifications {
            errorMessage = RemindersStoreError.listNotModifiable.localizedDescription
            return nil
        }

        let targetAreaName: String
        let resolvedColor: String
        if let parent = list(for: source.listID),
           !inboxListIDs.contains(parent.id),
           parent.hasArea,
           !isAreaArchived(parent.areaName) {
            targetAreaName = parent.areaName
            resolvedColor = areaGroup(named: parent.areaName)?.colorHex ?? parent.colorHex
        } else {
            targetAreaName = ""
            resolvedColor = "#509CFF"
        }

        let isSomedayProject = source.isSomeday && !source.isCompleted
        let sanitizedBase = source.title
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let baseTitle = sanitizedBase.isEmpty ? "未命名项目" : sanitizedBase

        var candidateTitle = baseTitle
        var fullTitle = ReminderList.formattedProjectListTitle(
            area: targetAreaName,
            project: candidateTitle,
            archived: false,
            someday: isSomedayProject
        )
        var suffix = 2
        while lists.contains(where: { $0.title.caseInsensitiveCompare(fullTitle) == .orderedSame }) {
            candidateTitle = "\(baseTitle) \(suffix)"
            fullTitle = ReminderList.formattedProjectListTitle(
                area: targetAreaName,
                project: candidateTitle,
                archived: false,
                someday: isSomedayProject
            )
            suffix += 1
        }

        var childDrafts: [ReminderDraft] = []
        let trimmedNotes = source.notesBody.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotes.isEmpty || source.url != nil {
            childDrafts.append(
                ReminderDraft(
                    title: "项目备注",
                    listID: nil,
                    notesBody: trimmedNotes,
                    checklist: [],
                    tags: source.displayTags,
                    dueDate: source.dueDate,
                    hasDueTime: source.hasDueTime,
                    startDate: nil,
                    deadlineDate: source.deadlineDate,
                    priority: source.priority,
                    recurrenceRule: nil,
                    url: source.url
                )
            )
        }
        for entry in source.checklist {
            let entryTitle = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !entryTitle.isEmpty else { continue }
            childDrafts.append(
                ReminderDraft(
                    title: entryTitle,
                    listID: nil,
                    isCompleted: entry.isCompleted,
                    completionDate: entry.isCompleted ? Date() : nil
                )
            )
        }

        let createdList: ReminderList
        do {
            createdList = try await store.createList(title: fullTitle, colorHex: resolvedColor)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }

        var createdChildren: [ReminderItem] = []
        createdChildren.reserveCapacity(childDrafts.count)
        do {
            for var draft in childDrafts {
                draft.listID = createdList.id
                let createdChild = try await store.createReminder(draft)
                createdChildren.append(createdChild)
            }
        } catch {
            let failureMessage = error.localizedDescription
            try? await store.deleteList(id: createdList.id)
            errorMessage = failureMessage
            return nil
        }

        // Also promote existing real sub-to-dos into the new project list (preserving all metadata).
        let existingSubtasks = allDescendantSubtasks(of: source.id)
        let originalSubtaskSnapshots = existingSubtasks
        var migratedSubtasks: [ReminderItem] = []
        for var sub in existingSubtasks {
            sub.listID = createdList.id
            if sub.parentReminderID == source.stableLinkID || sub.parentReminderID == source.id {
                sub.parentReminderID = nil
            }
            sub.setAnytimeTag(false)
            do {
                let updatedSub = try await store.updateReminder(sub)
                migratedSubtasks.append(updatedSub)
            } catch {
                // Best-effort revert already migrated subtasks and delete created list on failure.
                for orig in originalSubtaskSnapshots where migratedSubtasks.contains(where: { $0.id == orig.id }) {
                    _ = try? await store.updateReminder(orig)
                }
                try? await store.deleteList(id: createdList.id)
                errorMessage = error.localizedDescription
                return nil
            }
        }

        let previousDestination = selectedDestination
        lists.append(createdList)
        for updatedSub in migratedSubtasks {
            if let idx = reminders.firstIndex(where: { $0.id == updatedSub.id }) {
                reminders[idx] = updatedSub
            }
        }
        reminders.append(contentsOf: createdChildren)

        do {
            try await store.deleteReminder(id: source.id)
        } catch {
            let failureMessage = error.localizedDescription
            await refresh()
            errorMessage = failureMessage
            return createdList
        }

        reminders.removeAll { $0.id == source.id }
        if expandedReminderID == source.id {
            expandedReminderID = nil
        }
        clearSelection()
        selectedDestination = .project(createdList.id)
        errorMessage = nil

        let finalProjectTitle = candidateTitle
        let createdListID = createdList.id
        pendingCustomUndo = { [weak self] in
            guard let self else { return }
            let restoreDraft = ReminderDraft(
                title: source.title,
                listID: source.listID,
                notesBody: source.notesBody,
                checklist: source.checklist,
                tags: source.tags,
                dueDate: source.dueDate,
                hasDueTime: source.hasDueTime,
                startDate: source.startDate,
                deadlineDate: source.deadlineDate,
                priority: source.priority,
                recurrenceRule: source.recurrenceRule,
                url: source.url,
                isCompleted: source.isCompleted,
                completionDate: source.completionDate,
                parentReminderID: source.parentReminderID
            )
            do {
                let restored = try await self.store.createReminder(restoreDraft)
                for var orig in originalSubtaskSnapshots {
                    if orig.parentReminderID == source.stableLinkID || orig.parentReminderID == source.id {
                        orig.parentReminderID = restored.stableLinkID
                    }
                    if let reverted = try? await self.store.updateReminder(orig),
                       let idx = self.reminders.firstIndex(where: { $0.id == reverted.id }) {
                        self.reminders[idx] = reverted
                    }
                }
                try await self.store.deleteList(id: createdListID)
                self.lists.removeAll { $0.id == createdListID }
                self.reminders.removeAll { $0.listID == createdListID }
                self.reminders.insert(restored, at: 0)
                self.selectedDestination = previousDestination
                self.selectSingle(id: restored.id)
                self.errorMessage = nil
                self.showToast(UndoToast(message: "已撤销转换为项目「\(finalProjectTitle)」"))
            } catch {
                self.errorMessage = error.localizedDescription
                await self.refresh()
            }
        }
        showToast(UndoToast(message: "已转换为项目「\(finalProjectTitle)」", canUndo: true), preserveCustomUndo: true)
        return createdList
    }

    public func convertSelectedToProject() async {
        let targets = activeSelectedIDs
        guard targets.count == 1, let targetID = targets.first else { return }
        _ = await convertReminderToProject(id: targetID)
    }

    public func setProjectSomeday(listID: String, isSomeday: Bool) async {
        guard let proj = projectList(for: listID), !proj.isArchived, proj.isSomeday != isSomeday else { return }
        guard proj.allowsContentModifications else {
            errorMessage = RemindersStoreError.listNotModifiable.localizedDescription
            return
        }
        let nextTitle = isSomeday
            ? ReminderList.somedayTitle(for: proj.title)
            : ReminderList.activeTitle(for: proj.title)
        if lists.contains(where: { $0.id != proj.id && $0.title.caseInsensitiveCompare(nextTitle) == .orderedSame }) {
            errorMessage = "已存在同名项目列表「\(nextTitle)」。"
            return
        }

        do {
            try await store.renameList(id: proj.id, title: nextTitle, colorHex: proj.colorHex)
            if let idx = lists.firstIndex(where: { $0.id == proj.id }) {
                lists[idx].title = nextTitle
            }
            errorMessage = nil
        } catch {
            let failureMessage = error.localizedDescription
            await refresh()
            errorMessage = failureMessage
            return
        }

        if isSomeday && selectedDestination == .project(proj.id) {
            selectedDestination = .smart(.someday)
        }
        let targetID = proj.id
        let title = proj.displayTitle
        pendingCustomUndo = { [weak self] in
            await self?.setProjectSomeday(listID: targetID, isSomeday: !isSomeday)
        }
        let msg = isSomeday ? "已将项目「\(title)」移到「某天」" : "已将项目「\(title)」移出「某天」"
        showToast(UndoToast(message: msg, canUndo: true), preserveCustomUndo: true)
    }

    private func replaceRelocatedList(oldID: String, with relocated: ReminderList) {
        if let idx = lists.firstIndex(where: { $0.id == oldID }) {
            lists.remove(at: idx)
        }
        lists.append(relocated)
        if oldID != relocated.id {
            for i in reminders.indices where reminders[i].listID == oldID {
                reminders[i].listID = relocated.id
            }
            if selectedDestination == .project(oldID) {
                selectedDestination = .project(relocated.id)
            }
        }
    }

    public func archiveArea(named areaName: String) async {
        guard let group = areaGroup(named: areaName) else { return }
        let directs = group.directLists.filter { !$0.isArchived }
        let projects = group.projectLists.filter { !$0.isArchived }
        let targets = directs + projects
        guard !targets.isEmpty else { return }
        guard targets.allSatisfy(\.allowsContentModifications) else {
            errorMessage = RemindersStoreError.listNotModifiable.localizedDescription
            return
        }

        let targetIDs = Set(targets.map(\.id))
        var plannedRenames: [(ReminderList, String)] = []
        var plannedTitlesLower: Set<String> = []
        for target in targets {
            let nextTitle = ReminderList.archivedTitle(for: target.title)
            let nextLower = nextTitle.lowercased()
            if lists.contains(where: { !targetIDs.contains($0.id) && $0.title.lowercased() == nextLower })
                || !plannedTitlesLower.insert(nextLower).inserted {
                errorMessage = "已存在同名归档列表「\(nextTitle)」。"
                return
            }
            plannedRenames.append((target, nextTitle))
        }

        var relocatedIDs: [String] = []
        do {
            for (target, nextTitle) in plannedRenames {
                let relocated = try await store.relocateListToBottom(id: target.id, newTitle: nextTitle, colorHex: target.colorHex)
                replaceRelocatedList(oldID: target.id, with: relocated)
                relocatedIDs.append(relocated.id)
            }
            errorMessage = nil
        } catch {
            let failureMessage = error.localizedDescription
            await refresh()
            errorMessage = failureMessage
            return
        }

        switch selectedDestination {
        case .area(let currentName) where currentName.caseInsensitiveCompare(group.name) == .orderedSame:
            selectedDestination = .smart(.today)
        case .project(let listID) where targetIDs.contains(listID) || relocatedIDs.contains(listID):
            selectedDestination = .smart(.today)
        default:
            break
        }
        let targetName = group.name
        let undoIDs = relocatedIDs
        pendingCustomUndo = { [weak self] in
            await self?.unarchiveSpecificLists(ids: undoIDs, toastMessage: "已恢复归档分区「\(targetName)」")
        }
        showToast(UndoToast(message: "已归档分区「\(targetName)」", canUndo: true), preserveCustomUndo: true)
    }

    public func unarchiveArea(named areaName: String) async {
        guard let group = areaGroup(named: areaName) else { return }
        let targets = (group.directLists + group.projectLists).filter(\.isArchived)
        guard !targets.isEmpty else { return }
        guard targets.allSatisfy(\.allowsContentModifications) else {
            errorMessage = RemindersStoreError.listNotModifiable.localizedDescription
            return
        }

        let targetIDs = Set(targets.map(\.id))
        var plannedRenames: [(ReminderList, String)] = []
        var plannedTitlesLower: Set<String> = []
        for target in targets {
            let nextTitle = ReminderList.unarchivedTitle(for: target.title)
            let nextLower = nextTitle.lowercased()
            if lists.contains(where: { !targetIDs.contains($0.id) && $0.title.lowercased() == nextLower })
                || !plannedTitlesLower.insert(nextLower).inserted {
                errorMessage = "已存在同名列表「\(nextTitle)」。"
                return
            }
            plannedRenames.append((target, nextTitle))
        }

        do {
            for (target, nextTitle) in plannedRenames {
                try await store.renameList(id: target.id, title: nextTitle, colorHex: target.colorHex)
                if let idx = lists.firstIndex(where: { $0.id == target.id }) {
                    lists[idx].title = nextTitle
                }
            }
            errorMessage = nil
            showToast(UndoToast(message: "已取消归档分区「\(group.name)」"))
        } catch {
            let failureMessage = error.localizedDescription
            await refresh()
            errorMessage = failureMessage
        }
    }

    public func archiveProject(listID: String) async {
        guard let proj = projectList(for: listID), !proj.isArchived else { return }
        guard proj.allowsContentModifications else {
            errorMessage = RemindersStoreError.listNotModifiable.localizedDescription
            return
        }
        let nextTitle = ReminderList.archivedTitle(for: proj.title)
        if lists.contains(where: { $0.id != proj.id && $0.title.caseInsensitiveCompare(nextTitle) == .orderedSame }) {
            errorMessage = "已存在同名归档项目「\(nextTitle)」。"
            return
        }

        let relocated: ReminderList
        do {
            relocated = try await store.relocateListToBottom(id: proj.id, newTitle: nextTitle, colorHex: proj.colorHex)
            replaceRelocatedList(oldID: proj.id, with: relocated)
            errorMessage = nil
        } catch {
            let failureMessage = error.localizedDescription
            await refresh()
            errorMessage = failureMessage
            return
        }

        if selectedDestination == .project(proj.id) || selectedDestination == .project(relocated.id) {
            selectedDestination = (proj.hasArea && !isAreaArchived(proj.areaName)) ? .area(proj.areaName) : .smart(.today)
        }
        let targetID = relocated.id
        let title = proj.displayTitle
        pendingCustomUndo = { [weak self] in
            await self?.unarchiveSpecificLists(ids: [targetID], toastMessage: "已恢复归档项目「\(title)」")
        }
        showToast(UndoToast(message: "已归档项目「\(title)」", canUndo: true), preserveCustomUndo: true)
    }

    public func relocateAllArchivedListsToBottom() async {
        let archived = lists.filter { $0.isArchived && $0.allowsContentModifications }
            .sorted { lhs, rhs in
                if lhs.areaName != rhs.areaName {
                    return lhs.areaName.localizedStandardCompare(rhs.areaName) == .orderedAscending
                }
                if lhs.isProjectList != rhs.isProjectList {
                    return !lhs.isProjectList
                }
                return lhs.displayTitle.localizedStandardCompare(rhs.displayTitle) == .orderedAscending
            }
        guard !archived.isEmpty else { return }

        var movedCount = 0
        do {
            for target in archived {
                let relocated = try await store.relocateListToBottom(id: target.id, newTitle: target.title, colorHex: target.colorHex)
                replaceRelocatedList(oldID: target.id, with: relocated)
                movedCount += 1
            }
            errorMessage = nil
            showToast(UndoToast(message: "已将 \(movedCount) 个归档列表移至提醒事项最下方"))
        } catch {
            let failureMessage = error.localizedDescription
            await refresh()
            errorMessage = failureMessage
        }
    }

    public func unarchiveProject(listID: String) async {
        guard let proj = projectList(for: listID), proj.isArchived else { return }
        guard proj.allowsContentModifications else {
            errorMessage = RemindersStoreError.listNotModifiable.localizedDescription
            return
        }

        var targets: [ReminderList] = [proj]
        if proj.hasArea, let parentGroup = areaGroup(named: proj.areaName) {
            let hasActiveDirect = parentGroup.directLists.contains { !$0.isArchived }
            if !hasActiveDirect {
                for archivedDirect in parentGroup.directLists where archivedDirect.isArchived && archivedDirect.allowsContentModifications {
                    let nextDirect = ReminderList.unarchivedTitle(for: archivedDirect.title)
                    if !lists.contains(where: { $0.id != archivedDirect.id && $0.title.caseInsensitiveCompare(nextDirect) == .orderedSame }) {
                        targets.append(archivedDirect)
                    }
                }
            }
        }

        let targetIDs = Set(targets.map(\.id))
        for target in targets {
            let nextTitle = ReminderList.unarchivedTitle(for: target.title)
            if lists.contains(where: { !targetIDs.contains($0.id) && $0.title.caseInsensitiveCompare(nextTitle) == .orderedSame }) {
                errorMessage = "已存在同名列表「\(nextTitle)」。"
                return
            }
        }

        do {
            for target in targets {
                let nextTitle = ReminderList.unarchivedTitle(for: target.title)
                try await store.renameList(id: target.id, title: nextTitle, colorHex: target.colorHex)
                if let idx = lists.firstIndex(where: { $0.id == target.id }) {
                    lists[idx].title = nextTitle
                }
            }
            errorMessage = nil
            showToast(UndoToast(message: "已取消归档项目「\(proj.displayTitle)」"))
        } catch {
            let failureMessage = error.localizedDescription
            await refresh()
            errorMessage = failureMessage
        }
    }

    private func unarchiveSpecificLists(ids: [String], toastMessage: String) async {
        let targets = ids.compactMap { list(for: $0) }.filter { $0.isArchived && $0.allowsContentModifications }
        guard !targets.isEmpty else { return }
        let targetIDs = Set(targets.map(\.id))
        for target in targets {
            let nextTitle = ReminderList.unarchivedTitle(for: target.title)
            if lists.contains(where: { !targetIDs.contains($0.id) && $0.title.caseInsensitiveCompare(nextTitle) == .orderedSame }) {
                errorMessage = "已存在同名列表「\(nextTitle)」。"
                return
            }
        }
        do {
            for target in targets {
                let nextTitle = ReminderList.unarchivedTitle(for: target.title)
                try await store.renameList(id: target.id, title: nextTitle, colorHex: target.colorHex)
                if let idx = lists.firstIndex(where: { $0.id == target.id }) {
                    lists[idx].title = nextTitle
                }
            }
            errorMessage = nil
            showToast(UndoToast(message: toastMessage))
        } catch {
            let failureMessage = error.localizedDescription
            await refresh()
            errorMessage = failureMessage
        }
    }

    public func importThings3Snapshot(
        _ snapshot: Things3Snapshot,
        options: Things3ImportOptions = Things3ImportOptions(),
        onProgress: (@Sendable (Things3ImportProgress) -> Void)? = nil
    ) async throws -> Things3ImportReport {
        let report = try await Things3Importer.importSnapshot(
            snapshot,
            into: store,
            options: options,
            onProgress: onProgress
        )
        await refresh()
        if report.createdTasks > 0 || report.createdLists > 0 {
            showToast(UndoToast(message: "已从 Things 3 复制 \(report.createdTasks) 项待办、新建 \(report.createdLists) 个列表"))
        } else if report.skippedDuplicates > 0 {
            showToast(UndoToast(message: "没有新增任务，已跳过 \(report.skippedDuplicates) 项重复待办"))
        }
        return report
    }

    public func mergeProject(sourceListID: String, intoTargetListID targetListID: String) async {
        guard sourceListID != targetListID,
              let source = projectList(for: sourceListID),
              let target = projectList(for: targetListID) else { return }

        guard source.allowsContentModifications && target.allowsContentModifications else {
            errorMessage = RemindersStoreError.listNotModifiable.localizedDescription
            return
        }

        let sourceItems = reminders.filter { $0.listID == sourceListID }
        for item in sourceItems {
            var updated = item
            updated.listID = targetListID
            updated.setAnytimeTag(false)
            do {
                let saved = try await store.updateReminder(updated)
                if let idx = reminders.firstIndex(where: { $0.id == item.id }) {
                    reminders[idx] = saved
                }
            } catch {
                let failureMessage = "合并失败，已中止且未删除原项目：\(error.localizedDescription)"
                await refresh()
                errorMessage = failureMessage
                return
            }
        }

        do {
            try await store.deleteList(id: sourceListID)
            lists.removeAll { $0.id == sourceListID }
            if selectedDestination == .project(sourceListID) {
                selectedDestination = .project(targetListID)
            }
            errorMessage = nil
            showToast(UndoToast(message: "已将「\(source.displayTitle)」合并到「\(target.displayTitle)」"))
        } catch {
            let failureMessage = error.localizedDescription
            await refresh()
            errorMessage = failureMessage
        }
    }

    public func confirmPendingMerge() async {
        guard let request = pendingMergeRequest else { return }
        pendingMergeRequest = nil
        await mergeProject(sourceListID: request.sourceListID, intoTargetListID: request.targetListID)
    }

    public func cancelPendingMerge() {
        pendingMergeRequest = nil
    }

    // MARK: - Tag Mutations

    public func ensureTagOnSelected(_ tag: String) async {
        guard let cleaned = NotesCodec.normalizeTags([tag]).first else { return }
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        var snapshots: [UndoSnapshot] = []
        for id in targets {
            guard var item = reminder(for: id) else { continue }
            guard !item.tags.contains(where: { $0.caseInsensitiveCompare(cleaned) == .orderedSame }) else {
                continue
            }
            let previous = item
            item.tags.append(cleaned)
            if await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
            }
        }
        if !snapshots.isEmpty {
            let msg = "已添加标签 #\(cleaned)"
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func toggleTagOnSelected(_ tag: String) async {
        guard let cleaned = NotesCodec.normalizeTags([tag]).first else { return }
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return }
        let items = targets.compactMap { reminder(for: $0) }
        guard !items.isEmpty else { return }
        let allHaveTag = items.allSatisfy { item in
            item.tags.contains { $0.caseInsensitiveCompare(cleaned) == .orderedSame }
        }
        var snapshots: [UndoSnapshot] = []
        for var item in items {
            let previous = item
            if allHaveTag {
                item.tags.removeAll { $0.caseInsensitiveCompare(cleaned) == .orderedSame }
                item.notesBody = NotesCodec.removingTag(cleaned, fromBody: item.notesBody)
            } else if !item.tags.contains(where: { $0.caseInsensitiveCompare(cleaned) == .orderedSame }) {
                item.tags.append(cleaned)
            }
            if item != previous, await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: item.id) ?? item))
            }
        }
        if !snapshots.isEmpty {
            let msg = allHaveTag ? "已移除标签 #\(cleaned)" : "已添加标签 #\(cleaned)"
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func renameTagGlobally(from oldTag: String, to newTag: String) async {
        let cleaned = NotesCodec.normalizeTags([newTag]).first ?? ""
        guard !cleaned.isEmpty, oldTag.caseInsensitiveCompare(cleaned) != .orderedSame else { return }
        let affected = reminders.filter { item in
            item.tags.contains { $0.caseInsensitiveCompare(oldTag) == .orderedSame }
                || NotesCodec.renamingTag(oldTag, to: cleaned, inBody: item.notesBody) != item.notesBody
        }
        var snapshots: [UndoSnapshot] = []
        for var item in affected {
            let previous = item
            item.tags = item.tags.map {
                $0.caseInsensitiveCompare(oldTag) == .orderedSame ? cleaned : $0
            }
            item.tags = NotesCodec.normalizeTags(item.tags)
            item.notesBody = NotesCodec.renamingTag(oldTag, to: cleaned, inBody: item.notesBody)
            if await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: item.id) ?? item))
            }
        }
        if !snapshots.isEmpty {
            let msg = "已将标签 #\(oldTag) 重命名为 #\(cleaned)"
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
        if let current = selectedTagFilter, current.caseInsensitiveCompare(oldTag) == .orderedSame {
            selectedTagFilter = cleaned
        }
    }

    public func deleteTagGlobally(_ tag: String) async {
        let affected = reminders.filter { item in
            item.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
                || NotesCodec.removingTag(tag, fromBody: item.notesBody) != item.notesBody
        }
        var snapshots: [UndoSnapshot] = []
        for var item in affected {
            let previous = item
            item.tags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
            item.notesBody = NotesCodec.removingTag(tag, fromBody: item.notesBody)
            if await saveItemResult(item) {
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: item.id) ?? item))
            }
        }
        if !snapshots.isEmpty {
            let msg = "已删除标签 #\(tag)"
            recordUndo(description: msg, snapshots: snapshots)
            showToast(UndoToast(message: msg, canUndo: true))
        }
        if let current = selectedTagFilter, current.caseInsensitiveCompare(tag) == .orderedSame {
            selectedTagFilter = nil
        }
    }

    // MARK: - Copy / Move / Clipboard

    public func copySelectedSummary() -> String? {
        let targets = activeSelectedIDs
        guard !targets.isEmpty else { return nil }
        copiedReminderIDs = targets
        let lines = targets.compactMap { reminder(for: $0)?.title }.filter { !$0.isEmpty }
        guard !lines.isEmpty else { return nil }
        showToast(UndoToast(message: "已复制 \(lines.count) 项（可用 ⌥⌘V 移动到当前列表）"))
        return lines.joined(separator: "\n")
    }

    public func moveCopiedHere(now: Date = Date(), calendar: Calendar = .current) async {
        let targets = copiedReminderIDs.filter { reminder(for: $0) != nil }
        guard !targets.isEmpty else { return }
        var snapshots: [UndoSnapshot] = []

        switch selectedDestination {
        case .area(let areaName):
            guard let direct = await ensureDirectList(forArea: areaName) else { return }
            for id in targets {
                guard var item = reminder(for: id) else { continue }
                let previous = item
                item.listID = direct.id
                item.setAnytimeTag(false)
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                }
            }
            if !snapshots.isEmpty {
                let msg = "已移动 \(snapshots.count) 项到「\(areaName)」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }

        case .project(let listID):
            guard let proj = list(for: listID) else { return }
            for id in targets {
                guard var item = reminder(for: id) else { continue }
                let previous = item
                item.listID = proj.id
                item.setAnytimeTag(false)
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                }
            }
            if !snapshots.isEmpty {
                let msg = "已移动 \(snapshots.count) 项到项目「\(proj.displayTitle)」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }

        case .smart(.today):
            let today = calendar.startOfDay(for: now)
            for id in targets {
                guard var item = reminder(for: id) else { continue }
                let previous = item
                item.dueDate = today
                item.hasDueTime = false
                item.startDate = nil
                item.setEveningTag(false)
                item.setSomeday(false)
                item.setAnytimeTag(false)
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                }
            }
            if !snapshots.isEmpty {
                let msg = "已移动 \(snapshots.count) 项到「今天」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }

        case .smart(.someday):
            for id in targets {
                guard var item = reminder(for: id) else { continue }
                let previous = item
                item.dueDate = nil
                item.hasDueTime = false
                item.startDate = nil
                item.recurrenceRule = nil
                item.setEveningTag(false)
                item.setAnytimeTag(false)
                item.setSomeday(true)
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                }
            }
            if !snapshots.isEmpty {
                let msg = "已移动 \(snapshots.count) 项到「某天」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }

        case .smart(.anytime):
            let pool = inboxListIDs
            for id in targets {
                guard var item = reminder(for: id) else { continue }
                let previous = item
                item.dueDate = nil
                item.hasDueTime = false
                item.startDate = nil
                item.recurrenceRule = nil
                item.setEveningTag(false)
                item.setSomeday(false)
                item.setAnytimeTag(pool.contains(item.listID))
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                }
            }
            if !snapshots.isEmpty {
                let msg = "已移动 \(snapshots.count) 项到「随时」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }

        case .smart(.inbox):
            guard let targetID = primaryInboxList?.id else { return }
            for id in targets {
                guard var item = reminder(for: id) else { continue }
                let previous = item
                item.listID = targetID
                item.dueDate = nil
                item.hasDueTime = false
                item.startDate = nil
                item.recurrenceRule = nil
                item.setEveningTag(false)
                item.setSomeday(false)
                item.setAnytimeTag(false)
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                }
            }
            if !snapshots.isEmpty {
                let msg = "已移动 \(snapshots.count) 项到「收件箱」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }

        case .smart(.upcoming):
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            for id in targets {
                guard var item = reminder(for: id) else { continue }
                let previous = item
                item.dueDate = tomorrow
                item.hasDueTime = false
                item.startDate = nil
                item.setEveningTag(false)
                item.setSomeday(false)
                item.setAnytimeTag(false)
                if await saveItemResult(item) {
                    snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
                }
            }
            if !snapshots.isEmpty {
                let msg = "已移动 \(snapshots.count) 项到「计划」"
                recordUndo(description: msg, snapshots: snapshots)
                showToast(UndoToast(message: msg, canUndo: true))
            }

        case .smart(.calendar):
            await rescheduleTasks(ids: targets, toDay: calendarSelectedDate, calendar: calendar)

        case .smart(.matrix), .smart(.logbook):
            return
        }
        copiedReminderIDs = []
    }

    public func createTasksFromClipboardText(_ rawText: String, now: Date = Date(), calendar: Calendar = .current) async {
        guard authState == .fullAccess else { return }
        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return }

        var targetListID = primaryInboxList?.id
        var dueDate: Date?
        var tags: [String] = []
        switch selectedDestination {
        case .smart(.today):
            dueDate = calendar.startOfDay(for: now)
        case .smart(.upcoming):
            dueDate = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        case .smart(.calendar):
            dueDate = calendar.startOfDay(for: calendarSelectedDate)
        case .smart(.anytime):
            tags = ["anytime"]
        case .smart(.someday):
            tags = ["someday"]
        case .smart(.logbook):
            selectedDestination = .smart(.today)
            dueDate = calendar.startOfDay(for: now)
        case .area(let areaName):
            targetListID = await ensureDirectList(forArea: areaName)?.id
        case .project(let listID):
            targetListID = listID
        case .smart(.inbox), .smart(.matrix):
            break
        }
        if let filter = selectedTagFilter, !tags.contains(where: { $0.caseInsensitiveCompare(filter) == .orderedSame }) {
            tags.append(filter)
        }

        var createdItems: [ReminderItem] = []
        for line in lines {
            let cleaned = line.replacingOccurrences(of: #"^[-*•]\s*(\[[ xX]\]\s*)?"#, with: "", options: .regularExpression)
            let title = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            var draft = ReminderDraft(title: title, listID: targetListID, tags: tags, dueDate: dueDate)
            draft.recognizeSchedule(now: now, calendar: calendar)
            do {
                let created = try await store.createReminder(draft)
                reminders.insert(created, at: 0)
                createdItems.append(created)
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        if !createdItems.isEmpty {
            let createdIDs = createdItems.map(\.id)
            isUpdatingSelectionSet = true
            selectedReminderIDs = Set(createdIDs)
            selectedReminderID = createdIDs.first
            selectionAnchorID = createdIDs.first
            isUpdatingSelectionSet = false
            let msg = "已从剪贴板创建 \(createdItems.count) 项待办"
            recordUndo(description: msg, snapshots: createdItems.map { UndoSnapshot(previous: nil, after: $0) })
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    // MARK: - Mutations

    public func createNewTaskInCurrentContext() async {
        guard authState == .fullAccess else { return }
        let cal = Calendar.current
        let now = Date()
        var targetListID = primaryInboxList?.id
        var dueDate: Date?
        var tags: [String] = []

        switch selectedDestination {
        case .smart(.matrix):
            isQuickEntryPresented = true
            return
        case .smart(.inbox):
            break
        case .smart(.today):
            dueDate = cal.startOfDay(for: now)
        case .smart(.upcoming):
            dueDate = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))
        case .smart(.calendar):
            dueDate = cal.startOfDay(for: calendarSelectedDate)
        case .smart(.anytime):
            tags = ["anytime"]
        case .smart(.someday):
            tags = ["someday"]
        case .smart(.logbook):
            selectedDestination = .smart(.today)
            dueDate = cal.startOfDay(for: now)
        case .area(let areaName):
            targetListID = await ensureDirectList(forArea: areaName)?.id
        case .project(let listID):
            targetListID = listID
        }

        if let filter = selectedTagFilter, !tags.contains(where: { $0.caseInsensitiveCompare(filter) == .orderedSame }) {
            tags.append(filter)
        }

        let draft = ReminderDraft(
            title: "新待办事项",
            listID: targetListID,
            tags: tags,
            dueDate: dueDate
        )

        do {
            let created = try await store.createReminder(draft)
            reminders.insert(created, at: 0)
            selectedReminderID = created.id
            newEntryID = created.id
            expandedReminderID = created.id
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func createTaskFromQuickEntry(_ draft: ReminderDraft, targetAreaName: String? = nil) async {
        guard authState == .fullAccess else { return }
        var resolvedDraft = draft
        if let targetAreaName {
            resolvedDraft.listID = await ensureDirectList(forArea: targetAreaName)?.id
        }
        do {
            let created = try await store.createReminder(resolvedDraft)
            reminders.insert(created, at: 0)
            selectedReminderID = created.id
            errorMessage = nil
            let listLabel = list(for: created.listID)?.qualifiedDisplayTitle ?? "提醒事项"
            let msg = "已添加到「\(listLabel)」"
            recordUndo(description: msg, snapshots: [UndoSnapshot(previous: nil, after: created)])
            showToast(UndoToast(message: msg, canUndo: true))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func toggleComplete(id: String) async {
        guard let snap = await toggleCompleteInternal(id: id), let saved = snap.after else { return }
        let message: String
        if saved.isCompleted && snap.previous?.isRecurring == true {
            message = "已完成「\(saved.title)」，已自动生成下次重复"
        } else {
            message = saved.isCompleted ? "已完成「\(saved.title)」" : "已重新打开「\(saved.title)」"
        }
        recordUndo(description: message, snapshots: [snap])
        showToast(UndoToast(message: message, undoItemID: id, previousItemState: snap.previous, canUndo: true))
    }

    private func toggleCompleteInternal(id: String) async -> UndoSnapshot? {
        guard let index = reminders.firstIndex(where: { $0.id == id }) else { return nil }
        let previous = reminders[index]
        var updated = previous
        updated.isCompleted.toggle()
        if updated.isCompleted {
            updated.completionDate = Date()
        } else {
            updated.completionDate = nil
            updated.setCanceled(false)
        }

        reminders[index] = updated
        if expandedReminderID == id && updated.isCompleted {
            expandedReminderID = nil
        }

        do {
            let saved = try await store.updateReminder(updated)
            if let currentIndex = reminders.firstIndex(where: { $0.id == id }) {
                reminders[currentIndex] = saved
            }
            errorMessage = nil
            return UndoSnapshot(previous: previous, after: saved)
        } catch {
            if let currentIndex = reminders.firstIndex(where: { $0.id == id }) {
                reminders[currentIndex] = previous
            }
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func saveItem(_ item: ReminderItem) async {
        _ = await saveItemResult(item)
    }

    @discardableResult
    private func saveItemResult(_ item: ReminderItem) async -> Bool {
        guard let index = reminders.firstIndex(where: { $0.id == item.id }) else { return false }
        let previous = reminders[index]
        reminders[index] = item

        do {
            let saved = try await store.updateReminder(item)
            if let currentIndex = reminders.firstIndex(where: { $0.id == item.id }) {
                reminders[currentIndex] = saved
            }
            errorMessage = nil
            return true
        } catch {
            if let currentIndex = reminders.firstIndex(where: { $0.id == item.id }) {
                reminders[currentIndex] = previous
            }
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func scheduleItem(
        id: String,
        dueDate: Date?,
        hasDueTime: Bool,
        isEvening: Bool,
        isSomeday: Bool,
        recurrence: RecurrenceFrequency = .none,
        recurrenceRule: RecurrenceRule? = nil,
        deadlineDate: Date? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async {
        let candidateRule = recurrenceRule.flatMap { $0.isEffectivelyNone ? nil : $0 }
            ?? (recurrence == .none ? nil : RecurrenceRule(frequency: recurrence, calendar: calendar))
        await scheduleItems(
            ids: [id],
            dueDate: dueDate,
            hasDueTime: hasDueTime,
            isEvening: isEvening,
            isSomeday: isSomeday,
            recurrenceRule: candidateRule,
            deadlineDate: deadlineDate,
            now: now,
            calendar: calendar
        )
    }

    public func scheduleItems(
        ids: [String],
        dueDate: Date?,
        hasDueTime: Bool,
        isEvening: Bool,
        isSomeday: Bool,
        recurrenceRule: RecurrenceRule?,
        deadlineDate: Date? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async {
        guard !ids.isEmpty else { return }
        let normalizedRule = recurrenceRule.flatMap { $0.isEffectivelyNone ? nil : $0 }
        let effectiveDue: Date?
        let effectiveHasTime: Bool
        let effectiveEvening: Bool
        let effectiveRule: RecurrenceRule?

        if isSomeday {
            effectiveDue = nil
            effectiveHasTime = false
            effectiveEvening = false
            effectiveRule = nil
        } else if normalizedRule != nil && dueDate == nil {
            effectiveDue = calendar.startOfDay(for: now)
            effectiveHasTime = false
            effectiveEvening = isEvening
            effectiveRule = normalizedRule
        } else if dueDate == nil {
            effectiveDue = nil
            effectiveHasTime = false
            effectiveEvening = false
            effectiveRule = nil
        } else {
            effectiveDue = dueDate
            effectiveHasTime = hasDueTime
            effectiveEvening = isEvening
            effectiveRule = normalizedRule
        }

        var snapshots: [UndoSnapshot] = []
        var lastTitle = ""
        for id in ids {
            guard var item = reminder(for: id) else { continue }
            let previous = item
            item.dueDate = effectiveDue
            item.hasDueTime = effectiveHasTime
            item.startDate = nil
            item.setEveningTag(effectiveEvening)
            item.setSomeday(isSomeday)
            if effectiveDue != nil || isSomeday || effectiveEvening {
                item.setAnytimeTag(false)
            }
            item.recurrenceRule = effectiveRule
            item.deadlineDate = deadlineDate
            if await saveItemResult(item) {
                lastTitle = item.title
                snapshots.append(UndoSnapshot(previous: previous, after: reminder(for: id) ?? item))
            }
        }
        guard !snapshots.isEmpty else { return }
        let description = snapshots.count == 1
            ? "更新「\(lastTitle)」时间安排"
            : "更新 \(snapshots.count) 项时间安排"
        recordUndo(description: description, snapshots: snapshots)
    }

    public func moveItem(id: String, toListID: String) async {
        guard var item = reminder(for: id), item.listID != toListID else { return }
        let previous = item
        let targetName = list(for: toListID)?.qualifiedDisplayTitle ?? "目标列表"
        let isTargetCategorized = !inboxListIDs.contains(toListID)
        item.listID = toListID
        if isTargetCategorized {
            item.setAnytimeTag(false)
        }
        if await saveItemResult(item) {
            var snapshots = [UndoSnapshot(previous: previous, after: reminder(for: id) ?? item)]
            await moveDescendants(
                of: id,
                toListID: toListID,
                excluding: [id],
                clearAnytimeIfCategorized: isTargetCategorized,
                snapshots: &snapshots
            )
            let msg = "已移动到「\(targetName)」"
            recordUndo(
                description: msg,
                snapshots: snapshots
            )
            showToast(UndoToast(message: msg, canUndo: true))
        }
    }

    public func deleteItem(id: String) async {
        var snapshots: [UndoSnapshot] = []
        await detachDirectChildren(of: [id], snapshots: &snapshots)
        guard let snap = await deleteItemInternal(id: id), let removed = snap.previous else { return }
        snapshots.append(snap)
        let msg = "已删除「\(removed.title)」"
        recordUndo(description: msg, snapshots: snapshots)
        showToast(UndoToast(message: msg, undoItemID: id, previousItemState: removed, wasDeleted: true, canUndo: true))
    }

    private func deleteItemInternal(id: String) async -> UndoSnapshot? {
        guard let index = reminders.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = reminders.remove(at: index)
        if selectedReminderID == id {
            selectedReminderID = nil
        }
        selectedReminderIDs.remove(id)
        if expandedReminderID == id {
            expandedReminderID = nil
        }

        do {
            try await store.deleteReminder(id: id)
            errorMessage = nil
            return UndoSnapshot(previous: removed, after: nil)
        } catch {
            reminders.insert(removed, at: min(index, reminders.count))
            errorMessage = error.localizedDescription
            return nil
        }
    }

    // MARK: - Undo / Redo Stack

    private func recordUndo(description: String, snapshots: [UndoSnapshot]) {
        guard !snapshots.isEmpty else { return }
        pendingCustomUndo = nil
        undoStack.append(UndoEntry(description: description, snapshots: snapshots))
        if undoStack.count > Self.maxUndoStackSize {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    public func undo() async {
        guard let entry = undoStack.popLast() else { return }
        let inverseSnapshots = await applySnapshots(entry.snapshots, forward: false)
        if !inverseSnapshots.isEmpty {
            redoStack.append(UndoEntry(description: entry.description, snapshots: inverseSnapshots))
            showToast(UndoToast(message: "已撤销：\(entry.description)", canUndo: false))
        }
    }

    public func redo() async {
        guard let entry = redoStack.popLast() else { return }
        let inverseSnapshots = await applySnapshots(entry.snapshots, forward: true)
        if !inverseSnapshots.isEmpty {
            undoStack.append(UndoEntry(description: entry.description, snapshots: inverseSnapshots))
            showToast(UndoToast(message: "已重做：\(entry.description)", canUndo: true))
        }
    }

    private func applySnapshots(_ snapshots: [UndoSnapshot], forward: Bool) async -> [UndoSnapshot] {
        var inverse: [UndoSnapshot] = []
        let ordered = forward ? snapshots : snapshots.reversed()

        for snap in ordered {
            let fromState = forward ? snap.previous : snap.after
            let toState = forward ? snap.after : snap.previous

            switch (fromState, toState) {
            case let (existing?, target?):
                if await saveItemResult(target) {
                    let saved = reminder(for: target.id) ?? target
                    inverse.append(UndoSnapshot(previous: forward ? existing : saved, after: forward ? saved : existing))
                }
            case let (nil, target?):
                // Recreate deleted reminder (or re-create for redo of create).
                let draft = ReminderDraft(
                    title: target.title,
                    listID: target.listID,
                    notesBody: target.notesBody,
                    checklist: target.checklist,
                    tags: target.tags,
                    dueDate: target.dueDate,
                    hasDueTime: target.hasDueTime,
                    startDate: target.startDate,
                    deadlineDate: target.deadlineDate,
                    priority: target.priority,
                    recurrenceRule: target.recurrenceRule,
                    url: target.url,
                    parentReminderID: target.parentReminderID
                )
                do {
                    var created = try await store.createReminder(draft)
                    if target.isCompleted {
                        created.isCompleted = true
                        created.completionDate = target.completionDate ?? Date()
                        created = try await store.updateReminder(created)
                    }
                    reminders.insert(created, at: 0)
                    errorMessage = nil
                    inverse.append(UndoSnapshot(previous: forward ? nil : created, after: forward ? created : nil))
                } catch {
                    errorMessage = error.localizedDescription
                }
            case let (existing?, nil):
                // Delete item created by the action (or re-delete for redo of delete).
                if let index = reminders.firstIndex(where: { $0.id == existing.id }) {
                    let removed = reminders.remove(at: index)
                    if selectedReminderID == existing.id { selectedReminderID = nil }
                    selectedReminderIDs.remove(existing.id)
                    if expandedReminderID == existing.id { expandedReminderID = nil }
                    do {
                        try await store.deleteReminder(id: existing.id)
                        errorMessage = nil
                        inverse.append(UndoSnapshot(previous: forward ? removed : nil, after: forward ? nil : removed))
                    } catch {
                        reminders.insert(removed, at: min(index, reminders.count))
                        errorMessage = error.localizedDescription
                    }
                }
            case (nil, nil):
                break
            }
        }
        return forward ? inverse : inverse.reversed()
    }

    public func undoToastAction() async {
        guard let currentToast = toast else { return }
        toast = nil
        toastDismissTask?.cancel()

        if let customUndo = pendingCustomUndo {
            pendingCustomUndo = nil
            await customUndo()
            return
        }

        if canUndo {
            await undo()
            return
        }

        guard let previous = currentToast.previousItemState else { return }
        if currentToast.wasDeleted {
            let draft = ReminderDraft(
                title: previous.title,
                listID: previous.listID,
                notesBody: previous.notesBody,
                checklist: previous.checklist,
                tags: previous.tags,
                dueDate: previous.dueDate,
                hasDueTime: previous.hasDueTime,
                startDate: previous.startDate,
                deadlineDate: previous.deadlineDate,
                priority: previous.priority,
                recurrenceRule: previous.recurrenceRule,
                url: previous.url
            )
            await createTaskFromQuickEntry(draft)
        } else {
            await saveItem(previous)
        }
    }

    public func createList(title: String, colorHex: String) async {
        await createArea(name: title, colorHex: colorHex)
    }

    public func renameList(id: String, title: String, colorHex: String) async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try await store.renameList(id: id, title: trimmed, colorHex: colorHex)
            if let index = lists.firstIndex(where: { $0.id == id }) {
                lists[index].title = trimmed
                lists[index].colorHex = colorHex
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteList(id: String) async {
        do {
            try await store.deleteList(id: id)
            lists.removeAll { $0.id == id }
            reminders.removeAll { $0.listID == id }
            if selectedDestination == .project(id) {
                selectedDestination = .smart(.today)
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func showToast(_ newToast: UndoToast, preserveCustomUndo: Bool = false) {
        if !preserveCustomUndo {
            pendingCustomUndo = nil
        }
        toastDismissTask?.cancel()
        toast = newToast
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            if self?.toast?.id == newToast.id {
                self?.toast = nil
                self?.pendingCustomUndo = nil
            }
        }
    }

    // MARK: - Sorting & Date Helpers

    private static func alignedDate(on dayStart: Date, preservingTimeFrom item: ReminderItem, calendar: Calendar) -> Date {
        guard item.hasDueTime, let existing = item.effectiveScheduleDate else {
            return dayStart
        }
        var comps = calendar.dateComponents([.year, .month, .day], from: dayStart)
        let timeComps = calendar.dateComponents([.hour, .minute], from: existing)
        comps.hour = timeComps.hour
        comps.minute = timeComps.minute
        return calendar.date(from: comps) ?? dayStart
    }

    private static func defaultSort(_ lhs: ReminderItem, _ rhs: ReminderItem) -> Bool {
        if lhs.priority != rhs.priority {
            let lRank = priorityRank(lhs.priority)
            let rRank = priorityRank(rhs.priority)
            if lRank != rRank { return lRank < rRank }
        }
        return (lhs.creationDate ?? .distantPast) > (rhs.creationDate ?? .distantPast)
    }

    private static func todaySort(_ lhs: ReminderItem, _ rhs: ReminderItem, now: Date, calendar: Calendar) -> Bool {
        let lOverdue = lhs.isOverdue(now: now, calendar: calendar)
        let rOverdue = rhs.isOverdue(now: now, calendar: calendar)
        if lOverdue != rOverdue {
            return lOverdue
        }
        if lhs.hasDueTime != rhs.hasDueTime {
            return lhs.hasDueTime
        }
        if let lDue = lhs.effectiveScheduleDate, let rDue = rhs.effectiveScheduleDate, lDue != rDue {
            return lDue < rDue
        }
        return defaultSort(lhs, rhs)
    }

    private static func chronologicalSort(_ lhs: ReminderItem, _ rhs: ReminderItem) -> Bool {
        if let lDue = lhs.effectiveScheduleDate, let rDue = rhs.effectiveScheduleDate, lDue != rDue {
            return lDue < rDue
        }
        if lhs.hasDueTime != rhs.hasDueTime {
            return lhs.hasDueTime
        }
        return defaultSort(lhs, rhs)
    }

    private static func priorityRank(_ priority: TaskPriority) -> Int {
        switch priority {
        case .high: return 0
        case .medium: return 1
        case .low: return 2
        case .none: return 3
        }
    }
}
