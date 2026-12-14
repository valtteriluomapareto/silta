import Foundation
import GRDB

extension TaskService {
  /// Only the last claim event can release a task. A handoff post by itself cannot.
  static func releases(_ tasks: [TaskDetails], in db: Database) throws -> [Int64: String] {
    let ids = tasks.filter {
      $0.status == "doing" && $0.claimedBy == nil && $0.externalRef == nil
    }.map { String($0.id) }
    guard !ids.isEmpty else { return [:] }
    let rows = try Row.fetchAll(
      db,
      sql: """
        SELECT task_id,body FROM task_event WHERE id IN (
          SELECT max(id) FROM task_event
          WHERE kind='claim' AND task_id IN (\(ids.joined(separator: ","))) GROUP BY task_id
        )
        """)
    var refs: [Int64: String] = [:]
    for row in rows {
      guard let body: String = row["body"], body.hasPrefix("released ") else { continue }
      refs[row["task_id"]] = String(body.dropFirst("released ".count))
    }
    return refs
  }

  func addOverviews(_ tasks: inout [TaskDetails], at date: Date, in db: Database) throws {
    guard !tasks.isEmpty else { return }
    let highlights = try Self.highlights(tasks, in: db)
    let releases = try Self.releases(tasks, in: db)
    let recipients = try Self.questionRecipients(tasks, in: db)
    let caller = environment.actor.description
    let human = environment.human.description
    for index in tasks.indices {
      var task = tasks[index]
      task.resumeAvailable = releases[task.id] != nil
      let activity = TaskActivity(task, highlights[task.id] ?? TaskHighlights())
      let asked = recipients[task.id] ?? []
      task.overview = TaskOverview(
        task, activity: activity, at: date, caller: caller,
        questionForCaller: asked.contains(caller), questionForHuman: asked.contains(human))
      tasks[index] = task
    }
  }

  /// Read just the participants of open threads, independent of which post is newest.
  private static func questionRecipients(_ tasks: [TaskDetails], in db: Database) throws
    -> [Int64: Set<String>]
  {
    let ids = tasks.filter { $0.externalRef == nil }.map { String($0.id) }
    guard !ids.isEmpty else { return [:] }
    let rows = try Row.fetchAll(
      db,
      sql: """
        SELECT q.id,q.task_id,q.mentions,a.actor
        FROM comment q LEFT JOIN comment a ON a.thread_id=q.id AND a.task_id=q.task_id
          AND a.kind='answer' AND a.deleted_at IS NULL
        WHERE q.task_id IN (\(ids.joined(separator: ","))) AND q.kind='question'
          AND q.deleted_at IS NULL AND q.resolved_at IS NULL
        """)
    var recipients: [Int64: Set<String>] = [:]
    for thread in Dictionary(grouping: rows, by: { $0["id"] as Int64 }).values {
      guard let root = thread.first else { continue }
      let mentions = CommentDetails.recipients(root["mentions"])
      let answered = thread.contains { row in
        guard let actor: String = row["actor"] else { return false }
        return CommentDetails.qualifies(actor, for: mentions)
      }
      if !answered { recipients[root["task_id"], default: []].formUnion(mentions) }
    }
    return recipients
  }
}
