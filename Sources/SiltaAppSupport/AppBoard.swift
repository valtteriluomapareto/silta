/// Board values derived from one task-list read.
public struct AppBoard: Equatable, Sendable {
  /// Current UTC day used for follow-up comparisons.
  public let today: String
  /// Tasks waiting to start or blocked, retaining their original status.
  public let todo: [AppTask]
  /// Open tasks in progress.
  public let doing: [AppTask]
  /// Tasks submitted for review.
  public let review: [AppTask]
  /// Tasks completed in the last seven days.
  public let recentlyDone: [AppTask]
  /// Visible proposals, independent of open counts.
  public let proposals: [AppTask]
  /// All eligible human questions, independent of My work pagination.
  public let questions: [AppAttention]
  /// Tasks outside the overview that still have an unanswered question for this human.
  public let otherQuestions: [AppTask]
  /// Visible local open counts by associated app, including blocked tasks.
  public let appOpenCounts: [String: Int]
}
