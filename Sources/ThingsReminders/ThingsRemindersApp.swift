import AppKit
import SwiftUI
import ThingsRemindersCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

private struct ActiveAppStateKey: FocusedValueKey {
    typealias Value = AppState
}

extension FocusedValues {
    var activeAppState: AppState? {
        get { self[ActiveAppStateKey.self] }
        set { self[ActiveAppStateKey.self] = newValue }
    }
}

private struct WindowRootView: View {
    @State private var appState: AppState
    private let sharedBridge: SharedAppBridge
    private let windowInstanceID = UUID()

    init(
        sharedStore: EventKitRemindersStore,
        sharedBridge: SharedAppBridge,
        initialDestination: SidebarDestination
    ) {
        self.sharedBridge = sharedBridge
        _appState = State(
            initialValue: AppState(
                store: sharedStore,
                initialDestination: initialDestination,
                bridge: sharedBridge
            )
        )
    }

    var body: some View {
        MainSplitView(state: appState)
            .onAppear {
                sharedBridge.activeWindowIDs.insert(windowInstanceID)
            }
            .onDisappear {
                sharedBridge.activeWindowIDs.remove(windowInstanceID)
            }
    }
}

private struct AppCommands: Commands {
    let sharedBridge: SharedAppBridge
    @FocusedValue(\.activeAppState) private var activeState
    @Environment(\.openWindow) private var openWindow

    private var canRunGlobalShortcuts: Bool {
        activeState?.authState == .fullAccess && !(activeState?.isAnyOverlayOrSheetPresented ?? true)
    }

    private var canActOnSelection: Bool {
        canRunGlobalShortcuts && !(activeState?.activeSelectedIDs.isEmpty ?? true)
    }

    private func openSelectionPopover(in state: AppState, _ configure: @escaping @MainActor (AppState) -> Void) {
        if state.isBottomToolbarVisible {
            configure(state)
        } else {
            state.isBottomToolbarVisible = true
            DispatchQueue.main.async {
                configure(state)
            }
        }
    }

    private var updateMenuItemTitle: String {
        if let release = sharedBridge.updateState.availableRelease {
            return "发现新版本 v\(release.version)…"
        }
        return "检查更新…"
    }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Divider()
            Button(updateMenuItemTitle) {
                sharedBridge.onCheckForUpdates?(true)
            }
        }

        CommandGroup(replacing: .undoRedo) {
            Button("撤销") {
                if NSApp.keyWindow?.firstResponder is NSTextView {
                    NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                } else if canRunGlobalShortcuts, let state = activeState, state.canUndo {
                    Task { await state.undo() }
                }
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(activeState == nil)

            Button("重做") {
                if NSApp.keyWindow?.firstResponder is NSTextView {
                    NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
                } else if canRunGlobalShortcuts, let state = activeState, state.canRedo {
                    Task { await state.redo() }
                }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(activeState == nil)
        }

        CommandGroup(replacing: .newItem) {
            Button("新建待办事项") {
                guard canRunGlobalShortcuts, let state = activeState else { return }
                Task { await state.createNewTaskInCurrentContext() }
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(!canRunGlobalShortcuts)

            Button("快速录入…") {
                if canRunGlobalShortcuts, let state = activeState {
                    state.isQuickEntryPresented = true
                } else if activeState == nil {
                    sharedBridge.onRequestGlobalQuickEntry?()
                }
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(activeState != nil && !canRunGlobalShortcuts)

            Menu("全局快速录入快捷键") {
                Button("打开全局快速录入（\(sharedBridge.globalQuickEntryHotkey.displayShortcut)）") {
                    sharedBridge.onRequestGlobalQuickEntry?()
                }
                Divider()
                ForEach(GlobalQuickEntryHotkey.allCases) { option in
                    Button {
                        sharedBridge.setGlobalQuickEntryHotkey(option)
                    } label: {
                        Text(sharedBridge.globalQuickEntryHotkey == option ? "✓ \(option.menuTitle)" : option.menuTitle)
                    }
                }
                if let err = sharedBridge.globalQuickEntryRegistrationError {
                    Divider()
                    Button(err) {}
                        .disabled(true)
                }
                Divider()
                if let syncErr = sharedBridge.configSyncError {
                    Button("同步快捷键失败：\(syncErr)") {}
                        .disabled(true)
                } else {
                    Button("配置自动保存在 Apple 提醒事项中") {}
                        .disabled(true)
                }
            }

            Button("新建窗口") {
                openWindow(id: "main", value: WindowOpenRequest(destination: activeState?.selectedDestination ?? .smart(.today)))
            }
            .keyboardShortcut("n", modifiers: [.command, .control])

            Divider()

            Button("新建项目…") {
                guard canRunGlobalShortcuts, let state = activeState else { return }
                switch state.selectedDestination {
                case .area(let areaName):
                    state.newProjectAreaName = areaName
                case .project(let listID):
                    let area = state.projectList(for: listID)?.areaName
                    state.newProjectAreaName = (area?.isEmpty == false) ? area : nil
                case .smart:
                    state.newProjectAreaName = nil
                }
                state.isNewProjectSheetPresented = true
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
            .disabled(!canRunGlobalShortcuts)

            Button("新建分区…") {
                guard canRunGlobalShortcuts, let state = activeState else { return }
                state.isNewListSheetPresented = true
            }
            .keyboardShortcut("n", modifiers: [.command, .option, .shift])
            .disabled(!canRunGlobalShortcuts)

            Button("在当前窗口中同步") {
                guard let state = activeState else { return }
                Task { await state.refresh() }
            }
            .keyboardShortcut("r", modifiers: [.command, .option])
            .disabled(activeState == nil)

            Divider()

            Button("从 Things 3 导入…") {
                guard canRunGlobalShortcuts, let state = activeState else { return }
                state.isThings3ImportPresented = true
            }
            .disabled(!canRunGlobalShortcuts)
        }

        CommandMenu("待办") {
            Button("标记完成 / 重新打开") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.toggleCompleteSelected() }
            }
            .keyboardShortcut("k", modifiers: .command)
            .disabled(!canActOnSelection)

            Button("标记取消") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.cancelSelected() }
            }
            .keyboardShortcut("k", modifiers: [.command, .option])
            .disabled(!canActOnSelection)

            Button("复制待办") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.duplicateSelected() }
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(!canActOnSelection)

            Button("转换为项目") {
                guard canActOnSelection, let state = activeState, state.activeSelectedIDs.count == 1 else { return }
                Task { await state.convertSelectedToProject() }
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(!canActOnSelection || activeState?.activeSelectedIDs.count != 1)

            Button("添加子待办…") {
                guard canActOnSelection, let state = activeState else { return }
                state.requestAddSubtaskToSelected()
            }
            .keyboardShortcut("c", modifiers: [.command, .option])
            .disabled(!canActOnSelection)

            Button("移出为独立待办") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.detachSelectedFromParent() }
            }
            .disabled(!canActOnSelection)

            Divider()

            Button("上移排序") {
                guard canActOnSelection, let state = activeState else { return }
                state.moveSelectedOrder(delta: -1)
            }
            .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            .disabled(!canActOnSelection)

            Button("下移排序") {
                guard canActOnSelection, let state = activeState else { return }
                state.moveSelectedOrder(delta: 1)
            }
            .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            .disabled(!canActOnSelection)

            Menu("优先级") {
                Button("高") {
                    guard canActOnSelection, let state = activeState else { return }
                    Task { await state.setPriorityOnSelected(.high) }
                }
                .keyboardShortcut("1", modifiers: .control)
                .disabled(!canActOnSelection)

                Button("中") {
                    guard canActOnSelection, let state = activeState else { return }
                    Task { await state.setPriorityOnSelected(.medium) }
                }
                .keyboardShortcut("2", modifiers: .control)
                .disabled(!canActOnSelection)

                Button("低") {
                    guard canActOnSelection, let state = activeState else { return }
                    Task { await state.setPriorityOnSelected(.low) }
                }
                .keyboardShortcut("3", modifiers: .control)
                .disabled(!canActOnSelection)

                Button("无") {
                    guard canActOnSelection, let state = activeState else { return }
                    Task { await state.setPriorityOnSelected(.none) }
                }
                .keyboardShortcut("0", modifiers: .control)
                .disabled(!canActOnSelection)
            }

            Divider()

            Button("编辑标签…") {
                guard canActOnSelection, let state = activeState else { return }
                openSelectionPopover(in: state) { $0.isTagsPopoverForSelectionPresented = true }
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])
            .disabled(!canActOnSelection)

            Button("移动到列表…") {
                guard canActOnSelection, let state = activeState else { return }
                openSelectionPopover(in: state) { $0.isMovePopoverForSelectionPresented = true }
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .disabled(!canActOnSelection)

            Button("显示所在列表") {
                guard canRunGlobalShortcuts, let state = activeState else { return }
                state.showSelectedInParentList()
            }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(!canRunGlobalShortcuts || activeState?.selectedReminderID == nil)

            Divider()

            // No global key equivalent so Cmd+Delete stays native line-delete inside text editors.
            Button("删除待办事项") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.deleteSelected() }
            }
            .disabled(!canActOnSelection)
        }

        CommandMenu("时间") {
            Button("安排时间…") {
                guard canActOnSelection, let state = activeState else { return }
                openSelectionPopover(in: state) {
                    $0.focusDeadlineInWhenPopover = false
                    $0.focusRecurrenceInWhenPopover = false
                    $0.isWhenPopoverForSelectionPresented = true
                }
            }
            .keyboardShortcut("s", modifiers: .command)
            .disabled(!canActOnSelection)

            Button("截止日期…") {
                guard canActOnSelection, let state = activeState else { return }
                openSelectionPopover(in: state) {
                    $0.focusRecurrenceInWhenPopover = false
                    $0.focusDeadlineInWhenPopover = true
                    $0.isWhenPopoverForSelectionPresented = true
                }
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            .disabled(!canActOnSelection)

            Divider()

            Button("今天") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.scheduleSelectedToday() }
            }
            .keyboardShortcut("t", modifiers: .command)
            .disabled(!canActOnSelection)

            Button("今晚") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.scheduleSelectedEvening() }
            }
            .keyboardShortcut("e", modifiers: .command)
            .disabled(!canActOnSelection)

            Button("随时") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.scheduleSelectedAnytime() }
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!canActOnSelection)

            Button("某天") {
                guard canActOnSelection, let state = activeState else { return }
                Task { await state.scheduleSelectedSomeday() }
            }
            .keyboardShortcut("o", modifiers: .command)
            .disabled(!canActOnSelection)

            Divider()

            Button("设置重复…") {
                guard canActOnSelection, let state = activeState else { return }
                openSelectionPopover(in: state) {
                    $0.focusDeadlineInWhenPopover = false
                    $0.focusRecurrenceInWhenPopover = true
                    $0.isWhenPopoverForSelectionPresented = true
                }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(!canActOnSelection)
        }

        CommandMenu("前往") {
            Button("收件箱") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.inbox)
            }
            .keyboardShortcut("1", modifiers: .command)
            .disabled(!canRunGlobalShortcuts)

            Button("今天") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.today)
            }
            .keyboardShortcut("2", modifiers: .command)
            .disabled(!canRunGlobalShortcuts)

            Button("计划") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.upcoming)
            }
            .keyboardShortcut("3", modifiers: .command)
            .disabled(!canRunGlobalShortcuts)

            Button("随时") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.anytime)
            }
            .keyboardShortcut("4", modifiers: .command)
            .disabled(!canRunGlobalShortcuts)

            Button("某天") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.someday)
            }
            .keyboardShortcut("5", modifiers: .command)
            .disabled(!canRunGlobalShortcuts)

            Button("日志簿") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.logbook)
            }
            .keyboardShortcut("6", modifiers: .command)
            .disabled(!canRunGlobalShortcuts)

            Button("日历") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.calendar)
            }
            .keyboardShortcut("7", modifiers: .command)
            .disabled(!canRunGlobalShortcuts)

            Button("四象限") {
                guard canRunGlobalShortcuts else { return }
                activeState?.selectedDestination = .smart(.matrix)
            }
            .keyboardShortcut("8", modifiers: .command)
            .disabled(!canRunGlobalShortcuts)

            Divider()

            Button("快速查找…") {
                guard canRunGlobalShortcuts else { return }
                activeState?.isQuickFindPresented = true
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(!canRunGlobalShortcuts)

            Button("跳转导航…") {
                guard canRunGlobalShortcuts else { return }
                activeState?.isQuickFindPresented = true
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])
            .disabled(!canRunGlobalShortcuts)

            Button("返回上一视图") {
                guard canRunGlobalShortcuts else { return }
                activeState?.goBack()
            }
            .keyboardShortcut(.leftArrow, modifiers: .command)
            .disabled(!canRunGlobalShortcuts || !(activeState?.canGoBack ?? false))

            Button("前进") {
                guard canRunGlobalShortcuts else { return }
                activeState?.goForward()
            }
            .keyboardShortcut(.rightArrow, modifiers: .command)
            .disabled(!canRunGlobalShortcuts || !(activeState?.canGoForward ?? false))
        }

        CommandMenu("视图") {
            Button((activeState?.isSidebarVisible ?? true) ? "隐藏边栏" : "显示边栏") {
                guard canRunGlobalShortcuts else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    activeState?.isSidebarVisible.toggle()
                }
            }
            .keyboardShortcut("/", modifiers: .command)
            .disabled(!canRunGlobalShortcuts)

            Button((activeState?.isBottomToolbarVisible ?? true) ? "隐藏底部工具栏" : "显示底部工具栏") {
                guard canRunGlobalShortcuts else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    activeState?.isBottomToolbarVisible.toggle()
                }
            }
            .keyboardShortcut("t", modifiers: [.command, .option])
            .disabled(!canRunGlobalShortcuts)

            Button((activeState?.showCompletedInUserList ?? false) ? "隐藏已完成项" : "显示已完成项") {
                guard canRunGlobalShortcuts else { return }
                activeState?.showCompletedInUserList.toggle()
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(!canRunGlobalShortcuts)

            Divider()

            Button("标签管理…") {
                guard canRunGlobalShortcuts else { return }
                activeState?.isTagsManagerPresented = true
            }
            .keyboardShortcut("t", modifiers: [.command, .control])
            .disabled(!canRunGlobalShortcuts)
        }

        CommandGroup(replacing: .help) {
            Button("快捷键一览…") {
                activeState?.isShortcutsHelpPresented = true
            }
            .keyboardShortcut("/", modifiers: [.command, .shift])

            Divider()

            Button(updateMenuItemTitle) {
                sharedBridge.onCheckForUpdates?(true)
            }

            Button("前往 GitHub 发布页") {
                NSWorkspace.shared.open(AppUpdateService.releasesPageURL)
            }
        }
    }
}

@main
struct ThingsRemindersApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let sharedStore: EventKitRemindersStore
    private let sharedBridge: SharedAppBridge
    private let dockBadgeController: DockBadgeController
    private let globalQuickEntryController: GlobalQuickEntryController
    private let appUpdateController: AppUpdateController

    init() {
        let store = EventKitRemindersStore()
        let bridge = SharedAppBridge()
        let controller = DockBadgeController(store: store, bridge: bridge)
        let quickEntryController = GlobalQuickEntryController(store: store, bridge: bridge)
        let updateController = AppUpdateController(bridge: bridge)
        self.sharedStore = store
        self.sharedBridge = bridge
        self.dockBadgeController = controller
        self.globalQuickEntryController = quickEntryController
        self.appUpdateController = updateController
        controller.start()
        quickEntryController.start()
        updateController.start()
    }

    var body: some Scene {
        WindowGroup("ThingsReminders", id: "main", for: WindowOpenRequest.self) { $request in
            WindowRootView(
                sharedStore: sharedStore,
                sharedBridge: sharedBridge,
                initialDestination: request.destination
            )
            .frame(minWidth: 760, minHeight: 500)
            .tint(ThingsTheme.accentBlue)
        } defaultValue: {
            WindowOpenRequest(destination: .smart(.today))
        }
        .defaultSize(width: 980, height: 680)
        .windowStyle(.hiddenTitleBar)
        .commands {
            AppCommands(sharedBridge: sharedBridge)
        }
    }
}
