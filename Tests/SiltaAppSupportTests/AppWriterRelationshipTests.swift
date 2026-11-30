#if DEBUG
  import Foundation
  import GRDB
  @testable import SiltaAppSupport
  @testable import SiltaCore
  import SiltaTestSupport
  import Testing

  @Suite(.blockingTestWork)
  struct AppWriterRelationshipTests {
    @Test func blockersKeepDependenciesAndOnlyBecomeActionableWhenDue() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        let task = try read(reader, "AC-16")
        let dependency = try read(reader, "AC-18")
        let writer = AppWriter(reader: reader)
        _ = try writer.perform(
          .blockTask(
            AppTaskBlockForm(
              task: task, target: AppRelationshipTarget(task: dependency), reason: "",
              followUpDays: nil)), workspace: "acme")
        let future = try read(reader, task.ref)
        #expect(future.status == "blocked" && future.followUpAt == "2026-11-23")
        #expect(future.waiting?.why == "Waiting on a blocker.")
        let snapshot = try reader.snapshot(workspace: "acme")
        #expect(snapshot.board.todo.first { $0.ref == task.ref }?.status == "blocked")
        #expect(!snapshot.work.items.flatMap(\.blocked).contains { $0.ref == task.ref })

        let party = AppRelationshipTarget(kind: .party, text: "design-team")
        let result = try writer.perform(
          .blockTask(
            AppTaskBlockForm(
              task: task, target: party, reason: "Needs approval on the mockup.", followUpDays: 0)),
          workspace: "acme")
        guard case .relationshipSaved(let warnings) = result else {
          Issue.record("Expected the result of adding a blocker")
          return
        }
        #expect(warnings.count == 1 && warnings[0].contains("ext:design-team"))
        #expect(
          try reader.relationshipOptions(workspace: "acme").parties.contains("ext:design-team"))
        let url = AppRelationshipTarget(kind: .url, text: "https://acme.invalid/design")
        _ = try writer.perform(
          .blockTask(
            AppTaskBlockForm(
              task: task, target: url, reason: "Wait for the decision.", followUpDays: 0)),
          workspace: "acme")
        let current = try read(reader, task.ref)
        #expect(
          Set(current.waiting?.on ?? []) == [
            "task:AC-18", "ext:design-team", "url:https://acme.invalid/design",
          ])
        #expect(current.waiting?.why == "Wait for the decision.")
        let due = try reader.snapshot(workspace: "acme").work.items
        #expect(due.filter { $0.kind == "due" }.flatMap(\.blocked).contains { $0.ref == task.ref })
        let log = try logText(scratch)
        #expect(
          log.split(separator: "\n").filter { $0.contains("\"command\":\"app block\"") }.count == 3)
        #expect(log.contains("\"actor\":\"human:acme\"") && !log.contains("design-team"))
      }
    }

    @Test func linksSupportTasksDocsAndURLsAndRemoveOnlyTheSelectedRelation() throws {
      try withScratchDirectory { scratch in
        try AppDocsFixture.seed(home: scratch.appending(path: "silta-home"))
        let reader = try AppWriterTests.reader(scratch)
        let task = try read(reader, "AC-16")
        let other = try read(reader, "AC-18")
        let doc = try #require(
          try reader.relationshipOptions(workspace: "acme").documents.first)
        let taskTarget = AppRelationshipTarget(task: other)
        try addLink(reader, task, taskTarget, .cites)
        try addLink(reader, task, taskTarget, .relates)
        try addLink(reader, task, AppRelationshipTarget(document: doc), .source)
        let url = "https://acme.invalid/orders/pull/41"
        try addLink(reader, task, AppRelationshipTarget(kind: .url, text: url), .cites)
        try addLink(reader, other, AppRelationshipTarget(task: task), .relates)

        let linked = try read(reader, task.ref)
        let cited = try #require(
          linked.links.first { $0.rel == "cites" && $0.target == "task:AC-18" })
        let removal = try #require(AppTaskLinkRemoval(task: linked, link: cited))
        try AppWriter(reader: reader).perform(.removeTaskLink(removal), workspace: "acme")
        let remaining = try read(reader, task.ref).links
        #expect(remaining.contains { $0.rel == "relates" && $0.target == "task:AC-18" })
        #expect(remaining.contains { $0.rel == "source" && $0.target == doc.reference })
        #expect(remaining.contains { $0.target == "url:" + url })
        #expect(!remaining.contains { $0.rel == "cites" && $0.target == "task:AC-18" })
        #expect(try read(reader, other.ref).links.contains { $0.target == "task:" + task.ref })
        #expect(!((try logText(scratch)).contains(url)))
      }
    }

    @Test func documentSearchIncludesChoicesBeyondTheFirstHundred() throws {
      try withScratchDirectory { scratch in
        try AppDocsFixture.seed(home: scratch.appending(path: "silta-home"))
        let reader = try AppWriterTests.reader(scratch)
        try update(
          reader,
          """
          WITH RECURSIVE numbers(n) AS (
            SELECT 1 UNION ALL SELECT n+1 FROM numbers WHERE n < 105
          )
          INSERT INTO doc(uid,workspace_id,slug,title,kind,current_rev,archived,
            created_at,updated_at)
          SELECT 'extra-'||n,workspace_id,'zz-contract-'||n,'Extra contract',kind,current_rev,0,
            created_at,updated_at FROM doc,numbers WHERE slug='order-contract';
          """)
        try update(reader, "UPDATE doc SET archived=1 WHERE slug='zz-contract-1'")
        try update(reader, "UPDATE doc SET current_rev=NULL WHERE slug='zz-contract-10'")
        try update(
          reader,
          """
          INSERT INTO workspace(uid,slug,name,task_prefix)
          VALUES('another-workspace','another','Another','AN');
          UPDATE doc SET workspace_id=(SELECT id FROM workspace WHERE slug='another')
          WHERE slug='zz-contract-11';
          UPDATE doc SET slug='password%3Dfictional-value' WHERE slug='zz-contract-12';
          """)
        let documents = try reader.relationshipOptions(workspace: "acme", kind: .document)
        #expect(documents.documents.count > 100)
        #expect(documents.documents.contains { $0.reference == "doc:zz-contract-99" })
        #expect(!documents.documents.contains { $0.reference == "doc:zz-contract-1" })
        #expect(!documents.documents.contains { $0.reference == "doc:zz-contract-10" })
        #expect(!documents.documents.contains { $0.reference == "doc:zz-contract-11" })
        #expect(!documents.documents.contains { $0.reference.contains("fictional-value") })
        #expect(documents.parties.isEmpty)
        let parties = try reader.relationshipOptions(workspace: "acme", kind: .party)
        #expect(parties.documents.isEmpty)
      }
    }

    @Test func linkReplacementAndRepurposingRefuseTheOldRemoval() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        let task = try read(reader, "AC-16")
        let target = AppRelationshipTarget(task: try read(reader, "AC-18"))
        try addLink(reader, task, target, .cites)
        try addLink(reader, task, target, .source)
        try update(
          reader,
          """
          UPDATE task SET claimed_by='human:acme',claimed_at='2026-11-16T11:58:00.000Z',
            updated_at='2026-11-16T11:58:00.000Z' WHERE seq=16
          """)
        let original = try currentRemoval(reader, task.ref)
        try update(
          reader,
          """
          UPDATE link SET uid='recreated-link' WHERE rel='cites'
          AND from_id=(SELECT id FROM task WHERE seq=16) AND to_kind='task';
          """)
        try expectStaleRemoval(reader, original)

        let recreated = try currentRemoval(reader, task.ref)
        try update(reader, "UPDATE link SET rel='relates' WHERE uid='recreated-link'")
        try expectStaleRemoval(reader, recreated)
        let renamed = try currentRemoval(reader, task.ref, relation: "relates")
        try update(
          reader,
          """
          UPDATE link SET to_id=(SELECT id FROM task WHERE seq=15) WHERE uid='recreated-link'
          """)
        try expectStaleRemoval(reader, renamed)
        let current = try read(reader, task.ref)
        #expect(current.links.contains { $0.target == "task:AC-15" && $0.rel == "relates" })
        #expect(current.links.contains { $0.target == "task:AC-18" && $0.rel == "source" })
      }
    }

    @Test func invalidTargetTypesAndChangingPickedIdentitiesWriteNothing() throws {
      try withScratchDirectory { scratch in
        try AppDocsFixture.seed(home: scratch.appending(path: "silta-home"))
        let reader = try AppWriterTests.reader(scratch)
        let source = try read(reader, "AC-16")
        let writer = AppWriter(reader: reader)
        for target in [
          AppRelationshipTarget(kind: .task, text: "AC-9/1"),
          AppRelationshipTarget(kind: .document, text: "doc:order-contract@1"),
          AppRelationshipTarget(kind: .task, text: "plan#L1"),
          AppRelationshipTarget(kind: .url, text: "https://user:secret@acme.invalid"),
        ] {
          #expect(throws: AppReadError.self) {
            try writer.perform(
              .linkTask(AppTaskLinkForm(task: source, target: target)),
              workspace: "acme")
          }
        }
        let picked = AppRelationshipTarget(task: try read(reader, "AC-18"))
        try update(reader, "UPDATE task SET uid='another-ac18' WHERE seq=18")
        let conflict = try AppWriterTests.failure {
          try writer.perform(
            .linkTask(AppTaskLinkForm(task: source, target: picked)),
            workspace: "acme")
        }
        #expect(conflict.code == .conflict)
        let document = try #require(
          try reader.relationshipOptions(workspace: "acme").documents.first {
            $0.reference == "doc:order-contract"
          })
        try update(
          reader, "UPDATE doc SET uid='another-order-contract' WHERE slug='order-contract'")
        let documentConflict = try AppWriterTests.failure {
          try writer.perform(
            .linkTask(
              AppTaskLinkForm(task: source, target: AppRelationshipTarget(document: document))),
            workspace: "acme")
        }
        #expect(documentConflict.code == .conflict)
        #expect(try read(reader, source.ref) == source)
      }
    }

    @Test func writesRefuseAForeignClaimAndAReplacedSource() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        let writer = AppWriter(reader: reader)
        let task = try read(reader, "AC-16")
        let dependency = AppRelationshipTarget(task: try read(reader, "AC-18"))
        try addLink(reader, task, dependency, .cites)
        let removal = try currentRemoval(reader, task.ref)
        let claimed = try read(reader, "AC-12")
        let before = try countChanges(reader)
        let claimFailure = try AppWriterTests.failure {
          try writer.perform(
            .blockTask(
              AppTaskBlockForm(task: claimed, target: dependency, reason: "", followUpDays: nil)),
            workspace: "acme")
        }
        #expect(claimFailure.code == .claimed)

        try update(reader, "UPDATE task SET uid='another-ac16' WHERE seq=16")
        for write in [
          AppWrite.blockTask(
            AppTaskBlockForm(task: task, target: dependency, reason: "", followUpDays: nil)),
          .linkTask(AppTaskLinkForm(task: task, target: dependency, relation: .source)),
          .removeTaskLink(removal),
        ] {
          let failure = try AppWriterTests.failure { try writer.perform(write, workspace: "acme") }
          #expect(failure.code == .conflict)
        }
        #expect(try countChanges(reader) == before)
      }
    }

  }

  extension AppWriterRelationshipTests {
    @Test func nativeURLWritesRefusePercentEncodedCredentials() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        let source = try read(reader, "AC-16")
        let url = AppRelationshipTarget(
          kind: .url, text: "https://acme.invalid/?password%3Dfictional-value")
        let before = try countChanges(reader)
        for write in [
          AppWrite.linkTask(AppTaskLinkForm(task: source, target: url)),
          .blockTask(AppTaskBlockForm(task: source, target: url, reason: "", followUpDays: nil)),
        ] {
          let error = try AppWriterTests.failure {
            try AppWriter(reader: reader).perform(write, workspace: "acme")
          }
          #expect(error.code == .invalid)
        }
        #expect(try read(reader, source.ref) == source)
        #expect(try countChanges(reader) == before)
        #expect(!(try logText(scratch)).contains("fictional-value"))
      }
    }

    private func read(_ reader: AppReader, _ ref: String) throws -> AppTask {
      try reader.task(ref, workspace: "acme")
    }

    private func addLink(
      _ reader: AppReader, _ task: AppTask, _ target: AppRelationshipTarget,
      _ relation: AppTaskLinkRelation
    ) throws {
      try AppWriter(reader: reader).perform(
        .linkTask(AppTaskLinkForm(task: task, target: target, relation: relation)),
        workspace: "acme")
    }

    private func currentRemoval(
      _ reader: AppReader, _ ref: String, relation: String = "cites"
    ) throws -> AppTaskLinkRemoval {
      let task = try read(reader, ref)
      let link = try #require(task.links.first { $0.rel == relation && $0.target == "task:AC-18" })
      return try #require(AppTaskLinkRemoval(task: task, link: link))
    }

    private func expectStaleRemoval(_ reader: AppReader, _ removal: AppTaskLinkRemoval) throws {
      let before = try countChanges(reader)
      let service = AppWriterTests.agent(reader, .human(name: "acme"))
      let task = try service.show(removal.task, timeline: true)
      let failure = try AppWriterTests.failure {
        try AppWriter(reader: reader).perform(.removeTaskLink(removal), workspace: "acme")
      }
      #expect(failure.code == .conflict)
      #expect(try countChanges(reader) == before)
      let current = try service.show(removal.task, timeline: true)
      #expect(current.updatedAt == task.updatedAt && current.claimedAt == task.claimedAt)
      #expect(current.timeline?.count == task.timeline?.count)
    }

    private func countChanges(_ reader: AppReader) throws -> Int {
      try reader.environment.db.read { db in
        try #require(try Int.fetchOne(db, sql: "SELECT count(*) FROM change_log"))
      }
    }

    private func update(_ reader: AppReader, _ sql: String) throws {
      try reader.environment.db.write { try $0.database.execute(sql: sql) }
    }

    private func logText(_ scratch: URL) throws -> String {
      try String(
        contentsOf: scratch.appending(path: "silta-home/log/2026-11-16.jsonl"), encoding: .utf8)
    }
    @Test func removalUsesStoredIdentityWhenTwoURLRowsHaveTheSameDisplay() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        try reader.environment.db.write { tx in
          for (id, token) in [("old-one", "a1B2"), ("old-two", "c3D4")] {
            let url =
              "https://acme.invalid/?token=ghp_" + String(repeating: token, count: 9)
              + "%41&other=%FF%67%68%70%5F" + String(repeating: "e5F6", count: 9)
              + "&password%3Dsecond-fixture-value"
            try tx.database.execute(
              sql: """
                INSERT INTO link(uid,workspace_id,from_kind,from_id,rel,to_kind,to_ext,
                  created_by,created_at)
                SELECT ?,workspace_id,'task',id,'cites','url',?,'human:acme',created_at
                FROM task WHERE seq=16
                """, arguments: [id, url])
          }
        }
        let original = try read(reader, "AC-16")
        let urls = original.links.filter { $0.target.hasPrefix("url:https://acme.invalid/") }
        try #require(urls.count == 2)
        #expect(urls[0].target == urls[1].target)
        let remove = try #require(AppTaskLinkRemoval(task: original, link: urls[1]))
        try AppWriter(reader: reader).perform(.removeTaskLink(remove), workspace: "acme")
        let ids = try reader.environment.db.read { db in
          try String.fetchAll(db, sql: "SELECT uid FROM link WHERE uid IN ('old-one','old-two')")
        }
        #expect(ids == ["old-one"])
        let log = try logText(scratch)
        #expect(!log.contains("ghp_") && !log.contains("old-two"))
        let service = AppWriterTests.agent(reader, .human(name: "acme"))
        let details = try service.show("AC-16", timeline: true)
        #expect(details.timeline?.last?.body == "unlinked cites")
        let json = try #require(String(bytes: JSONEncoder().encode(details), encoding: .utf8))
        #expect(!json.contains("old-one") && !json.contains("old-two"))
        #expect(!json.contains("a1B2a1B2") && !json.contains("e5F6e5F6"))
        #expect(!json.contains("second-fixture-value"))
        #expect(details.links.contains { $0.target == urls[0].target })
      }
    }

    @Test func aReusedRelationshipCannotRemoveABlockerOrAPlanAnchor() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        let original = try read(reader, "AC-16")
        try addLink(
          reader, original, AppRelationshipTarget(task: try read(reader, "AC-18")), .cites)
        let removal = try currentRemoval(reader, original.ref)
        let whereLink = """
          WHERE rel='cites' AND from_id=(SELECT id FROM task WHERE seq=16) AND to_kind='task'
          """
        try update(reader, "UPDATE link SET anchor='plan#L1' " + whereLink)
        try expectStaleRemoval(reader, removal)
        try update(reader, "UPDATE link SET anchor=NULL,rel='blocked_by' " + whereLink)
        try expectStaleRemoval(reader, removal)
        let task = try read(reader, original.ref)
        for blocker in task.links where blocker.rel == "blocked_by" {
          #expect(AppTaskLinkRemoval(task: task, link: blocker) == nil)
        }
      }
    }
  }
#endif
