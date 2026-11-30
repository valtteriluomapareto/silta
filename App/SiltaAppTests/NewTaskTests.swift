#if DEBUG
  import Foundation
  @testable import SiltaApp
  import SiltaAppSupport
  import Synchronization
  import Testing

  @MainActor struct NewTaskTests {
    @Test func theSheetCreatesATodoTaskAndRemembersItsRef() async throws {
      try await fixtureModel { model, reader in
        var new = AppNewTask(title: "  Show delivery time  ")
        new.acceptance = " - Shows the day. "
        new.app = "acme-web"
        #expect(NewTaskForm.canCreate(new))
        #expect(!NewTaskForm.canCreate(AppNewTask(title: "   ")))
        var copied: [String] = []
        model.pasteboard = {
          copied.append($0)
          return true
        }
        let created = await model.createTask(NewTaskForm.trimmed(new), copyPrompt: true)?.value
        #expect(created == true)
        let ref = try #require(model.createdTask)
        #expect(copied == [try #require(model.createdPrompt)])
        #expect(
          model.createdPrompt
            == reader.agentPrompt(task: ref, workspace: "acme", name: "Acme"))
        let second = await model.createTask(AppNewTask(title: "Second"), copyPrompt: false)?.value
        #expect(second == true)
        #expect(model.createdPrompt == nil && copied.count == 1)
        let task = try reader.task(ref, workspace: "acme")
        #expect(task.title == "Show delivery time" && task.acceptance == " - Shows the day.")
        #expect(task.status == "todo")
        #expect(model.visibleData?.snapshot?.board.todo.contains { $0.ref == ref } == true)
      }
    }

    @Test func aRefusedTaskKeepsTheSheetsFailureAndCreatesNothing() async throws {
      try await fixtureModel { model, _ in
        var new = AppNewTask(title: "Elsewhere")
        new.app = "acme-desktop"
        model.pasteboard = { _ in
          Issue.record("nothing to copy")
          return true
        }
        let todo = model.visibleData?.snapshot?.board.todo.count
        let created = await model.createTask(new, copyPrompt: true)?.value
        #expect(created == false)
        #expect(model.visibleData?.snapshot?.board.todo.count == todo)
        #expect(model.createdTask == nil && model.createdPrompt == nil)
        let target = try #require(model.target(AppModel.newTaskTarget))
        #expect(model.actions.failures[target] != nil)
      }
    }

    @Test func aCreateFromAnEarlierWorkspaceCannotRetargetTheDraft() async throws {
      try await fixtureModel { model, reader in
        let opening = try #require(model.target(AppModel.newTaskTarget))
        let other = ActionTarget(workspace: "elsewhere", ref: opening.ref)
        let new = AppNewTask(title: "Keep this draft")
        #expect(model.createTask(new, copyPrompt: false, openingTarget: other) == nil)
        #expect(model.createdTask == nil)
        #expect(
          try !reader.snapshot(workspace: "acme").board.todo.contains { $0.title == new.title })
      }
    }

    @Test func newTaskCapturesChoicesOnlyAfterTheSelectedWorkspaceLoads() async throws {
      try await fixtureModel { model, _ in
        let loading = model.selectWorkspace("elsewhere")
        #expect(!model.canOpenNewTask)
        model.openNewTask()
        #expect(model.newTaskOpening == nil)
        await loading.value
        await model.selectWorkspace("acme").value
        #expect(model.canOpenNewTask)
        model.openNewTask()
        let opening = try #require(model.newTaskOpening)
        #expect(opening.id.workspace == "acme")
        #expect(opening.apps.contains { $0.slug == "acme-web" })
        #expect(opening.parents.contains { $0.ref == "AC-15" })
      }
    }

    @Test func taskEditorKeepsItsDraftAndOnlyClosesAfterTheAcceptedSave() async throws {
      try await fixtureModel { model, reader in
        model.inspect(task: "AC-16")
        await model.loadTaskDetail()
        let opening = try #require(model.taskDetail.value)
        model.openTaskEditor(opening)
        let editor = try #require(model.taskEditor)
        editor.draft.title = "Keep the local draft"

        var elsewhere = AppTaskFields(opening)
        elsewhere.title = "Concurrent Acme edit"
        _ = try AppWriter(reader: reader).perform(
          .editTask(AppTaskEdit(original: opening, fields: elsewhere)), workspace: "acme")
        let first = try #require(model.saveTaskEdit())
        #expect(model.saveTaskEdit() == nil)
        await first.value
        #expect(model.taskEditor === editor && editor.draft.title == "Keep the local draft")
        #expect(model.taskDetail.value?.title == elsewhere.title)
        await model.saveTaskEdit()?.value
        #expect(model.taskEditor === editor && editor.draft.title == "Keep the local draft")

        model.taskEditor = nil
        model.openTaskEditor(try #require(model.taskDetail.value))
        let fresh = try #require(model.taskEditor)
        fresh.draft.title = "Save after review"
        await model.saveTaskEdit()?.value
        #expect(model.taskEditor == nil)
        #expect(model.taskDetail.value?.title == fresh.draft.title)
        #expect(
          model.visibleData?.snapshot?.board.todo.contains { $0.title == fresh.draft.title } == true
        )
      }
    }

    @Test func taskEditorStaysBoundToItsDraftWhenTheWorkspaceDisappears() async throws {
      try await fixtureModel { _, reader in
        let displaced = Mutex(false)
        let session = AppReadSession(reader: reader, now: { AppV2Fixture.now })
        let model = AppModel(
          reader: reader, now: { AppV2Fixture.now },
          writer: { _, _ in
            displaced.withLock { $0 = true }
            throw CancellationError()
          },
          load: { previous, workspace, force in
            if displaced.withLock({ $0 }) {
              return AppLoadedData(
                workspaces: [], workspace: "elsewhere", snapshot: nil, map: nil, version: 2,
                checkedAt: AppV2Fixture.now)
            }
            return try session.load(previous: previous, workspace: workspace, force: force)
          })
        await model.refresh().value
        model.inspect(task: "AC-16")
        await model.loadTaskDetail()
        model.openTaskEditor(try #require(model.taskDetail.value))
        let editor = try #require(model.taskEditor)
        editor.draft.title = "Keep this draft"
        let save = try #require(model.saveTaskEdit())
        await save.value
        #expect(model.workspace == "elsewhere")
        #expect(model.taskEditor === editor && editor.draft.title == "Keep this draft")
        #expect(model.actions.failures[editor.id] != nil)
        #expect(model.saveTaskEdit() == nil)
      }
    }

    private func fixtureModel(_ body: (AppModel, AppReader) async throws -> Void) async throws {
      let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: root) }  // cleanup
      let home = root.appending(path: "data")
      try AppV2Fixture.seed(home: home)
      let reader = try AppReader(home: home, user: "acme", now: { AppV2Fixture.now })
      let session = AppReadSession(reader: reader, now: { AppV2Fixture.now })
      let writer = AppWriter(reader: reader)
      let model = AppModel(
        reader: reader, now: { AppV2Fixture.now },
        writer: { write, workspace in try writer.perform(write, workspace: workspace) },
        load: { previous, workspace, force in
          try session.load(previous: previous, workspace: workspace, force: force)
        })
      await model.refresh().value
      try await body(model, reader)
    }
  }
#endif
