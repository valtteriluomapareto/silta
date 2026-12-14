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
    let activity = TaskActivity(task, highlights)
    at = activity.at
    kind = activity.kind
    comment = activity.comment
    text = activity.text
    let stamp = highlights.event?.at ?? task.createdAt
    let waiting = task.waiting
    version = [
      String(highlights.eventID ?? 0), stamp, highlights.post?.ref ?? "",
      highlights.post?.createdAt ?? "", task.status, String(task.planRev),
      waiting?.ready == true ? "ready" : "", waiting?.dropped.joined(separator: ",") ?? "",
    ]
    .joined(separator: "|")
  }
}
