#if DEBUG
  import Foundation
  import GRDB
  @testable import SiltaAppSupport
  @testable import SiltaCore
  import SiltaTestSupport
  import Testing

  @Suite(.blockingTestWork)
  struct BoardActivityTests {
    private static func card(_ reader: AppReader) throws -> AppTask {
      let board = try reader.snapshot(workspace: "acme").board
      return try #require(board.doing.first { $0.ref == "AC-12" })
    }

    @Test func masksLatestTextAndOmitsResolvedQuestionsAndHeartbeatChanges() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppReaderTests.reader(scratch)
        let env = AppReaderTests.writerEnvironment(reader.environment)
        let first = try Self.card(reader)
        try env.db.write { tx in
          try tx.database.execute(
            sql: """
              UPDATE task SET claimed_at='2026-11-16T12:00:00.000Z' WHERE seq=12
              """)
        }
        let heartbeat = try Self.card(reader)
        #expect(heartbeat.claimedAt != first.claimedAt)
        #expect(heartbeat.activity == first.activity)
        let secret = "ghp_" + String(repeating: "a1B2", count: 9)
        try env.db.write { tx in
          try tx.database.execute(
            sql: "UPDATE comment SET body_md=? WHERE kind='question'",
            arguments: ["Check " + secret])
        }
        let masked = try Self.card(reader)
        #expect(masked.activity.text == SecretGuard.redacted("Check " + secret))
        #expect(!masked.activity.text.contains(secret))
        try env.db.write { tx in
          try tx.database.execute(
            sql: """
              UPDATE comment SET resolved_at=created_at, resolved_by=actor WHERE kind='question'
              """)
        }
        let resolved = try Self.card(reader)
        #expect(resolved.activity.comment == nil)
        #expect(resolved.activity.version != first.activity.version)
      }
    }

    @Test func decisionAfterReleaseAndEqualTimeEdits() throws {
      try withScratchDirectory { scratch in
        try AppFixtures.seed(in: scratch)
        let reader = try AppReaderTests.reader(scratch)
        let env = AppReaderTests.writerEnvironment(
          reader.environment, actor: .agent(tool: "claude", session: "fixture"))
        let service = TaskService(environment: env, workspace: "acme")
        _ = try service.comment("AC-12", CommentDraft(body: "Paused", kind: "handoff"))
        let paused = try Self.card(reader)
        _ = try service.comment("AC-12", CommentDraft(body: "Later note", kind: "handoff"))
        _ = try service.comment("AC-12", CommentDraft(body: "Use Other", kind: "decision"))
        let latest = try Self.card(reader)
        let matches = try service.listWithWarnings(TaskFilter(), overview: true).tasks
        let listed = try #require(matches.first { $0.ref == "AC-12" })
        let overview = try #require(listed.overview)
        #expect(listed.resumeAvailable && overview.claimState == .handedOff)
        #expect(overview.latestText == latest.activity.text)
        #expect(overview.latestAt == latest.activity.at)
        #expect(overview.latestRef == latest.activity.comment)
        #expect(overview.questionForHuman)
        #expect(latest.activity.text == "Use Other")
        #expect(latest.activity.at == paused.activity.at)
        #expect(latest.activity.version != paused.activity.version)
        #expect(latest.handedOff == paused.handedOff)
        #expect(latest.activity == (try reader.task("AC-12", workspace: "acme")).activity)
        try env.db.write { tx in
          try tx.database.execute(
            sql: "UPDATE comment SET deleted_at=created_at WHERE kind='decision'")
        }
        #expect(try Self.card(reader).activity.text == "Later note")
        let before = try Self.card(reader)
        try env.db.write { tx in
          try tx.database.execute(
            sql: "UPDATE task SET updated_at='2026-12-01T10:00:00.000Z' WHERE seq=12")
        }
        #expect(try Self.card(reader).activity == before.activity)
      }
    }
  }
#endif
