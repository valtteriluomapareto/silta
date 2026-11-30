import Foundation
import GRDB

/// The original native task and the kind and identity selected in its relationship form.
package struct TaskRelationshipScope: Sendable {
  let sourceUID: String
  let kind: String
  let targetUID: String?

  package init(sourceUID: String, kind: String, targetUID: String?) {
    self.sourceUID = sourceUID
    self.kind = kind
    self.targetUID = targetUID
  }

  func authorizeLink(_ relation: String, actor: ActorID, command: String) throws {
    _ = try actor.requireHuman(command: command)
    guard TaskRelationshipLink.relations.contains(relation),
      TaskRelationshipLink.kinds.contains(kind)
    else {
      throw TaskError.invalid("Choose a task, document or URL with cites, relates or source.")
    }
  }

  func authorizeBlock(_ input: TaskBlock, actor: ActorID, command: String) throws {
    _ = try actor.requireHuman(command: command)
    guard input.off.isEmpty, !input.allowSecret else {
      throw TaskError.invalid("Add one blocker from the native form.")
    }
  }

  func check(_ source: TaskDetails, targets: [TaskLinkTarget], in db: Database) throws {
    guard source.uid.utf8.elementsEqual(sourceUID.utf8) else { throw TaskError.edited(source.ref) }
    guard targets.count == 1, let target = targets.first, target.kind == kind,
      target.anchor == nil
    else { throw TaskError.invalid("Choose a reference matching the selected target type.") }
    if kind == "url", let external = target.external {
      guard let decoded = external.removingPercentEncoding else {
        throw TaskError.invalid("Use a URL with valid percent escapes.")
      }
      guard decoded == external || SecretGuard.matches(in: decoded).isEmpty else {
        throw TaskError.invalid("Use a URL without credentials.")
      }
    }
    if let targetUID {
      let resolved = try TaskRelationshipLink.targetUID(kind, id: target.id, in: db)
      guard let resolved, resolved.utf8.elementsEqual(targetUID.utf8)
      else { throw TaskError.edited(source.ref) }
    }
  }
}

/// A private removal snapshot. Neither the identity nor the target bytes are rendered.
package struct TaskRelationshipLink: Equatable, Sendable {
  static let relations = ["cites", "relates", "source"]
  static let kinds = ["task", "doc", "url"]

  let uid: String
  let relation: String
  let kind: String
  let target: Data

  static func capture(_ row: Row, in db: Database) throws -> Self? {
    let relation: String = row["rel"]
    let kind: String = row["to_kind"]
    guard relations.contains(relation), kinds.contains(kind), row["anchor"] as String? == nil
    else { return nil }
    let value =
      try kind == "url" ? row["to_ext"] as String? : targetUID(kind, id: row["to_id"], in: db)
    guard let value else { return nil }
    return Self(uid: row["uid"], relation: relation, kind: kind, target: Data(value.utf8))
  }

  static func targetUID(_ kind: String, id: Int64?, in db: Database) throws -> String? {
    guard kind == "task" || kind == "doc", let id else { return nil }
    return try String.fetchOne(db, sql: "SELECT uid FROM \(kind) WHERE id=?", arguments: [id])
  }
}

/// Current document and known external-party choices for the native relationship form.
package struct TaskRelationshipOptions: Sendable {
  package struct Document: Sendable {
    package let reference: String
    package let title: String
    package let uid: String
  }

  package let documents: [Document]
  package let parties: [String]
}

extension TaskService {
  package func relationshipOptions(includingDocuments: Bool, includingParties: Bool) throws
    -> TaskRelationshipOptions
  {
    let workspace = try selected()
    return try environment.db.read { db in
      let id = try Self.workspaceID(workspace, in: db)
      let docs = try includingDocuments ? Self.relationshipDocuments(workspace: id, in: db) : []
      let parties = try includingParties ? Self.knownParties(workspace: id, in: db) : []
      let partyReferences = parties.sorted().map { "ext:" + $0 }
      return TaskRelationshipOptions(documents: docs, parties: partyReferences)
    }
  }

  private static func relationshipDocuments(workspace: Int64, in db: Database) throws
    -> [TaskRelationshipOptions.Document]
  {
    try Row.fetchAll(
      db,
      sql: """
        SELECT uid,slug,title FROM doc
        WHERE workspace_id=? AND current_rev IS NOT NULL AND archived=0
        ORDER BY slug
        """, arguments: [workspace]
    ).compactMap { row -> TaskRelationshipOptions.Document? in
      let ref = "doc:" + (row["slug"] as String)
      guard DocService.safeReference(ref) else { return nil }
      return .init(
        reference: ref, title: DocService.preview(row["title"]), uid: row["uid"])
    }
  }

  /// Removes the selected native relationship, with a fresh check of the entire row.
  package func removeRelationship(_ ref: String, sourceUID: String, link: TaskRelationshipLink)
    throws
  {
    let workspace = try selected()
    _ = try environment.actor.requireHuman(
      command: scopedCommand("silta task show " + shellWord(ref), workspace: workspace))
    let at = environment.clock.now()
    try environment.db.write { tx in
      let db = tx.database
      let task = try Self.lookup(ref, workspace: workspace, in: db)
      guard task.uid.utf8.elementsEqual(sourceUID.utf8) else { throw TaskError.edited(ref) }
      try validateClaim(task, workspace: workspace, at: at)
      guard
        let row = try Row.fetchOne(
          db,
          sql: """
            SELECT * FROM link WHERE workspace_id=? AND from_kind='task' AND from_id=? AND uid=?
            """, arguments: [task.workspaceID, task.id, link.uid]),
        try TaskRelationshipLink.capture(row, in: db) == link
      else { throw TaskError.edited(ref) }
      let rowID: Int64 = row["id"]
      try db.execute(sql: "DELETE FROM link WHERE id=?", arguments: [rowID])
      try refreshLinkTask(task, at: at, in: tx)
      try changed(task.id, kind: "field", body: "unlinked " + link.relation, at: at, in: tx)
    }
  }
}
