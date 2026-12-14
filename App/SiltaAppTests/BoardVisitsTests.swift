#if DEBUG
  import Foundation
  @testable import SiltaApp
  import SiltaAppSupport
  import Testing

  @MainActor struct BoardVisitsTests {
    @Test func failedRefreshCannotAcknowledgeCachedCards() async throws {
      let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: root) }  // cleanup
      let home = root.appending(path: "data")
      try AppV2Fixture.seed(home: home)
      let reader = try AppReader(home: home, user: "acme", now: { AppV2Fixture.now })
      let model = AppModel(
        reader: reader,
        load: { previous, _, _ in
          if previous?.version == 2 { throw AppLoadFailure(message: "Fixture unavailable") }
          return AppLoadedData(
            workspaces: [], workspace: "acme",
            snapshot: try reader.snapshot(workspace: "acme"), map: nil,
            version: previous == nil ? 1 : 2, checkedAt: AppV2Fixture.now)
        })
      model.navigate(to: .board)
      await model.refresh().value
      let visit = try #require(model.boardVisit)
      try AppTestCLI.run(
        [
          "--ws", "acme", "comment", "AC-12", "--kind", "decision",
          "-m", "New decision",
        ], home: home, seed: 351)
      await model.refresh().value
      let cached = try #require(
        model.visibleData?.snapshot?.board.doing.first { $0.ref == "AC-12" })
      #expect(model.visits.changed(cached.storedUID, cached.activity.version))
      await model.refresh().value
      #expect(model.failure != nil)
      model.displayed(cached, during: visit)
      model.navigate(to: .mywork)
      model.navigate(to: .board)
      #expect(model.boardVisit == nil)
      model.visits.begin("acme", initial: [:])
      #expect(model.visits.changed(cached.storedUID, cached.activity.version))
    }

    @Test func onlyDisplayedVersionsAdvanceOnReturn() throws {
      let suite = UUID().uuidString
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let visits = BoardVisits(defaults: defaults)
      let first = visits.begin("one", initial: ["a": "1", "b": "1"])
      #expect(!visits.changed("a", "1"))
      visits.display("a", "2", visit: first)
      #expect(visits.changed("a", "2"))
      visits.end()
      let next = visits.begin("one", initial: [:])
      #expect(!visits.changed("a", "2"))
      #expect(visits.changed("a", "3"))
      #expect(visits.changed("b", "2"))
      visits.display("a", "3", visit: first)
      visits.display("a", "4", visit: next)
      visits.end()
      _ = visits.begin("two", initial: ["a": "7"])
      #expect(!visits.changed("a", "7"))
      visits.display("a", "5", visit: next)
      visits.end()
      let restored = BoardVisits(defaults: defaults)
      _ = restored.begin("one", initial: [:])
      #expect(!restored.changed("a", "4"))
      #expect(restored.changed("a", "5"))
      #expect(restored.changed("b", "2"))
    }
  }
#endif
