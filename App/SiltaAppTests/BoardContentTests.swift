#if DEBUG
  import Foundation
  @testable import SiltaApp
  import SiltaAppSupport
  import Testing

  @MainActor struct BoardContentTests {
    @Test func attentionUsesAllProposalsAndCountsAReviewQuestionOnce() throws {
      let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: root) }  // cleanup
      let home = root.appending(path: "data")
      try AppV2Fixture.seed(home: home)
      try AppTestCLI.run(
        [
          "--ws", "acme", "comment", "AC-9", "--kind", "question",
          "--to", "human:acme", "-m", "Approve?",
        ], home: home, seed: 315)
      try AppTestCLI.run(
        [
          "--ws", "acme", "comment", "AC-8", "--kind", "question", "--to", "human:acme",
          "-m", "Follow up?",
        ], home: home, seed: 316)
      let reader = try AppReader(
        home: home, user: "acme",
        now: {
          AppV2Fixture.now.addingTimeInterval(16 * 86400)
        })
      let snapshot = try reader.snapshot(workspace: "acme")
      let content = BoardContent(
        snapshot: snapshot, apps: [], filter: BoardFilter(), search: "",
        focus: .needsMe)
      #expect(content.matches.filter { $0.ref == "AC-9" }.count == 1)
      let review = try #require(content.matches.first { $0.ref == "AC-9" })
      #expect(content.signal(review).reason == "Review and answer")
      #expect(snapshot.board.recentlyDone.isEmpty)
      let done = try #require(content.matches.first { $0.ref == "AC-8" })
      #expect(content.signal(done).reason == "Answer question")
      let inspection = try reader.task(done.ref, workspace: "acme")
      #expect(inspection.activity == done.activity)
      #expect(content.matches.filter { $0.status == "proposed" }.count == 3)
      #expect(content.matches.contains { $0.ref == "AC-17" })
      let empty = BoardContent(
        snapshot: snapshot, apps: [], filter: BoardFilter(), search: "absent",
        focus: .needsMe)
      #expect(empty.matches.isEmpty)
      #expect(empty.hiddenMatches == content.matches.count)
    }

    @Test func changedShowsNewDecisionAlongsideWaitingReason() async throws {
      let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: root) }  // cleanup
      let home = root.appending(path: "data")
      try AppV2Fixture.seed(home: home)
      let reader = try AppReader(home: home, user: "acme", now: { AppV2Fixture.now })
      let session = AppReadSession(reader: reader, now: { AppV2Fixture.now })
      let model = AppModel(
        reader: reader,
        load: {
          try session.load(previous: $0, workspace: $1, force: $2)
        })
      model.navigate(to: .board)
      await model.refresh().value
      let visit = try #require(model.boardVisit)
      let before = try reader.task("AC-17", workspace: "acme")
      try AppTestCLI.run(
        ["--ws", "acme", "comment", "AC-17", "--kind", "decision", "-m", "Keep the cache"],
        home: home, seed: 319)
      await model.refresh(force: true).value
      let snapshot = try #require(model.visibleData?.snapshot)
      let content = BoardContent(
        snapshot: snapshot, apps: [], filter: BoardFilter(), search: "",
        focus: .changed, changed: [before.storedUID])
      let row = try #require(content.matches.first)
      let signal = content.signal(row)
      #expect(signal.blocker?.contains("AC-19") == true)
      #expect(signal.excerpt == "Decision · Keep the cache")
      #expect(signal.reason == "Ready to unblock")
      let inspector = try reader.task(row.ref, workspace: "acme")
      #expect(row.activity == inspector.activity)
      model.displayed(row, during: visit)
      model.displayed(before, during: visit)
      #expect(model.visits.changed(row.storedUID, row.activity.version))
      model.navigate(to: .mywork)
      model.navigate(to: .board)
      #expect(!model.visits.changed(row.storedUID, row.activity.version))
    }

    @Test func lanesFilterAppsAndKeepProposalsOptional() throws {
      try fixture { snapshot in
        let ordinary = BoardContent(snapshot: snapshot, apps: [], filter: BoardFilter(), search: "")
        #expect(ordinary.lanes.map { $0.tasks.count } == [3, 2, 1, 1, 3, 4])
        let mobile = BoardContent(
          snapshot: snapshot, apps: [], filter: BoardFilter(app: "acme-mobile", proposals: true),
          search: "")
        #expect(mobile.lanes.map { $0.tasks.count } == [0, 2, 1, 0, 1, 2])
        #expect(mobile.lanes[4].tasks.contains { $0.ref == "AC-22" && $0.status == "proposed" })
        #expect(mobile.lanes.flatMap(\.tasks).allSatisfy { $0.app == "acme-mobile" })
      }
    }

    @Test func searchFindsCanonicalRefsAndTitlesAndQuestionMarkers() throws {
      try fixture { snapshot in
        let content = BoardContent(
          snapshot: snapshot, apps: [], filter: BoardFilter(proposals: true), search: "ac-12")
        #expect(content.lanes.flatMap(\.tasks).map(\.ref) == ["AC-12"])
        #expect(content.questions == ["AC-12"])
        let colliding = BoardContent(
          snapshot: snapshot, apps: [], filter: BoardFilter(proposals: true), search: "AC-1")
        #expect(colliding.lanes.flatMap(\.tasks).isEmpty)
        let title = BoardContent(
          snapshot: snapshot, apps: [], filter: BoardFilter(), search: "ORDER HISTORY")
        #expect(title.lanes.flatMap(\.tasks).map(\.ref) == ["AC-15"])
      }
    }

    @Test func omittedQuestionsKeepEveryAnswerWithoutExtraReadCommands() throws {
      let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: root) }  // cleanup
      let home = root.appending(path: "data")
      try AppV2Fixture.seed(home: home)
      for index in 0..<11 {
        try AppTestCLI.run(
          [
            "--ws", "acme", "comment", "AC-12", "--kind", "question",
            "--to", "human:acme", "-m", "Acme question",
          ], home: home, seed: 200 + index)
      }
      try AppTestCLI.run(
        [
          "--ws", "acme", "comment", "AC-14", "--kind", "question",
          "--to", "human:acme", "-m", "Acme omitted question",
        ], home: home, seed: 211)
      let reader = try AppReader(home: home, user: "acme", now: { AppV2Fixture.now })
      let snapshot = try reader.snapshot(workspace: "acme")
      #expect(snapshot.work.items.count == 12 && snapshot.work.remaining > 0)
      #expect(!snapshot.work.items.contains { $0.task == "AC-14" })
      let content = BoardContent(snapshot: snapshot, apps: [], filter: BoardFilter(), search: "")
      #expect(content.questions.contains("AC-14"))
      #expect(
        content.answers(for: "AC-14", reader: reader, workspace: "acme")
          .contains { $0.command.title == "Answer question" })
      let actions = content.answers(for: "AC-12", reader: reader, workspace: "acme")
      let commands = actions.map(\.command)
      #expect(commands.filter { $0.title == "Answer question" }.count == 12)
      #expect(commands.allSatisfy { $0.title == "Answer question" })
      #expect(Set(commands.map(\.text)).count == commands.count)
    }

    @Test func taskPresentationUsesRecordedActorsProgressAndRelativeTime() throws {
      try fixture { snapshot in
        let question = try #require(snapshot.board.doing.first { $0.ref == "AC-12" })
        let other = try #require(snapshot.board.doing.first { $0.ref == "AC-14" })
        let review = try #require(snapshot.board.review.first)
        #expect(
          TaskPresentation.progress(question.steps, revision: question.planRevision)
            == "step 2 of 4 · revision 1")
        #expect(TaskPresentation.progress([], revision: 3) == "revision 3")
        #expect(TaskPresentation.claimant(question.claimedBy) == "Claude · session fixture")
        #expect(TaskPresentation.claimant("human:acme") == "acme")
        #expect(TaskPresentation.claimant(nil) == "—")
        #expect(TaskPresentation.claimant("agent:other:session") == "agent:other:session")
        #expect(
          TaskPresentation.cardMetadata(question, asked: true, now: AppV2Fixture.now) == "Asked you"
        )
        #expect(
          TaskPresentation.cardMetadata(
            question, asked: true, questionAuthor: "human:reviewer", now: AppV2Fixture.now)
            == "reviewer · asked you")
        #expect(
          TaskPresentation.cardMetadata(
            question, asked: true, questionAuthor: "agent:claude:fixture", now: AppV2Fixture.now)
            == "Claude · asked you")
        #expect(
          TaskPresentation.cardMetadata(other, asked: false, now: AppV2Fixture.now)
            == "Codex · claim expired · idle 3 h")
        #expect(
          TaskPresentation.cardMetadata(review, asked: false, now: AppV2Fixture.now)
            == "Codex · waiting for your review")
      }
    }

    private func fixture(_ body: (AppSnapshot) throws -> Void) throws {
      let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: root) }  // cleanup
      let home = root.appending(path: "data")
      try AppV2Fixture.seed(home: home)
      let reader = try AppReader(home: home, user: "acme", now: { AppV2Fixture.now })
      try body(reader.snapshot(workspace: "acme"))
    }
  }
#endif
