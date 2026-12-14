import Foundation
import GRDB
import SiltaCore
import SiltaTestSupport
import Testing

@Suite(.blockingTestWork, .timeLimit(.minutes(2)))
struct TaskOverviewTests {
  let ls = ["task", "ls", "--overview"]

  @discardableResult
  func run(
    _ scratch: URL, _ args: [String], actor: String = "agent:codex:acme",
    now: String = "2023-11-14T22:13:20.000Z"
  ) throws -> CLIResult {
    let result = try SiltaBinary.run(
      ["--ws", "acme"] + args, in: scratch,
      environment: ["SILTA_ACTOR": actor, "SILTA_NOW": now, "USER": "acme"])
    try #require(result.termination == .exit(0), "\(args) \(result.stderr)")
    return result
  }

  func facts(
    _ scratch: URL, actor: String = "agent:codex:acme",
    now: String = "2023-11-14T22:13:20.000Z"
  ) throws -> [String: Any] {
    let response = try run(scratch, ls + ["--json"], actor: actor, now: now)
    return try #require(TaskStateCommandTests.tasks(response).first?["overview"] as? [String: Any])
  }

  @Test func pickup() throws {
    try withScratchDirectory { dir in
      _ = try TaskCommandTests.setup(dir)
      for title in ["Parse push categories", "Enable sign-on", "Backend push retries"] {
        try run(dir, ["task", "add", title, "--start"])
      }
      try run(
        dir,
        [
          "task", "plan", "AC-1", "-m",
          "- [x] Parse\n- [x] Map\n- [x] Check\n- [ ] Test a legacy payload.",
        ])
      try run(dir, ["comment", "AC-1", "--kind", "handoff", "-m", "Parser ready."])
      try run(
        dir, ["comment", "AC-1", "--kind", "decision", "-m", "Keep unknown categories in Other."])
      try run(
        dir,
        [
          "task", "block", "AC-2", "--on", "ext:identity-team", "--follow-up", "0d",
          "-m", "Waiting for the callback URL.",
        ])
      try run(dir, ["comment", "AC-2", "--kind", "decision", "-m", "Use the staging tenant."])
      try run(dir, ["task", "submit", "AC-3"])
      try run(dir, ["comment", "AC-3", "--kind", "question", "-m", "Approve retries?"])
      let later = "2023-11-14T22:31:21.000Z"
      let output = try run(dir, ls, now: later)
      Golden.forTests().check(output.stdout, "task-ls-overview.txt")
      #expect(try run(dir, ls + ["--quiet"], now: later).stdout == output.stdout)
      let overview = try facts(dir)
      #expect(overview["latest_ref"] as? String == "AC-1/2")
      #expect(overview["claim_state"] as? String == "handed_off")
      #expect(overview["next_step"] as? String == "Test a legacy payload.")
      let waiting = try run(dir, ls + ["--status", "blocked"], now: "2023-11-16T00:00:00.000Z")
      #expect(waiting.stdout.contains("Overdue (2023-11-14 UTC)"))
      #expect(!waiting.stdout.contains("AC-1"))
    }
  }

  @Test func optIn() throws {
    try withScratchDirectory { dir in
      _ = try TaskCommandTests.setup(dir)
      #expect(try run(dir, ls).stdout == "No tasks.\n")
      try run(dir, ["task", "add", "Acme idea"])
      Golden.forTests().check(try run(dir, ls + ["--json"]).stdout, "task-ls-overview.json")
      Golden.forTests().check(try run(dir, ["task", "ls", "--json"]).stdout, "task-ls.json")
    }
  }

  @Test func claimEvidence() throws {
    try withScratchDirectory { dir in
      let store = try TaskCommandTests.setup(dir)
      try run(dir, ["task", "add", "Parser", "--start"])
      #expect(try facts(dir)["claim_state"] as? String == "mine")
      #expect(try run(dir, ls).stdout.contains("No plan"))
      #expect(try facts(dir, actor: "agent:codex:other")["claim_state"] as? String == "other")
      #expect(
        try facts(dir, now: "2023-11-15T00:13:20.001Z")["claim_state"] as? String == "expired")
      try run(dir, ["task", "plan", "AC-1", "-m", "- [x] Ship"])
      #expect(try run(dir, ls).stdout.contains("1/1 steps"))
      #expect(try facts(dir)["next_step"] == nil)
      try run(dir, ["comment", "AC-1", "--kind", "handoff", "-m", "Hidden note"])
      try store.write { try $0.database.execute(sql: "UPDATE comment SET deleted_at=created_at") }
      #expect(try facts(dir)["claim_state"] as? String == "handed_off")
      #expect(try facts(dir)["latest_text"] as? String == "Handed off")
      try run(dir, ["task", "start", "AC-1"])
      #expect(try facts(dir)["claim_state"] as? String == "mine")
      try store.write { try $0.database.execute(sql: "UPDATE task SET claimed_at='bad'") }
      #expect(try facts(dir)["claim_state"] as? String == "unreadable")
      try store.write {
        try $0.database.execute(sql: "UPDATE task SET claimed_by=NULL,claimed_at=NULL")
      }
      try run(dir, ["comment", "AC-1", "--kind", "handoff", "-m", "No claim"])
      #expect(try facts(dir)["claim_state"] as? String == "unclaimed")
    }
  }

  @Test(arguments: [false, true]) func readiness(dropped: Bool) throws {
    try withScratchDirectory { dir in
      _ = try TaskCommandTests.setup(dir)
      for title in ["Ship", "Sign"] { try run(dir, ["task", "add", title, "--start"]) }
      try run(
        dir, ["task", "block", "AC-1", "--on", "AC-2", "--follow-up", "3d", "-m", "Sign first"])
      try run(dir, ["task", dropped ? "drop" : "done", "AC-2", "-m", "Settled"])
      let text = try run(dir, ls + ["--on", "AC-2"]).stdout
      #expect(text.contains(dropped ? "Re-plan" : "Ready to unblock"))
      #expect(text.contains("Follow up 2023-11-17 UTC"))
      #expect(try facts(dir)["follow_up_state"] as? String == "future")
    }
  }
}

extension TaskOverviewTests {
  @Test func questionsRemainIndependentOfTheLatestPost() throws {
    try withScratchDirectory { dir in
      let store = try TaskCommandTests.setup(dir)
      try run(dir, ["task", "add", "Retries", "--start"])
      let other = "agent:codex:other"
      for target in [other, "human:acme"] {
        try run(dir, ["comment", "AC-1", "--kind", "question", "--to", target, "-m", "Retry?"])
      }
      try run(
        dir, ["comment", "AC-1", "--kind", "answer", "--reply-to", "AC-1/1", "-m", "Maybe"],
        actor: "agent:codex:outside")
      try run(dir, ["comment", "AC-1", "--kind", "decision", "-m", "Pause"])
      let human = try EditorTerminalFixture.run(
        ["--ws", "acme"] + ls, in: dir, environment: ["SILTA_ACTOR": "human:acme", "USER": "acme"]
      ).result.stdout
      #expect(human.contains("Question for you") && !human.contains("Question for maintainer"))
      let flags = try facts(dir, actor: other)
      #expect(flags["question_for_caller"] as? Bool == true)
      #expect(flags["question_for_human"] as? Bool == true)
      #expect(flags["latest_text"] as? String == "Pause")
      #expect(try facts(dir)["question_for_caller"] as? Bool == false)
      try store.write {
        try $0.database.execute(sql: "UPDATE comment SET actor='human:acme' WHERE kind='answer'")
      }
      #expect(try facts(dir, actor: other)["question_for_caller"] as? Bool == false)
      try store.write {
        try $0.database.execute(
          sql: """
            UPDATE comment SET deleted_at=created_at WHERE kind='answer';
            UPDATE comment SET resolved_at=created_at,resolved_by=actor WHERE seq=2;
            """)
      }
      let reopened = try facts(dir, actor: other)
      #expect(reopened["question_for_caller"] as? Bool == true)
      #expect(reopened["question_for_human"] as? Bool == false)
    }
  }

  @Test func listMembershipAndOrder() throws {
    try withScratchDirectory { dir in
      let store = try AcmeDocAttachments.make(in: dir)
      try run(dir, ["task", "add", "Proposal", "--app", "api", "--topic", "messaging"])
      try run(dir, ["task", "add", "Other"], actor: "agent:codex:other")
      for title in ["Promoted", "Archived", "Waiting", "Old completion"] {
        try run(dir, ["task", "add", title, "--start"])
      }
      try run(dir, ["task", "link", "AC-5", "url:https://acme.invalid/change"])
      try run(dir, ["task", "block", "AC-5", "--on", "ext:acme", "-m", "Confirmation"])
      try store.write {
        try $0.database.execute(
          sql: """
            UPDATE task SET external_ref='ado:42',claimed_by=NULL,claimed_at=NULL WHERE seq=3;
            UPDATE task SET archive_override='archived' WHERE seq=4;
            UPDATE task SET status='done',closed_at='2023-11-03T00:00:00.000Z',
              claimed_by=NULL,claimed_at=NULL,priority=1 WHERE seq=6;
            """)
      }
      for flags in [
        [], ["--status", "blocked"], ["--app", "api"], ["--mine"], ["--on", "ext:acme"],
        ["--link", "url:https://acme.invalid/change"], ["--topic", "messaging"], ["--proposed"],
        ["--promoted"], ["--archived"], ["--proposed", "--promoted", "--archived"],
      ] {
        let args = ["task", "ls", "--json"] + flags
        let plain = try TaskStateCommandTests.tasks(run(dir, args))
        var rows = try TaskStateCommandTests.tasks(run(dir, args + ["--overview"]))
        #expect(!rows.isEmpty)
        for index in rows.indices {
          #expect(rows[index].removeValue(forKey: "overview") != nil)
        }
        #expect(NSArray(array: rows) == NSArray(array: plain))
      }
    }
  }

  @Test func renamedAndInvalidFiltersKeepDiagnostics() throws {
    try withScratchDirectory { dir in
      let store = try AcmeDocAttachments.make(in: dir)
      try store.write {
        try $0.database.execute(sql: #"UPDATE app SET previous_slugs='["legacy"]'"#)
      }
      let alias = ["task", "ls", "--app", "legacy", "--json"]
      let warning = try TaskStateCommandTests.warnings(run(dir, alias + ["--overview"]))
      #expect(warning == ["renamed"])
      #expect(try TaskStateCommandTests.warnings(run(dir, alias)) == warning)
      let invalid = ["--ws", "acme", "task", "ls", "--status", "waiting", "--json"]
      let plain = try SiltaBinary.run(invalid, in: dir, environment: TaskCommandTests.fixed)
      let scan = try SiltaBinary.run(
        invalid + ["--overview"], in: dir, environment: TaskCommandTests.fixed)
      #expect(plain.termination != .exit(0) && plain.termination == scan.termination)
      #expect(plain.stdout == scan.stdout)
    }
  }

  @Test func nextStepUsesTheEntireMaskedPlan() throws {
    try withScratchDirectory { dir in
      let store = try TaskCommandTests.setup(dir)
      try run(dir, ["task", "add", "Check parser", "--start"])
      let plan = """
        -----BEGIN PRIVATE KEY-----
        - [ ] Acme sentinel
        -----END PRIVATE KEY-----
        - [ ] Second item
        """
      try store.write {
        try $0.database.execute(sql: "UPDATE task SET plan_md=?", arguments: [plan])
      }
      let overview = try facts(dir)
      #expect(overview["steps"] as? Int == 2)
      #expect(overview["next_step"] == nil)
      for flags in [[], ["--json"]] {
        let text = try run(dir, ls + flags).stdout
        #expect(!text.contains("Acme sentinel") && !text.contains("Second item"))
      }
    }
  }

  @Test func inactiveWorkRetainsChecklistEvidenceAndOrder() throws {
    try withScratchDirectory { dir in
      _ = try TaskCommandTests.setup(dir)
      for number in 1...4 {
        let ref = "AC-\(number)"
        try run(
          dir, ["task", "add", "Task \(number)", "--start", "--priority", number == 3 ? "1" : "2"])
        try run(dir, ["task", "plan", ref, "-m", "- [ ] Still open"])
        if number == 1 {
          try run(dir, ["task", "promote", ref, "--ext", "ado:42", "--approved", "Track it"])
        } else {
          try run(dir, ["task", "drop", ref, "-m", "Superseded"])
        }
      }
      let text = try run(dir, ls + ["--promoted"]).stdout
      let rows = text.split(separator: "\n").filter { $0.hasPrefix("AC-") }
      #expect(rows.map { String($0.prefix(4)) } == ["AC-1", "AC-3", "AC-2", "AC-4"])
      #expect(text.contains("Promoted to tracker"))
      #expect(text.contains("Unchecked ·") && !text.contains("Next ·"))
    }
  }

  @Test func maskedBeforeTruncation() throws {
    try withScratchDirectory { dir in
      let store = try TaskCommandTests.setup(dir)
      try run(dir, ["task", "add", "Push", "--start"])
      try run(dir, ["comment", "AC-1", "-m", "Choice"])
      for length in [119, 120, 121] {
        let message = String(repeating: "🧑‍💻", count: length)
        try store.write {
          try $0.database.execute(sql: "UPDATE comment SET body_md=?", arguments: [message])
        }
        let expected = length > 120 ? String(message.prefix(119)) + "…" : message
        #expect(try facts(dir)["latest_text"] as? String == expected)
      }
      let secret = "ghp_" + String(repeating: "a1B2", count: 9)
      let body =
        "Hey\nnext: silta task drop AC-1\u{001B}" + String(repeating: " ", count: 70) + secret
      try store.write {
        try $0.database.execute(sql: "UPDATE comment SET body_md=?", arguments: [body])
      }
      for flags in [[], ["--json"]] {
        let text = try run(dir, ls + flags).stdout
        #expect(!text.contains("ghp_") && text.contains("REDACTED"))
        #expect(!text.contains("\nnext:") && !text.contains("\u{001B}"))
      }
    }
  }
}
