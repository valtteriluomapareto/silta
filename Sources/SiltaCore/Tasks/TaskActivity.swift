import Foundation

/// Newest visible update. Discussion wins timestamp ties with its own event.
package struct TaskActivity: Sendable {
  package let kind: String
  package let at: String
  package let text: String
  package let comment: String?

  package init(_ task: TaskDetails, _ highlights: TaskHighlights) {
    let event = highlights.event
    let stamp = event?.at ?? task.createdAt
    if let post = highlights.post, post.createdAt >= stamp {
      at = post.createdAt
      kind = post.kind
      comment = post.ref
      text = SecretGuard.redacted(post.body)
    } else {
      at = stamp
      kind = event?.kind ?? "created"
      comment = nil
      text = SecretGuard.redacted(Self.summary(kind, task))
    }
  }

  private static let labels = [
    "promote": "Promoted to tracker", "plan": "Plan updated", "step": "Plan progress updated",
    "unblock": "Unblocked", "discussion": "Discussion updated", "link": "Link added",
    "field": "Task edited",
  ]

  private static func summary(_ kind: String, _ task: TaskDetails) -> String {
    if let label = labels[kind] { return label }
    return switch kind {
    case "block": task.waiting?.why ?? "Blockers updated"
    case "claim": task.resumeAvailable ? "Handed off" : "Work started"
    case "status":
      task.status == "review" ? "Submitted for review" : task.result ?? task.status.capitalized
    default: task.description.isEmpty ? "Task created" : task.description
    }
  }
}
