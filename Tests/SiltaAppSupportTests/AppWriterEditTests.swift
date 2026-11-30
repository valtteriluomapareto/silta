#if DEBUG
  import Foundation
  import GRDB
  @testable import SiltaAppSupport
  @testable import SiltaCore
  import SiltaTestSupport
  import Testing

  @Suite(.blockingTestWork)
  struct AppWriterEditTests {
    @Test func editsAllFieldsAndReportsOnlyDirectChildrenOnTheOldApp() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        try update(
          reader,
          """
          UPDATE task SET branch='orders',worktree='/tmp/acme-orders',
            plan_md='- [ ] Keep the plan',result_md='Keep the result' WHERE seq=16;
          UPDATE task SET parent_id=(SELECT id FROM task WHERE seq=16) WHERE seq IN (8,9,17,18);
          UPDATE task SET parent_id=(SELECT id FROM task WHERE seq=18) WHERE seq=19;
          UPDATE task SET external_ref='gh:acme/orders#42' WHERE seq=9;
          """)
        let opening = try read(reader)
        let parent = try read(reader, "AC-15")
        let app = try option(reader, "acme-web")
        var draft = AppTaskFields(opening)
        draft.title = "Page orders consistently"
        draft.description = "Keep the scroll position."
        draft.acceptance = "An older page keeps its cursor."
        draft.priority = 1
        draft.app = app.slug
        draft.parent = parent.ref
        let receipt = try write(reader, opening, draft, app: app, parent: parent)
        let current = try read(reader)
        #expect(AppTaskFields(current) == draft)
        #expect(current.plan == opening.plan && current.result == opening.result)
        #expect(current.status == opening.status && current.planRevision == opening.planRevision)
        #expect(current.branch == nil && current.worktree == nil)
        #expect(receipt?.childrenOnPreviousApp == ["AC-18"])
        #expect(try read(reader, "AC-18").app == "acme-backend")
        let service = AppWriterTests.agent(reader, .human(name: "acme"))
        let timeline = try service.show(opening.ref, timeline: true).timeline ?? []
        #expect(timeline.last?.actor == "human:acme")
        let log = try logText(scratch)
        #expect(
          log.split(separator: "\n").filter { $0.contains("\"command\":\"app edit\"") }.count == 1)
        #expect(log.contains("\"actor\":\"human:acme\"") && !log.contains(draft.description))
      }
    }

    @Test func sameRepositoryKeepsWorktreeAndClearAppDoesNotInherit() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        try update(
          reader,
          """
          INSERT INTO app(uid,workspace_id,repo_id,slug,name,ref)
          SELECT 'acme-orders',workspace_id,repo_id,'acme-orders','Acme Orders','origin/orders'
          FROM app WHERE slug='acme-backend';
          UPDATE task SET parent_id=(SELECT id FROM task WHERE seq=18),branch='orders',
            worktree='/tmp/acme-orders',description_md='Markdown  ' || char(10) || char(10)
          WHERE seq=16;
          """)
        let opening = try read(reader)
        let app = try option(reader, "acme-orders")
        var draft = AppTaskFields(opening)
        draft.app = app.slug
        _ = try write(reader, opening, draft, app: app)
        let moved = try read(reader)
        #expect(moved.app == "acme-orders" && moved.parent == "AC-18")
        #expect(moved.branch == "orders" && moved.worktree == "/tmp/acme-orders")
        #expect(moved.description.utf8.elementsEqual(opening.description.utf8))
        draft.app = nil
        _ = try write(reader, moved, draft)
        let cleared = try read(reader)
        #expect(cleared.app == nil && cleared.parent == "AC-18")
        #expect(cleared.branch == nil && cleared.worktree == nil)
      }
    }

    @Test func staleRecordAndReassignedSelectionsRefuseWithoutWriting() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        let service = AppWriterTests.agent(reader, .human(name: "acme"))
        _ = try service.editApp("AC-16", to: "acme-mobile")
        let opening = try read(reader)
        var draft = AppTaskFields(opening)
        draft.title = "Acme draft"
        _ = try service.editApp("AC-16", to: "acme-web")
        #expect(try read(reader).updatedAt == opening.updatedAt)
        try refused(reader, opening, draft, code: .conflict)
        #expect(try read(reader).app == "acme-web")

        let moved = try read(reader)
        draft = AppTaskFields(moved)
        draft.title = "Another draft"
        try update(reader, "UPDATE task SET uid='replacement-task' WHERE seq=16")
        try refused(reader, moved, draft, code: .conflict)

        let replacement = try read(reader)
        let app = try option(reader, "acme-mobile")
        draft = AppTaskFields(replacement)
        draft.app = app.slug
        try update(reader, "UPDATE app SET uid='replacement-app' WHERE slug='acme-mobile'")
        try refused(reader, replacement, draft, code: .conflict, app: app)
        #expect(try read(reader).app == "acme-web")
      }
    }

    @Test func parentValidationAndClaimProtectTheEntireEdit() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        try update(
          reader,
          """
          UPDATE task SET parent_id=(SELECT id FROM task WHERE seq=16) WHERE seq=18;
          UPDATE task SET parent_id=(SELECT id FROM task WHERE seq=18) WHERE seq=19;
          """)
        let opening = try read(reader)
        for ref in ["AC-16", "AC-19"] {
          var draft = AppTaskFields(opening)
          let parent = try read(reader, ref)
          draft.title = "Invalid reparent"
          draft.parent = parent.ref
          try refused(reader, opening, draft, code: .invalid, parent: parent)
          #expect(try read(reader) == opening)
        }
        let claimed = try read(reader, "AC-12")
        var draft = AppTaskFields(claimed)
        draft.priority = 1
        draft.title = "Claimed edit"
        try refused(reader, claimed, draft, code: .claimed)
        #expect(try read(reader, claimed.ref) == claimed)
      }
    }

    @Test func lateStoreFailureRollsBackAndUnchangedEditDoesNotRecordChanges() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        try update(
          reader,
          """
          UPDATE task SET branch='orders',worktree='/tmp/acme-orders' WHERE seq=16;
          """)
        let opening = try read(reader)
        var draft = AppTaskFields(opening)
        let app = try option(reader, "acme-web")
        draft.title = "Acme rollback"
        draft.app = app.slug
        draft.priority = 1
        let counters = try changeCounts(reader)
        let second = try #require(counters.last) + 2
        try update(
          reader,
          """
          CREATE TRIGGER acme_refuse_change BEFORE INSERT ON change_log
          WHEN NEW.seq=\(second)
          BEGIN SELECT RAISE(ABORT, 'Acme change failure'); END;
          """)
        #expect(throws: AppReadError.self) { try write(reader, opening, draft, app: app) }
        #expect(try read(reader) == opening)
        #expect(try changeCounts(reader) == counters)
        _ = try write(reader, opening, AppTaskFields(opening))
        #expect(try changeCounts(reader) == counters)
      }
    }

    @Test func keepsAClosedParentAndAppliesExistingTerminalAndPromotedRules() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        try update(
          reader,
          """
          UPDATE task SET parent_id=(SELECT id FROM task WHERE seq=8) WHERE seq=16;
          UPDATE task SET external_ref='gh:acme/orders#42' WHERE seq=9;
          """)
        let opening = try read(reader)
        var draft = AppTaskFields(opening)
        draft.priority = 1
        _ = try write(reader, opening, draft)
        #expect(try read(reader).parent == "AC-8")

        let done = try read(reader, "AC-8")
        draft = AppTaskFields(done)
        draft.title = "Updated notes on completed work"
        _ = try write(reader, done, draft)
        let updated = try read(reader, done.ref)
        #expect(updated.title == draft.title && updated.status == "done")
        let app = try option(reader, "acme-web")
        draft.app = app.slug
        try refused(reader, updated, draft, code: .conflict, app: app)
        #expect(try read(reader, done.ref) == updated)

        let promoted = try read(reader, "AC-9")
        draft = AppTaskFields(promoted)
        draft.description = "Would change tracker-owned work"
        try refused(reader, promoted, draft, code: .readOnlyPromoted)
        #expect(try read(reader, promoted.ref) == promoted)
      }
    }

    @Test func lockedWriterCanRetryTheOriginalEditOnce() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        let opening = try read(reader)
        var draft = AppTaskFields(opening)
        draft.title = "Acme busy retry"
        let queue = try DatabaseQueue(path: reader.environment.db.path)
        try queue.inDatabase { db in
          try db.execute(sql: "BEGIN IMMEDIATE")
          defer { try? db.execute(sql: "ROLLBACK") }  // Release the test's independent writer lock.
          _ = try write(reader, opening, AppTaskFields(opening))
          try refused(reader, opening, draft, code: .busy)
        }
        #expect(try read(reader) == opening)
        _ = try write(reader, opening, draft)
        try refused(reader, opening, draft, code: .conflict)
        #expect(try read(reader).title == draft.title)
      }
    }

    private func read(_ reader: AppReader, _ ref: String = "AC-16") throws -> AppTask {
      try reader.task(ref, workspace: "acme")
    }

    private func option(_ reader: AppReader, _ slug: String) throws -> AppMapApp {
      try #require(try reader.workspaceMap(workspace: "acme").apps.first { $0.slug == slug })
    }

    private func write(
      _ reader: AppReader, _ original: AppTask, _ fields: AppTaskFields,
      app: AppMapApp? = nil, parent: AppTask? = nil
    ) throws -> AppTaskEditReceipt? {
      let edit = AppTaskEdit(original: original, fields: fields, app: app, parent: parent)
      let receipt = try AppWriter(reader: reader).perform(.editTask(edit), workspace: "acme")
      guard case .editedTask(let result) = receipt else {
        Issue.record("Expected an edit receipt")
        return nil
      }
      return result
    }

    private func refused(
      _ reader: AppReader, _ original: AppTask, _ fields: AppTaskFields, code: ErrorCode,
      app: AppMapApp? = nil, parent: AppTask? = nil
    ) throws {
      let error = try AppWriterTests.failure {
        _ = try write(reader, original, fields, app: app, parent: parent)
      }
      #expect(error.code == code)
    }

    private func update(_ reader: AppReader, _ sql: String) throws {
      try reader.environment.db.write { try $0.database.execute(sql: sql) }
    }

    private func changeCounts(_ reader: AppReader) throws -> [Int] {
      try reader.environment.db.read { db in
        try ["task_event", "change_log"].map { table in
          try #require(try Int.fetchOne(db, sql: "SELECT count(*) FROM \(table)"))
        } + [
          try #require(try Int.fetchOne(db, sql: "SELECT value FROM meta WHERE key='change_seq'"))
        ]
      }
    }

    private func logText(_ scratch: URL) throws -> String {
      try String(
        contentsOf: scratch.appending(path: "silta-home/log/2026-11-16.jsonl"), encoding: .utf8)
    }
  }

  extension AppWriterEditTests {
    @Test func anApprovedAgentCannotUseTheNativeEditOperation() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        let original = try read(reader)
        var draft = AppTaskFields(original)
        draft.description = "Acme fixture token ghp_" + String(repeating: "a1B2", count: 9)
        let edit = AppTaskEdit(original: original, fields: draft)
        let agent = AppWriterTests.agent(reader, .agent(tool: "codex", session: "acme"))
        let approved = TaskService(
          environment: agent.environment, workspace: "acme", approved: "Acme fixture consent.")
        #expect(throws: ActorError.self) { try approved.editFields(edit.value) }
        let refusal = try AppWriterTests.failure {
          _ = try write(reader, original, draft)
        }
        #expect(refusal.code == .invalid)
        let command = try #require(refusal.next.first)
        #expect(command.hasPrefix("SILTA_HOME="))
        #expect(command.hasSuffix(" silta --ws 'acme' task edit 'AC-16' -F <file> --allow-secret"))
        #expect(!refusal.message.contains(String(repeating: "a1B2", count: 9)))
        #expect(try read(reader) == original)
      }
    }
  }
#endif
