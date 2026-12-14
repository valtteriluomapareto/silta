import Foundation
import SiltaCore

/// A displayable update and the identity of the evidence behind it.
public struct AppActivity: Equatable, Sendable {
  /// Event or discussion kind.
  public let kind: String
  /// UTC timestamp of the selected source.
  public let at: String
  /// Masked excerpt source.
  public let text: String
  /// Comment to reveal when the latest update comes from discussion.
  public let comment: String?
  /// Newest visible handoff, which can differ from the claim release.
  public let handoff: String?
  /// Local comparison key with no message bodies or actor names.
  public let version: String

  init(_ task: TaskDetails, _ highlights: TaskHighlights) {
    handoff = highlights.handoff?.ref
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
    let waiting = task.waiting
    version = [
      String(highlights.eventID ?? 0), stamp, highlights.post?.ref ?? "",
      highlights.post?.createdAt ?? "", task.status, String(task.planRev),
      waiting?.ready == true ? "ready" : "", waiting?.dropped.joined(separator: ",") ?? "",
    ]
    .joined(separator: "|")
  }

  private static func summary(_ kind: String, _ task: TaskDetails) -> String {
    switch kind {
    case "plan": "Plan updated"
    case "step": "Plan progress updated"
    case "block": task.waiting?.why ?? "Blockers updated"
    case "unblock": "Unblocked"
    case "claim": task.resumeAvailable ? "Handed off" : "Work started"
    case "discussion": "Discussion updated"
    case "link": "Link added"
    case "field": "Task edited"
    case "status":
      task.status == "review" ? "Submitted for review" : task.result ?? task.status.capitalized
    default: task.description.isEmpty ? "Task created" : task.description
    }
  }
}
