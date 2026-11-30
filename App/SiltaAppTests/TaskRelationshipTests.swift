#if DEBUG
  import Foundation
  @testable import SiltaApp
  import SiltaAppSupport
  import Synchronization
  import Testing

  @MainActor struct TaskRelationshipTests {
    @Test func addingABlockerRefreshesTheBoardAndAttentionBeforeTheSheetCloses() async throws {
      try await fixture { model in
        let task = try #require(model.taskDetail.value)
        model.openTaskRelationship(task, action: .block)
        let editor = try #require(model.taskRelationshipEditor)
        editor.kind = .party
        editor.text = "delivery-team"
        editor.reason = "Need confirmation."
        editor.followUpDays = ""
        #expect(editor.write != nil)
        editor.followUpDays = "invalid"
        #expect(editor.write == nil)
        editor.followUpDays = "-1"
        #expect(editor.write == nil)
        editor.followUpDays = "0"
        let saved = try #require(model.saveTaskRelationship())
        #expect(model.saveTaskRelationship() == nil)
        await saved.value
        #expect(model.taskRelationshipEditor == nil)
        #expect(model.taskDetail.value?.waiting?.on == ["ext:delivery-team"])
        let snapshot = try #require(model.visibleData?.snapshot)
        #expect(snapshot.board.todo.contains { $0.ref == task.ref && $0.status == "blocked" })
        #expect(snapshot.work.items.flatMap(\.blocked).contains { $0.ref == task.ref })
      }
    }

    @Test func fallbackRetainsTheLinkDraftAndPreventsSavingToTheOtherWorkspace() async throws {
      try await fixture(failAndDisplace: true) { model in
        let task = try #require(model.taskDetail.value)
        model.openTaskRelationship(task, action: .link)
        let editor = try #require(model.taskRelationshipEditor)
        editor.kind = .url
        editor.text = "https://acme.invalid/notes"
        await model.saveTaskRelationship()?.value
        #expect(model.workspace == "elsewhere" && model.taskRelationshipEditor === editor)
        #expect(editor.text == "https://acme.invalid/notes")
        #expect(model.actions.failures[editor.id] != nil)
        #expect(model.saveTaskRelationship() == nil)
      }
    }

    private func fixture(
      failAndDisplace: Bool = false, _ body: (AppModel) async throws -> Void
    ) async throws {
      let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: root) }  // cleanup
      let home = root.appending(path: "data")
      try AppV2Fixture.seed(home: home)
      let reader = try AppReader(home: home, user: "acme", now: { AppV2Fixture.now })
      let session = AppReadSession(reader: reader, now: { AppV2Fixture.now })
      let writer = AppWriter(reader: reader)
      let displaced = Mutex(false)
      let model = AppModel(
        reader: reader, now: { AppV2Fixture.now },
        writer: { write, workspace in
          if failAndDisplace {
            displaced.withLock { $0 = true }
            throw CancellationError()
          }
          return try writer.perform(write, workspace: workspace)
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
      try await body(model)
    }
  }
#endif
