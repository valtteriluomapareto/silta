import Foundation
import GRDB

/// The values a human can edit together from the task inspector.
package struct TaskEditFields: Equatable, Sendable {
  package let title: String
  package let description: String
  package let acceptance: String
  package let priority: Int
  package let app: String?
  package let parent: String?

  package init(
    title: String, description: String, acceptance: String, priority: Int, app: String?,
    parent: String?
  ) {
    self.title = title
    self.description = description
    self.acceptance = acceptance
    self.priority = priority
    self.app = app
    self.parent = parent
  }

  init(_ task: TaskDetails) {
    self.init(
      title: task.title, description: task.description, acceptance: task.acceptance,
      priority: task.priority, app: task.app, parent: task.parent)
  }

  package static func == (left: Self, right: Self) -> Bool {
    left.textMatches(right) && left.priority == right.priority
      && left.app == right.app && left.parent == right.parent
  }

  func textMatches(_ other: Self) -> Bool {
    title.utf8.elementsEqual(other.title.utf8)
      && description.utf8.elementsEqual(other.description.utf8)
      && acceptance.utf8.elementsEqual(other.acceptance.utf8)
  }
}

/// A form submission holds the opening task and the identities of changed selections.
package struct TaskFieldEdit: Equatable, Sendable {
  package let ref: String
  let taskUID: String
  let baseline: TaskEditFields
  let fields: TaskEditFields
  let appUID: String?
  let parentUID: String?

  package init(
    ref: String, taskUID: String, baseline: TaskEditFields, fields: TaskEditFields,
    appUID: String?, parentUID: String?
  ) {
    self.ref = ref
    self.taskUID = taskUID
    self.baseline = baseline
    self.fields = fields
    self.appUID = appUID
    self.parentUID = parentUID
  }
}

extension TaskService {
  /// Applies the form's changes in one transaction. Unchanged submissions only read.
  package func editFields(_ edit: TaskFieldEdit) throws -> TaskAppChange? {
    let workspace = try selected()
    let at = environment.clock.now()
    let command = scopedCommand(
      "silta task edit " + shellWord(edit.ref) + " -F <file>", workspace: workspace)
    _ = try environment.actor.requireHuman(command: command)
    if edit.fields == edit.baseline {
      return try environment.db.read { db in
        _ = try fieldEditTask(edit, workspace: workspace, at: at, in: db)
        return nil
      }
    }
    try validateChangedFields(edit, command: command)
    return try environment.db.write { tx in
      let task = try fieldEditTask(edit, workspace: workspace, at: at, in: tx.database)
      let parent = try changedParent(edit, of: task, workspace: workspace, in: tx.database)
      let move = try fieldEditApp(edit, of: task, workspace: workspace, at: at, in: tx.database)
      if !edit.fields.textMatches(edit.baseline) || edit.fields.priority != edit.baseline.priority
        || edit.fields.parent != edit.baseline.parent
      {
        try applyFields(edit, to: task, parent: parent, at: at, in: tx)
      }
      return try move.map { try applyAppEdit($0, at: at, in: tx) }
    }
  }

  private func fieldEditTask(
    _ edit: TaskFieldEdit, workspace: String, at: Date, in db: Database
  ) throws -> TaskDetails {
    let task = try Self.lookup(edit.ref, workspace: workspace, in: db)
    guard task.uid.utf8.elementsEqual(edit.taskUID.utf8), TaskEditFields(task) == edit.baseline
    else { throw TaskError.edited(edit.ref) }
    try validateClaim(task, workspace: workspace, at: at)
    return task
  }

  private func validateChangedFields(_ edit: TaskFieldEdit, command: String) throws {
    let fields = edit.fields
    let old = edit.baseline
    if !fields.title.utf8.elementsEqual(old.title.utf8) { try Self.validateTitle(fields.title) }
    if fields.priority != old.priority { try Self.validatePriority(fields.priority) }
    let texts = [fields.title, fields.description, fields.acceptance]
    let prior = [old.title, old.description, old.acceptance]
    for (text, before) in zip(texts, prior) where !text.utf8.elementsEqual(before.utf8) {
      guard text.utf8.count <= BoundedInput.maximumBodyBytes else {
        throw BodyInputError.tooLarge(BoundedInput.maximumBodyBytes)
      }
      try BoundedInput.requireNoNul(text)
      _ = try checked(text, allow: false, command: command)
    }
  }

  private func changedParent(
    _ edit: TaskFieldEdit, of task: TaskDetails, workspace: String, in db: Database
  ) throws -> Int64? {
    guard let ref = edit.fields.parent, ref != edit.baseline.parent else { return nil }
    let parent = try Self.named("parent") { try Self.lookup(ref, workspace: workspace, in: db) }
    guard let uid = edit.parentUID, parent.uid.utf8.elementsEqual(uid.utf8) else {
      throw TaskError.edited(task.ref)
    }
    try Self.validateParent(parent)
    let cycle = try Bool.fetchOne(
      db,
      sql: """
        WITH RECURSIVE lineage(id) AS (
          SELECT ?
          UNION
          SELECT task.parent_id FROM task JOIN lineage ON task.id=lineage.id
          WHERE task.workspace_id=? AND task.parent_id IS NOT NULL
        )
        SELECT EXISTS(SELECT 1 FROM lineage WHERE id=?)
        """, arguments: [parent.id, task.workspaceID, task.id])
    guard cycle == false else {
      throw TaskError.invalid("A parent cannot be this task or a subtask.")
    }
    return parent.id
  }

  private func fieldEditApp(
    _ edit: TaskFieldEdit, of task: TaskDetails, workspace: String, at: Date, in db: Database
  ) throws -> AppEdit? {
    guard edit.fields.app != edit.baseline.app else { return nil }
    try ensureAppEditAllowed(task, workspace: workspace, at: at)
    let destination = try edit.fields.app.map { try Self.appDestination($0, task: task, in: db) }
    if let destination {
      let current = try String.fetchOne(
        db, sql: "SELECT uid FROM app WHERE id=?",
        arguments: [
          destination.id
        ])
      guard let current, let uid = edit.appUID, current.utf8.elementsEqual(uid.utf8) else {
        throw TaskError.edited(task.ref)
      }
    }
    let move = AppEdit(
      task: task, destination: destination, command: "app edit", approval: nil, warnings: [])
    return move.changed ? move : nil
  }

  private func applyFields(
    _ edit: TaskFieldEdit, to task: TaskDetails, parent: Int64?, at: Date, in tx: StorageTransaction
  ) throws {
    let fields = edit.fields
    let prior = edit.baseline
    try tx.database.execute(
      sql: """
        UPDATE task
        SET title=CASE WHEN ? THEN ? ELSE title END,
          description_md=CASE WHEN ? THEN ? ELSE description_md END,
          acceptance_md=CASE WHEN ? THEN ? ELSE acceptance_md END,
          priority=CASE WHEN ? THEN ? ELSE priority END,
          parent_id=CASE WHEN ? THEN ? ELSE parent_id END,updated_at=?,
          claimed_at=CASE WHEN claimed_by=? THEN ? ELSE claimed_at END
        WHERE id=?
        """,
      arguments: [
        !fields.title.utf8.elementsEqual(prior.title.utf8), fields.title,
        !fields.description.utf8.elementsEqual(prior.description.utf8), fields.description,
        !fields.acceptance.utf8.elementsEqual(prior.acceptance.utf8), fields.acceptance,
        fields.priority != prior.priority, fields.priority,
        fields.parent != prior.parent, parent, Self.timestamp(at),
        environment.actor.description, Self.timestamp(at), task.id,
      ])
    try changed(task.id, kind: "field", body: "edited", at: at, in: tx)
  }
}
