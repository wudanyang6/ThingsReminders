import AppKit
import SwiftUI
import ThingsRemindersCore

struct MainSplitView: View {
    @Bindable var state: AppState
    @State private var sidebarWidth: CGFloat = 232
    @State private var dragStartWidth: CGFloat?
    @State private var isHoveringDivider = false
    @State private var keyMonitor: KeyboardShortcutMonitor?

    var body: some View {
        ZStack {
            if state.authState == .fullAccess {
                HStack(spacing: 0) {
                    if state.isSidebarVisible {
                        SidebarView(state: state)
                            .frame(minWidth: sidebarWidth, idealWidth: sidebarWidth, maxWidth: sidebarWidth, maxHeight: .infinity)
                            .clipped()

                        resizeHandle
                    }

                    TaskListView(state: state)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .ignoresSafeArea(.container, edges: .top)
            } else {
                PermissionView(state: state)
                    .ignoresSafeArea(.container, edges: .top)
            }

            if state.isQuickFindPresented && state.authState == .fullAccess {
                QuickFindOverlay(state: state)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.14), value: state.isQuickFindPresented)
        .navigationTitle(state.windowTitle)
        .focusedSceneValue(\.activeAppState, state)
        .background(
            WindowAccessor { window in
                if let keyMonitor {
                    keyMonitor.start(for: window)
                } else {
                    let monitor = KeyboardShortcutMonitor(state: state)
                    monitor.start(for: window)
                    keyMonitor = monitor
                }
            }
        )
        .sheet(isPresented: $state.isWeeklyExportPresented) {
            WeeklyExportSheet(state: state)
        }
        .sheet(isPresented: $state.isQuickEntryPresented) {
            QuickEntrySheet(state: state)
        }
        .sheet(isPresented: $state.isTagsManagerPresented) {
            TagsManagerSheet(state: state)
        }
        .sheet(isPresented: $state.isShortcutsHelpPresented) {
            ShortcutsHelpSheet(globalQuickEntryShortcut: state.bridge.globalQuickEntryHotkey.displayShortcut)
        }
        .sheet(isPresented: $state.isNewListSheetPresented) {
            AreaEditorSheet(mode: .create) { name, colorHex in
                Task { await state.createArea(name: name, colorHex: colorHex) }
            }
        }
        .sheet(item: $state.areaBeingEdited) { area in
            AreaEditorSheet(mode: .edit(area)) { newName, colorHex in
                Task { await state.renameArea(from: area.name, to: newName, colorHex: colorHex) }
            }
        }
        .sheet(item: $state.projectListBeingEdited) { proj in
            ProjectEditorSheet(projectList: proj) { newTitle, colorHex in
                Task { await state.renameProject(listID: proj.id, toNewProjectTitle: newTitle, colorHex: colorHex) }
            }
        }
        .sheet(isPresented: $state.isNewProjectSheetPresented) {
            NewProjectSheet(state: state, defaultAreaName: state.newProjectAreaName)
        }
        .sheet(isPresented: $state.isThings3ImportPresented) {
            Things3ImportSheet(state: state)
        }
        .alert(
            "合并项目",
            isPresented: Binding(
                get: { state.pendingMergeRequest != nil },
                set: { if !$0 { state.cancelPendingMerge() } }
            ),
            presenting: state.pendingMergeRequest
        ) { req in
            Button("取消", role: .cancel) {
                state.cancelPendingMerge()
            }
            Button("合并并删除「\(req.sourceTitle)」", role: .destructive) {
                Task { await state.confirmPendingMerge() }
            }
        } message: { req in
            Text("将把「\(req.sourceTitle)」中的 \(req.taskCount) 项任务移动到「\(req.targetTitle)」，并删除原项目列表「\(req.sourceTitle)」。")
        }
        .task {
            await state.bootstrap()
        }
        .onDisappear {
            keyMonitor?.stop()
            keyMonitor = nil
            if isHoveringDivider {
                isHoveringDivider = false
                NSCursor.pop()
            }
        }
    }

    private var resizeHandle: some View {
        Rectangle()
            .fill(ThingsTheme.hairline)
            .frame(width: 1)
            .overlay(
                Color.clear
                    .frame(width: 6)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        if hovering && !isHoveringDivider {
                            isHoveringDivider = true
                            NSCursor.resizeLeftRight.push()
                        } else if !hovering && isHoveringDivider {
                            isHoveringDivider = false
                            NSCursor.pop()
                        }
                    }
                    .onDisappear {
                        if isHoveringDivider {
                            isHoveringDivider = false
                            NSCursor.pop()
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                let base = dragStartWidth ?? sidebarWidth
                                if dragStartWidth == nil {
                                    dragStartWidth = base
                                }
                                sidebarWidth = min(320, max(200, base + value.translation.width))
                            }
                            .onEnded { _ in
                                dragStartWidth = nil
                            }
                    )
            )
            .zIndex(1)
    }
}

private struct WindowAccessor: NSViewRepresentable {
    let onResolve: (NSWindow) -> Void

    func makeNSView(context: Context) -> WindowObservingView {
        let view = WindowObservingView()
        view.onResolve = onResolve
        return view
    }

    func updateNSView(_ nsView: WindowObservingView, context: Context) {
        nsView.onResolve = onResolve
        nsView.notifyIfAttached()
    }
}

private final class WindowObservingView: NSView {
    var onResolve: ((NSWindow) -> Void)?
    private weak var lastResolvedWindow: NSWindow?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        notifyIfAttached()
    }

    func notifyIfAttached() {
        guard let window else {
            lastResolvedWindow = nil
            return
        }
        guard window !== lastResolvedWindow else { return }
        lastResolvedWindow = window
        onResolve?(window)
    }
}
