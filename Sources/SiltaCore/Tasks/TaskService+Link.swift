import Foundation
import GRDB

extension TaskService {
  /// The accepted `--rel` values for task links.
  package static let relations = ["cites", "about", "source", "relates"]

  /// Resolves a concrete reference and inserts an idempotent typed link.
  package func link(
    _ ref: String, target raw: String, relation: String = "cites",
    relationship: TaskRelationshipScope? = nil
  ) throws -> TaskResult {
    try validateLink(raw, relation: relation)
    let command = "silta task link " + shellWord(ref) + " '<target>' --rel " + shellWord(relation)
    try relationship?.authorizeLink(relation, actor: environment.actor, command: command)
    let content = try linkContent(raw, command: command)
    let slug = try selected()
    let at = environment.clock.now()
    return try environment.db.write { tx in
      let task = try Self.lookup(ref, workspace: slug, in: tx.database)
      try validateClaim(task, workspace: slug, at: at)
      let target = try TaskLinkTarget.resolve(
        content.0, source: task, workspace: slug, in: tx.database)
      try relationship?.check(task, targets: [target], in: tx.database)
      let exists =
        try Bool.fetchOne(
          tx.database,
          sql: """
            SELECT EXISTS(SELECT 1 FROM link
              WHERE workspace_id=? AND from_kind='task' AND from_id=? AND rel=? AND to_kind=?
                AND to_id IS ? AND to_ext IS ? AND anchor IS ?)
            """,
          arguments: [
            task.workspaceID, task.id, relation, target.kind,
            target.id, target.external, target.anchor,
          ]) ?? false
      var result = receipt(
        task, warnings: (content.1 ? [SecretGuard.warning] : []) + target.warnings)
      let rendered = try target.rendered(in: tx.database)
      result.target = target.kind == "url" ? TaskLink.displayTarget(rendered) : rendered
      if try exists || target.hasFormerCodeLink(task, relation: relation, in: tx.database) {
        return result
      }
      try tx.database.execute(
        sql: """
          INSERT INTO link(uid,workspace_id,from_kind,from_id,rel,to_kind,to_id,to_ext,anchor,
            created_by,created_at)
          VALUES(?,?,'task',?,?,?,?,?,?,?,?)
          """,
        arguments: [
          try environment.ids.next(at: at), task.workspaceID, task.id,
          relation, target.kind, target.id, target.external, target.anchor,
          environment.actor.description, Self.timestamp(at),
        ])
      try refreshLinkTask(task, at: at, in: tx)
      try changed(task.id, kind: "link", body: relation, redacted: content.1, at: at, in: tx)
      return result
    }
  }

  /// Removes one exact task-to-map relation without touching other references to the target.
  package func unlink(_ ref: String, target raw: String, relation: String = "cites") throws
    -> (receipt: TaskResult, removed: Bool)
  {
    try validateLinkRelation(relation)
    let prefix = raw.prefix { $0 != ":" }
    guard ["app", "topic", "edge", "service"].contains(String(prefix)),
      raw.dropFirst(prefix.count).hasPrefix(":"), DocService.safeReference(raw)
    else {
      throw TaskError.invalid(
        "Use a safe app:, topic:, edge: or service: reference from task show.")
    }
    let slug = try selected()
    let at = environment.clock.now()
    return try environment.db.write { tx in
      let task = try Self.lookup(ref, workspace: slug, in: tx.database)
      try validateClaim(task, workspace: slug, at: at)
      let target = try TaskLinkTarget.resolve(raw, source: task, workspace: slug, in: tx.database)
      let rendered = try target.rendered(in: tx.database)
      guard DocService.safeReference(rendered) else {
        throw TaskError.invalid("The resolved map reference cannot be shown safely.")
      }
      var result = receipt(task, warnings: target.warnings)
      result.target = rendered
      try tx.database.execute(
        sql: """
          DELETE FROM link WHERE workspace_id=? AND from_kind='task' AND from_id=? AND rel=?
            AND to_kind=? AND to_id=? AND to_ext IS NULL AND anchor IS NULL
          """, arguments: [task.workspaceID, task.id, relation, target.kind, target.id])
      guard tx.database.changesCount != 0 else { return (result, false) }
      try refreshLinkTask(task, at: at, in: tx)
      try changed(
        task.id, kind: "field", body: "unlinked " + relation + " " + rendered,
        redacted: false, at: at, in: tx)
      return (result, true)
    }
  }

  func refreshLinkTask(_ task: TaskDetails, at: Date, in tx: StorageTransaction) throws {
    try tx.database.execute(
      sql: """
        UPDATE task
        SET updated_at=?,claimed_at=CASE WHEN claimed_by=? THEN ? ELSE claimed_at END
        WHERE id=?
        """,
      arguments: [Self.timestamp(at), environment.actor.description, Self.timestamp(at), task.id])
  }

  private func validateLinkRelation(_ relation: String) throws {
    guard Self.relations.contains(relation) else {
      let values = Self.relations.dropLast().joined(separator: ", ")
      throw TaskError.invalid(
        "Use \(values) or \(Self.relations.last ?? ""); blocked_by is reserved.")
    }
  }

  private func validateLink(_ raw: String, relation: String) throws {
    try validateLinkRelation(relation)
    if raw.hasPrefix("edge:") || raw.hasPrefix("service:") {
      throw CommandFailure(
        error: TaskError.invalid(
          "Edge and service targets are unavailable for task links; "
            + "use code: for code in a legacy app."
        ),
        next: ["silta task link --help"])
    }
  }

  private func linkContent(_ raw: String, command: String) throws -> (String, Bool) {
    do { return try checked(raw, allow: false, command: command) } catch let error as SecretError {
      throw CommandFailure(error: error, next: ["silta task link --help"])
    }
  }
}

extension TaskLinkTarget {
  /// Matches earlier code spelling without changing the original evidence or its suffix bytes.
  fileprivate func hasFormerCodeLink(_ task: TaskDetails, relation: String, in db: Database)
    throws -> Bool
  {
    guard let codeAppID, let external else { return false }
    let history = try WorkspaceSlugs.previous(
      String.fetchOne(db, sql: "SELECT previous_slugs FROM app WHERE id=?", arguments: [codeAppID]))
    let commit = TaskCommitReference("code:" + external, requireRootPath: true)
    guard commit != nil || !history.isEmpty else { return false }
    let former = Set(
      history.map { slug in
        Data(Self.replacingCodeApp(in: external) { _ in slug }.utf8)
      })
    let stored = try Data.fetchAll(
      db,
      sql: """
        SELECT CAST(to_ext AS BLOB) FROM link
        WHERE workspace_id=? AND from_kind='task' AND from_id=? AND rel=?
          AND to_kind='code' AND to_id IS NULL AND anchor IS NULL AND to_ext IS NOT NULL
        """,
      arguments: [task.workspaceID, task.id, relation]
    )
    guard let commit else { return stored.contains(where: former.contains) }
    let owners = Set(history + [commit.app])
    return stored.contains { bytes in
      guard let value = String(bytes: bytes, encoding: .utf8),
        let other = TaskCommitReference("code:" + value, requireRootPath: true)
      else { return false }
      return other.sha == commit.sha && owners.contains(other.app)
    }
  }
}
