import Foundation
import Testing
@testable import ThingsRemindersCore

@Suite("Standalone Projects Tests")
struct StandaloneProjectsTests {
    @Test("ReminderList parses and formats standalone project titles")
    func parsesAndFormatsStandaloneProjects() {
        let active = ReminderList(id: "p1", title: "项目/搬家")
        #expect(active.isProjectList)
        #expect(active.isStandaloneProject)
        #expect(!active.hasArea)
        #expect(active.areaName.isEmpty)
        #expect(active.displayTitle == "搬家")
        #expect(active.qualifiedDisplayTitle == "搬家")
        #expect(!active.isArchived)
        #expect(!active.isSomeday)

        let english = ReminderList(id: "p2", title: "project/Move House")
        #expect(english.isStandaloneProject)
        #expect(english.displayTitle == "Move House")

        let fullWidth = ReminderList(id: "p3", title: "项目／读书计划")
        #expect(fullWidth.isStandaloneProject)
        #expect(fullWidth.displayTitle == "读书计划")

        let someday = ReminderList(id: "p4", title: "某天/项目/环游世界")
        #expect(someday.isStandaloneProject)
        #expect(someday.isSomeday)
        #expect(!someday.isArchived)
        #expect(someday.displayTitle == "环游世界")

        let archived = ReminderList(id: "p5", title: "已归档/项目/旧项目")
        #expect(archived.isStandaloneProject)
        #expect(archived.isArchived)
        #expect(!archived.isSomeday)
        #expect(archived.displayTitle == "旧项目")

        // Plain list literally named "项目" (no slash) stays a plain list.
        let plain = ReminderList(id: "plain", title: "项目")
        #expect(!plain.isProjectList)
        #expect(!plain.isStandaloneProject)

        #expect(ReminderList.formattedProjectListTitle(area: "", project: "搬家") == "项目/搬家")
        #expect(ReminderList.formattedProjectListTitle(area: "", project: "搬家", someday: true) == "某天/项目/搬家")
        #expect(ReminderList.formattedProjectListTitle(area: "", project: "搬家", archived: true) == "已归档/项目/搬家")
        #expect(ReminderList.activeTitle(for: "某天/项目/环游世界") == "项目/环游世界")
        #expect(ReminderList.activeTitle(for: "已归档/项目/旧项目") == "项目/旧项目")
        #expect(ReminderList.somedayTitle(for: "项目/搬家") == "某天/项目/搬家")
        #expect(ReminderList.archivedTitle(for: "项目/搬家") == "已归档/项目/搬家")
    }

    @Test("AppState creates standalone projects without creating empty areas")
    @MainActor
    func createAndSurfaceStandaloneProjects() async {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "inbox", title: "收件箱", isDefault: true)]
        let state = AppState(store: store)
        await state.bootstrap()

        await state.createProject(title: "搬家计划", inAreaName: nil)
        #expect(state.errorMessage == nil)
        #expect(state.areaGroups.isEmpty)
        #expect(state.standaloneProjects.count == 1)
        let proj = state.standaloneProjects[0]
        #expect(proj.title == "项目/搬家计划")
        #expect(proj.displayTitle == "搬家计划")
        #expect(state.selectedDestination == .project(proj.id))
        #expect(state.allProjectLists.contains(where: { $0.id == proj.id }))
        #expect(state.allSidebarDestinations().contains(.project(proj.id)))

        // Quick find surfaces standalone project cleanly without empty area label.
        let results = state.quickFindResults(query: "搬家")
        let destMatch = results.first { match in
            if case .destination(.project(let id), _, _, _, _) = match { return id == proj.id }
            return false
        }
        if case .destination(_, let title, let subtitle, _, _) = destMatch {
            #expect(title == "搬家计划")
            #expect(subtitle == "项目")
        } else {
            Issue.record("Expected quickFind destination match for standalone project")
        }

        // Tasks in standalone projects appear in Anytime and count toward its badge.
        let created = try? await store.createReminder(ReminderDraft(title: "联系搬家公司", listID: proj.id, tags: ["个人"]))
        await state.refresh()
        #expect(created != nil)
        let anytime = state.anytimeSections()
        #expect(anytime.contains(where: { $0.listID == proj.id && $0.subtitle == nil }))
        #expect(state.sidebarBadgeCount(for: .anytime) == 1)
    }

    @Test("Moving between standalone and area projects preserves state and updates order")
    @MainActor
    func moveStandaloneToAndFromArea() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作", colorHex: "#34A853"),
        ]
        let state = AppState(store: store)
        await state.bootstrap()

        await state.createProject(title: "网站改版", inAreaName: nil)
        guard let projID = state.standaloneProjects.first?.id else {
            Issue.record("Expected standalone project")
            return
        }

        await state.moveProject(listID: projID, toAreaName: "工作")
        #expect(state.standaloneProjects.isEmpty)
        #expect(state.areaGroup(named: "工作")?.projectLists.first?.id == projID)
        #expect(state.projectList(for: projID)?.title == "工作/网站改版")

        await state.moveProject(listID: projID, toAreaName: nil)
        #expect(state.standaloneProjects.first?.id == projID)
        #expect(state.projectList(for: projID)?.title == "项目/网站改版")
        #expect(state.areaGroup(named: "工作")?.projectLists.isEmpty == true)
    }

    @Test("Someday, archive, unarchive, reorder, and tag destination on standalone projects")
    @MainActor
    func lifecycleAndReorderStandaloneProjects() async {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "inbox", title: "收件箱", isDefault: true)]
        let state = AppState(store: store)
        await state.bootstrap()

        await state.createProject(title: "A项目", inAreaName: nil)
        await state.createProject(title: "B项目", inAreaName: nil)
        #expect(state.standaloneProjects.map(\.displayTitle) == ["A项目", "B项目"])

        let idA = state.standaloneProjects[0].id
        let idB = state.standaloneProjects[1].id

        // Reorder and verify persistence across refresh.
        state.reorderProject(moving: idB, to: idA, inArea: nil)
        #expect(state.standaloneProjects.map(\.id) == [idB, idA])
        await state.refresh()
        #expect(state.standaloneProjects.map(\.id) == [idB, idA])

        // bestDestination(forTag:) across two standalone projects must never return .area("").
        _ = try? await store.createReminder(ReminderDraft(title: "任务1", listID: idA, tags: ["阅读"]))
        _ = try? await store.createReminder(ReminderDraft(title: "任务2", listID: idB, tags: ["阅读"]))
        await state.refresh()
        let bestDest = state.bestDestination(forTag: "阅读")
        #expect(bestDest != .area(""))

        // Someday round-trip.
        await state.setProjectSomeday(listID: idA, isSomeday: true)
        #expect(state.standaloneProjects.map(\.id) == [idB])
        #expect(state.somedayProjectLists.map(\.id) == [idA])
        #expect(state.projectList(for: idA)?.title == "某天/项目/A项目")

        await state.setProjectSomeday(listID: idA, isSomeday: false)
        #expect(state.standaloneProjects.contains(where: { $0.id == idA }))

        // Archive navigates to .smart(.today) instead of .area("").
        state.selectedDestination = .project(idA)
        await state.archiveProject(listID: idA)
        #expect(state.selectedDestination == .smart(.today))
        #expect(state.archivedStandaloneProjects.contains(where: { $0.displayTitle == "A项目" }))

        guard let archivedID = state.archivedStandaloneProjects.first(where: { $0.displayTitle == "A项目" })?.id else {
            Issue.record("Expected archived standalone project")
            return
        }
        await state.unarchiveProject(listID: archivedID)
        #expect(state.standaloneProjects.contains(where: { $0.id == archivedID }))
    }

    @Test("Converting an inbox reminder creates a standalone project and supports undo")
    @MainActor
    func convertInboxReminderToProjectAndUndo() async {
        let store = MockRemindersStore()
        store.lists = [ReminderList(id: "inbox", title: "收件箱", isDefault: true)]
        let item = ReminderItem(
            id: "r1",
            listID: "inbox",
            title: "筹备婚礼",
            notesBody: "预算控制在十万以内",
            checklist: [ChecklistItem(title: "订场地", isCompleted: false)],
            tags: ["生活"]
        )
        store.reminders = [item]

        let state = AppState(store: store)
        await state.bootstrap()
        state.selectedDestination = .smart(.inbox)

        let createdProject = await state.convertReminderToProject(id: "r1")
        #expect(createdProject?.title == "项目/筹备婚礼")
        #expect(state.reminder(for: "r1") == nil)
        #expect(state.selectedDestination == .project(createdProject!.id))
        let projectTasks = state.projectTasks(for: createdProject!.id, includeCompleted: true)
        #expect(projectTasks.contains(where: { $0.title == "项目备注" && $0.notesBody == "预算控制在十万以内" }))
        #expect(projectTasks.contains(where: { $0.title == "订场地" && !$0.isCompleted }))

        await state.undoToastAction()
        #expect(state.standaloneProjects.isEmpty)
        #expect(state.selectedDestination == .smart(.inbox))
        #expect(state.reminders.contains(where: { $0.title == "筹备婚礼" && $0.checklist.count == 1 }))
    }

    @Test("Converting an area reminder inherits area, preserves checklist/URL, and handles duplicates")
    @MainActor
    func convertAreaReminderPreservesFieldsAndDisambiguates() async {
        let store = MockRemindersStore()
        let url = URL(string: "https://example.com/spec")!
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "work", title: "工作", colorHex: "#34A853"),
            ReminderList(id: "existing", title: "工作/版本发布", colorHex: "#34A853"),
        ]
        store.reminders = [
            ReminderItem(
                id: "t1",
                listID: "work",
                title: "版本发布",
                notesBody: "发布说明参考链接",
                checklist: [
                    ChecklistItem(title: "跑测试", isCompleted: true),
                    ChecklistItem(title: "打标签", isCompleted: false),
                ],
                tags: ["重要"],
                url: url
            ),
            ReminderItem(
                id: "t2",
                listID: "inbox",
                title: "将来旅行",
                tags: ["某天"]
            ),
        ]

        let state = AppState(store: store)
        await state.bootstrap()

        let proj = await state.convertReminderToProject(id: "t1")
        #expect(proj?.title == "工作/版本发布 2")
        #expect(proj?.colorHex == "#34A853")
        let tasks = state.projectTasks(for: proj!.id, includeCompleted: true)
        let hasProjectNote = tasks.contains { task in
            task.title == "项目备注" && task.url == url && task.notesBody == "发布说明参考链接"
        }
        #expect(hasProjectNote)
        #expect(tasks.contains(where: { $0.title == "跑测试" && $0.isCompleted }))
        #expect(tasks.contains(where: { $0.title == "打标签" && !$0.isCompleted }))

        let somedayProj = await state.convertReminderToProject(id: "t2")
        #expect(somedayProj?.title == "某天/项目/将来旅行")
        #expect(somedayProj?.isSomeday == true)
    }

    @Test("Conversion rolls back created project on child failure and rejects read-only lists")
    @MainActor
    func convertRollbackAndReadOnlyRejection() async {
        let store = MockRemindersStore()
        store.lists = [
            ReminderList(id: "inbox", title: "收件箱", isDefault: true),
            ReminderList(id: "ro", title: "只读清单", allowsContentModifications: false),
        ]
        store.reminders = [
            ReminderItem(
                id: "ok",
                listID: "inbox",
                title: "带子项任务",
                checklist: [ChecklistItem(title: "子任务1")]
            ),
            ReminderItem(
                id: "ro-item",
                listID: "ro",
                title: "不可修改任务"
            ),
        ]

        let state = AppState(store: store)
        await state.bootstrap()

        store.failCreateError = RemindersStoreError.listNotModifiable
        let failed = await state.convertReminderToProject(id: "ok")
        #expect(failed == nil)
        #expect(state.errorMessage != nil)
        #expect(state.standaloneProjects.isEmpty)
        #expect(state.reminder(for: "ok") != nil)

        store.failCreateError = nil
        let roResult = await state.convertReminderToProject(id: "ro-item")
        #expect(roResult == nil)
        #expect(state.reminder(for: "ro-item") != nil)
    }
}
