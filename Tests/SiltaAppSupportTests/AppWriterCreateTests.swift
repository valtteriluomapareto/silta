#if DEBUG
  import Foundation
  import GRDB
  @testable import SiltaAppSupport
  @testable import SiltaCore
  import SiltaTestSupport
  import Testing

  /// The New Task sheet's write: a human's task goes straight to todo, never started.
  @Suite(.blockingTestWork)
  struct AppWriterCreateTests {
    @Test func aNewTaskLandsInTodoWithEveryField() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        var new = AppNewTask(title: "Show delivery time on the order page")
        new.description = "Customers keep asking when an order arrives."
        new.acceptance = "- The order page shows the estimated delivery day."
        new.app = "acme-web"
        new.parent = "AC-15"
        new.priority = 1
        let receipt = try #require(
          try AppWriter(reader: reader).perform(.createTask(new), workspace: "acme"))
        guard case .createdTask(let ref) = receipt else {
          Issue.record("Expected a created task reference")
          return
        }
        let task = try reader.task(ref, workspace: "acme")
        #expect(task.status == "todo" && task.createdBy == "human:acme")
        #expect(task.title == new.title && task.description == new.description)
        #expect(task.acceptance == new.acceptance)
        #expect(task.app == "acme-web" && task.parent == "AC-15" && task.priority == 1)
        #expect(task.claimedBy == nil && task.worktree == nil)
        let log = try String(
          contentsOf: scratch.appending(path: "silta-home/log/2026-11-16.jsonl"), encoding: .utf8)
        #expect(log.contains("\"command\":\"app add\"") && !log.contains("delivery"))
      }
    }

    @Test func aSecretInTheAcceptanceIsRefusedAndNothingIsCreated() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        let before = try reader.snapshot(workspace: "acme").board.todo.count
        var new = AppNewTask(title: "Rotate the key")
        new.acceptance = "Uses ghp_" + String(repeating: "a1B2", count: 9)
        let refused = try AppWriterTests.failure {
          try AppWriter(reader: reader).perform(.createTask(new), workspace: "acme")
        }
        #expect(refused.code == .invalid)
        #expect(try reader.snapshot(workspace: "acme").board.todo.count == before)
      }
    }

    @Test func startingIsLeftToAnAgentSession() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        var draft = TaskDraft(title: "Claim it now")
        draft.start = true
        #expect(throws: TaskError.self) {
          try AppWriterTests.agent(reader, .human(name: "acme")).addUnstarted(draft)
        }
      }
    }

    @Test func aSubtaskInheritsItsParentsApp() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        var new = AppNewTask(title: "Order history filters")
        new.parent = "AC-15"
        let receipt = try #require(
          try AppWriter(reader: reader).perform(.createTask(new), workspace: "acme"))
        guard case .createdTask(let ref) = receipt else {
          Issue.record("Expected a created task reference")
          return
        }
        #expect(try reader.task(ref, workspace: "acme").app == "acme-web")
      }
    }

    @Test func creationCannotRebindPickedAppOrParentIdentities() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        let writer = AppWriter(reader: reader)
        let parent = try reader.task("AC-15", workspace: "acme")
        let app = try #require(
          try reader.workspaceMap(workspace: "acme").apps.first { $0.slug == "acme-web" })
        var new = AppNewTask(title: "Order history filters")
        new.parent = parent.ref
        new.app = app.slug
        let before = try reader.snapshot(workspace: "acme").board.todo.count
        for (request, sql) in [
          (
            new.keepingCreationChoices(app: app, parent: nil),
            "UPDATE app SET uid='replacement-app' WHERE slug='acme-web'"
          ),
          (
            new.keepingCreationChoices(app: nil, parent: parent),
            "UPDATE task SET uid='replacement-parent' WHERE seq=15"
          ),
        ] {
          try reader.environment.db.write { try $0.database.execute(sql: sql) }
          let error = try AppWriterTests.failure {
            try writer.perform(.createTask(request), workspace: "acme")
          }
          #expect(error.code == .conflict)
          #expect(try reader.snapshot(workspace: "acme").board.todo.count == before)
        }
        new.app = "none"
        let receipt = try writer.perform(.createTask(new), workspace: "acme")
        guard case .createdTask(let ref) = receipt else {
          Issue.record("Expected a created task reference")
          return
        }
        let task = try reader.task(ref, workspace: "acme")
        #expect(task.parent == parent.ref && task.app == nil)
      }
    }

    @Test func anExplicitNoAppChoiceDiffersFromALegacyAppNamedNone() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        try reader.environment.db.write {
          try $0.database.execute(sql: "UPDATE app SET slug='none' WHERE slug='acme-mobile'")
        }
        let legacy = try #require(
          try reader.workspaceMap(workspace: "acme").apps.first { $0.slug == "none" })
        let parent = try reader.task("AC-15", workspace: "acme")
        var new = AppNewTask(title: "Create a child task")
        new.parent = parent.ref
        let writer = AppWriter(reader: reader)
        let choices: [(String?, Bool, String?)] = [
          (nil, false, parent.app), (nil, true, nil), (legacy.slug, false, legacy.slug),
        ]
        for (app, skipInheritance, expected) in choices {
          new.app = app
          new.createsWithoutApp = skipInheritance
          let request = new.keepingCreationChoices(app: app == nil ? nil : legacy, parent: parent)
          let receipt = try writer.perform(.createTask(request), workspace: "acme")
          guard case .createdTask(let ref) = receipt else {
            Issue.record("Expected a created task reference")
            return
          }
          let task = try reader.task(ref, workspace: "acme")
          #expect(task.parent == parent.ref && task.app == expected)
        }
      }
    }

    @Test func anUnknownAppIsRefused() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppWriterTests.reader(scratch)
        var new = AppNewTask(title: "Somewhere else")
        new.app = "acme-desktop"
        let refused = try AppWriterTests.failure {
          try AppWriter(reader: reader).perform(.createTask(new), workspace: "acme")
        }
        #expect(refused.code == .notFound || refused.code == .invalid)
        #expect(try reader.snapshot(workspace: "acme").board.todo.count == 4)
      }
    }
  }
#endif
