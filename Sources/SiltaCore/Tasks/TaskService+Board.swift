package import Foundation
import GRDB

/// Activity metadata for a local viewer. Never serialized as part of task output.
package struct TaskHighlights: Sendable {
  package var event: TaskEvent?
  package var eventID: Int64?
  package var post: CommentDetails?
  package var handoff: CommentDetails?
  package var submission: TaskEvent?
  package init() {}
}

extension TaskService {
  /// One snapshot for cards, latest activity and all questions, independent of inbox limits.
  package func board(at date: Date) throws -> (
    tasks: [(TaskDetails, TaskHighlights)], questions: [InboxItem]
  ) {
    let slug = try selected()
    return try environment.db.read { db in
      let id = try Self.workspaceID(slug, in: db)
      let human = environment.human
      let requests = try Self.attention(for: human, workspaceID: id, in: db)
        .filter { $0.kind == "question" }
      let questions = requests.map { inboxItem($0, actor: human, workspace: slug) }
      let asked = Set(requests.map { $0.task.id })
      let cutoff = date.addingTimeInterval(-7 * 86400)
      let tasks = try Row.fetchAll(
        db,
        sql: Self.query + """
          \nWHERE task.workspace_id=? AND task.external_ref IS NULL
          ORDER BY task.priority,task.seq
          """, arguments: [id]
      ).compactMap { row -> TaskDetails? in
        let value = TaskDetails(row: row)
        if !asked.contains(value.id) {
          if value.status == "dropped" { return nil }
          if value.status == "done", let stamp = value.closedAt, let closed = utcInstant(stamp),
            closed < cutoff || closed > date
          {
            return nil
          }
        }
        var task = try Self.decorate(value, at: date, in: db)
        guard !task.archived || asked.contains(task.id) else { return nil }
        try Self.resume(&task, in: db)
        return task
      }
      let activity = try Self.highlights(tasks, in: db)
      return (tasks.map { ($0, activity[$0.id] ?? TaskHighlights()) }, questions)
    }
  }

  /// Rank ids before fetching bodies. Only numeric database ids enter the scope, so a
  /// workspace larger than SQLite's host parameter limit still needs two queries.
  static func highlights(_ tasks: [TaskDetails], in db: Database) throws -> [Int64: TaskHighlights]
  {
    guard !tasks.isEmpty else { return [:] }
    let ids = tasks.map { String($0.id) }.joined(separator: ",")
    var result: [Int64: TaskHighlights] = [:]
    let events = try Row.fetchAll(
      db,
      sql: """
        WITH ranked AS (
          SELECT id, row_number() OVER (PARTITION BY task_id ORDER BY created_at DESC,id DESC) AS n,
            max(CASE WHEN kind='status' AND body='review' THEN id END)
              OVER (PARTITION BY task_id) AS submission
          FROM task_event WHERE task_id IN (\(ids)) AND kind<>'secret_redacted'
            AND (kind<>'field' OR body IS NULL OR instr(body,?)<>1)
        )
        SELECT e.id,e.task_id,e.kind,e.actor,e.created_at,n,e.id=submission AS submitted
        FROM ranked JOIN task_event e USING(id) WHERE n=1 OR e.id=submission
        """, arguments: [referenceHintMarker])
    for row in events {
      let id: Int64 = row["task_id"]
      let event = TaskEvent(
        kind: row["kind"], actor: row["actor"], body: nil, at: row["created_at"])
      if (row["submitted"] as Bool?) == true {
        result[id, default: TaskHighlights()].submission = event
      }
      if (row["n"] as Int) == 1 {
        result[id, default: TaskHighlights()].event = event
        result[id]?.eventID = row["id"]
      }
    }
    try addPosts(tasks, ids: ids, to: &result, in: db)
    return result
  }

  /// As in discussion(), only the newest handoff thread can stay visible after resolution.
  private static func addPosts(
    _ tasks: [TaskDetails], ids: String, to result: inout [Int64: TaskHighlights], in db: Database
  ) throws {
    let refs = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0.ref) })
    let posts = try Row.fetchAll(
      db,
      sql: """
        WITH live AS (
          SELECT id,task_id,thread_id,created_at,
            first_value(CASE WHEN kind='handoff' THEN id END) OVER
              (PARTITION BY task_id ORDER BY kind='handoff' DESC,created_at DESC,id DESC) AS handoff
          FROM comment WHERE task_id IN (\(ids)) AND deleted_at IS NULL
        ), ranked AS (
          SELECT l.id,l.handoff,row_number() OVER
            (PARTITION BY l.task_id ORDER BY l.created_at DESC,l.id DESC) AS n
          FROM live l JOIN comment root ON root.id=coalesce(l.thread_id,l.id)
          WHERE root.resolved_at IS NULL OR root.id=l.handoff
        )
        \(commentQuery) JOIN ranked ON ranked.id=c.id WHERE n=1 OR c.id=ranked.handoff
        ORDER BY c.created_at,c.id
        """)
    for row in posts {
      let id: Int64 = row["task_id"]
      guard let ref = refs[id] else { throw StorageError.corrupt }
      let post = CommentDetails(row: row, task: ref)
      result[id, default: TaskHighlights()].post = post
      if post.kind == "handoff" { result[id]?.handoff = post }
    }
  }
}
