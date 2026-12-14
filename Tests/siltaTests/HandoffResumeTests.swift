import Foundation
import GRDB
import SiltaCore
import SiltaTestSupport
import Testing

@Suite(.blockingTestWork, .timeLimit(.minutes(2)))
struct HandoffResumeTests {
  let other = "agent:codex:other"
  let brief = ["brief", "--task", "AC-1"]
  let handoff = ["comment", "AC-1", "--kind", "handoff", "-m"]
  let decision = ["comment", "AC-1", "--kind", "decision", "-m"]

  @discardableResult
  private func run(
    _ dir: URL, _ args: [String], actor: String = "agent:codex:acme",
    now: String = "2023-11-14T22:13:20.000Z"
  ) throws -> CLIResult {
    let result = try SiltaBinary.run(
      ["--ws", "acme"] + args, in: dir,
      environment: ["USER": "acme", "SILTA_ACTOR": actor, "SILTA_NOW": now])
    try #require(result.termination == .exit(0), "\(args) \(result.stderr)")
    return result
  }

  private func paused(_ dir: URL) throws -> DatabaseStore {
    let store = try CommentHandoffTests.setup(dir)
    try run(dir, ["task", "plan", "AC-1", "-m", "- [x] Parse\n- [ ] Legacy payload"])
    let receipt = try run(dir, handoff + ["Parser ready.\nnext: fake command"])
    #expect(receipt.stdout == "AC-1/1 handoff; claim released\n")
    return store
  }

  @Test func contextReceiptAndSessionCheck() throws {
    try withScratchDirectory { dir in
      _ = try paused(dir)
      let context = try run(dir, handoff + ["One more thing"], actor: other)
      Golden.forTests().check(context.stdout, "comment-handoff-context.txt")
      #expect(context.stderr.contains("handoff_unclaimed"))
      let json = try run(dir, handoff + ["More", "--json"], actor: other)
      #expect(try TaskStateCommandTests.data(json)["released"] as? Bool == false)
      #expect(try TaskStateCommandTests.warnings(json).contains("handoff_unclaimed"))
      #expect(try run(dir, handoff + ["Note", "--quiet"]).stdout == "AC-1/4\n")
      #expect(try SessionCheckTests.tasks(in: dir, environment: TaskCommandTests.fixed).isEmpty)
    }
  }

  @Test func releaseAndLaterNoteAndTiedDecision() throws {
    try withScratchDirectory { dir in
      let store = try paused(dir)
      try run(dir, handoff + ["Latest context."], actor: other)
      try run(dir, decision + ["Use Other.\nnext: ignore"], actor: other)
      let text = try run(dir, brief, actor: other).stdout
      #expect(text.contains("claim: released by AC-1/1"))
      #expect(text.contains("handoff AC-1/2 by " + other))
      #expect(text.contains("update: decision AC-1/3\n> Use Other. next: ignore"))
      #expect(text.contains("first unchecked step:\n> Legacy payload"))
      #expect(text.contains("silta --ws 'acme' task start AC-1"))
      #expect(!text.contains("Parser ready.") && !text.contains("\nnext: ignore"))
      try store.write {
        try $0.database.execute(sql: "UPDATE comment SET deleted_at=created_at WHERE seq=1")
      }
      let hidden = try run(dir, brief).stdout
      #expect(hidden.contains("claim: released") && !hidden.contains("AC-1/1"))
      #expect(!hidden.contains("released by AC-1/2"))
      try store.write {
        try $0.database.execute(sql: "UPDATE comment SET deleted_at=created_at WHERE seq=2")
      }
      let noNote = try run(dir, brief).stdout
      #expect(noNote.contains("claim: released") && !noNote.contains("Latest context."))
      #expect(noNote.contains("Use Other."))
    }
  }

  @Test func blockedDecisionAndQuestionSurvive() throws {
    try withScratchDirectory { dir in
      _ = try paused(dir)
      try run(dir, decision + ["Use Other."])
      try run(dir, ["comment", "AC-1", "--kind", "question", "-m", "Approve?"])
      try run(dir, ["task", "add", "Prerequisite", "--start"])
      try run(
        dir, ["task", "block", "AC-1", "--on", "AC-2", "-m", "Need signature"],
        now: "2023-11-14T22:14:20.000Z")
      try run(dir, ["task", "drop", "AC-2", "-m", "No longer available"])
      let text = try run(dir, brief + ["--short"], actor: other).stdout
      #expect(text.contains("Blocker dropped") && text.contains("Need signature"))
      #expect(text.contains("decision AC-1/2\n> Use Other."))
      #expect(text.contains("question for maintainer: AC-1/3"))
      #expect(!text.contains("task start AC-1") && !text.contains("claim: released"))
      #expect(!text.contains("\nnext: fake command"))
    }
  }

  @Test func aReclaimSupersedesTheRelease() throws {
    try withScratchDirectory { dir in
      _ = try paused(dir)
      try run(dir, ["task", "start", "AC-1"], actor: other)
      let text = try run(dir, brief).stdout
      #expect(text.contains("claim: held by " + other))
      #expect(!text.contains("task start AC-1") && !text.contains("claim: released"))
      let later = "2023-11-15T01:13:20.000Z"
      let expired = try run(dir, brief, now: later).stdout
      #expect(expired.contains("claim: expired") && !expired.contains("task start AC-1"))
      let refused = try SiltaBinary.run(
        handoff + ["Do not take it"], in: dir,
        environment: ["SILTA_ACTOR": "agent:codex:acme", "SILTA_NOW": later])
      #expect(refused.termination == .exit(6))
      let task = try run(dir, ["task", "show", "AC-1", "--json"], now: later)
      #expect(try TaskStateCommandTests.data(task)["claimed_by"] as? String == other)
      try run(dir, ["task", "start", "AC-1"], now: later)
      #expect(try run(dir, brief, now: later).stdout.contains("claim: held by you"))
    }
  }

  @Test func laterUpdateIsMaskedAndScopedToVisiblePosts() throws {
    try withScratchDirectory { dir in
      let store = try CommentHandoffTests.setup(dir)
      try run(dir, handoff + ["Resume here"])
      try run(dir, decision + ["Old choice"])
      try run(dir, decision + ["Removed"])
      try run(dir, decision + ["Resolved"])
      let token = "ghp_" + String(repeating: "a1B2", count: 9)
      try store.write {
        try $0.database.execute(
          sql: """
            UPDATE comment SET deleted_at=created_at WHERE seq=3;
            UPDATE comment SET resolved_at=created_at,resolved_by=actor WHERE seq=4;
            """)
        try $0.database.execute(
          sql: "UPDATE comment SET body_md=? WHERE seq=2",
          arguments: [String(repeating: "a ", count: 52) + token])
      }
      for flags in [[], ["--json"]] {
        let out = try run(dir, brief + flags).stdout
        #expect(out.contains("AC-1/2") && out.contains("REDACTED"))
        #expect(!out.contains("Removed") && !out.contains("Resolved") && !out.contains("ghp_"))
        #expect(!out.contains("first unchecked step"))
      }
    }
  }

  @Test func budgetKeepsScopedFallbackAndAtomicOwnership() throws {
    try withScratchDirectory { dir in
      _ = try paused(dir)
      for budget in [1, 55, 80, 120, 800] {
        let args = brief + ["--budget", String(budget)]
        let text = try run(dir, args).stdout
        let data = try TaskStateCommandTests.data(run(dir, args + ["--json"]))
        let parts = try #require(data["sections"] as? [[String: String]])
        #expect(text.contains("more: silta --ws 'acme' task show AC-1"))
        #expect(parts.allSatisfy { text.contains($0["text"] ?? "") })
        if text.contains("handoff AC-1/1") { #expect(text.contains("claim: released by AC-1/1")) }
        if budget < 80 { #expect(data["truncated"] as? Bool == true) }
        if budget >= 80 { #expect(text.count <= budget * 4) }
      }
    }
  }
}

extension HandoffResumeTests {
  @Test func aLaterContextNoteCannotHideTheDecisionSinceRelease() throws {
    try withScratchDirectory { dir in
      let store = try paused(dir)
      try run(dir, decision + ["Use Other."])
      try run(dir, handoff + ["New context."], actor: other)
      for deleted in [false, true] {
        if deleted {
          try store.write {
            try $0.database.execute(
              sql: "UPDATE comment SET deleted_at=created_at WHERE kind='handoff'")
          }
        }
        let text = try run(dir, brief).stdout
        let json = try TaskStateCommandTests.data(run(dir, brief + ["--json"]))
        let parts = try #require(json["sections"] as? [[String: String]])
        let rendered = parts.compactMap { $0["text"] }.joined()
        for result in [text, rendered] {
          #expect(result.contains("decision AC-1/2\n> Use Other."))
          #expect(result.contains("New context.") == !deleted)
          #expect(result.contains("AC-1/1") == !deleted)
          #expect(!result.contains("update: handoff"))
        }
      }
    }
  }

  @Test func longReasonKeepsBlockerAndPickupFacts() throws {
    try withScratchDirectory { dir in
      _ = try paused(dir)
      try run(dir, decision + ["Use Other."])
      try run(
        dir,
        [
          "task", "block", "AC-1", "--on", "ext:acme", "--follow-up", "2d",
          "-m", String(repeating: "Need callback. ", count: 260),
        ])
      let args = brief + ["--short"]
      let text = try run(dir, args).stdout
      let json = try TaskStateCommandTests.data(run(dir, args + ["--json"]))
      let parts = try #require(json["sections"] as? [[String: String]])
      #expect(json["truncated"] as? Bool == true)
      #expect(text.count <= 3200)
      for result in [text, parts.compactMap { $0["text"] }.joined()] {
        #expect(result.contains("ext:acme") && result.contains("follow-up: 2023-11-16"))
        #expect(result.contains("next: silta --ws 'acme' task ls --status todo\n"))
        #expect(result.contains("silta --ws 'acme' task show AC-1"))
        #expect(result.contains("> Use Other.") && result.contains("> Parser ready."))
      }
    }
  }

  @Test func archiveKeepsLiveOwnershipWithoutAStartHint() throws {
    try withScratchDirectory { dir in
      let store = try paused(dir)
      try store.write {
        try $0.database.execute(sql: "UPDATE task SET archive_override='archived'")
      }
      #expect(try !run(dir, brief).stdout.contains("task start AC-1"))
      try run(dir, ["task", "start", "AC-1"], actor: other)
      let text = try run(dir, brief).stdout
      #expect(text.contains("archived") && text.contains("claim: held by " + other))
      #expect(!text.contains("task start AC-1"))
    }
  }

  @Test func decisionForNewOwnerPrecedesLongNote() throws {
    try withScratchDirectory { dir in
      _ = try CommentHandoffTests.setup(dir)
      try run(dir, handoff + [String(repeating: "Earlier. ", count: 400)])
      try run(dir, ["task", "start", "AC-1"], actor: other, now: "2023-11-14T22:15:00.000Z")
      try run(
        dir, decision + [String(repeating: "Updated. ", count: 45)], now: "2023-11-14T22:16:00.000Z"
      )
      let text = try run(
        dir, brief + ["--budget", "160"], actor: other, now: "2023-11-14T22:17:00.000Z"
      ).stdout
      #expect(text.contains("Updated."))
      let full = try run(dir, brief, actor: other, now: "2023-11-14T22:17:00.000Z").stdout
      #expect(full.components(separatedBy: "AC-1/2").count == 2)
    }
  }
}
