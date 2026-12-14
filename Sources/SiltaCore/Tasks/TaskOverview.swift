import Foundation

/// A list-only snapshot. Relative time in the terminal uses the same clock as claims.
package struct TaskOverview: Encodable, Sendable {
  package enum Claim: String, Encodable, Sendable {
    case mine, other, expired, unreadable, unclaimed
    case handedOff = "handed_off"
  }

  package enum FollowUp: String, Encodable, Sendable {
    case overdue, today, future, undated
  }

  package let claimState: Claim?
  package let followUpState: FollowUp?
  package let steps: Int
  package let stepsDone: Int
  package let nextStep: String?
  package let latestKind: String
  package let latestAt: String
  package let latestText: String
  package let latestRef: String?
  package let questionForCaller: Bool
  package let questionForHuman: Bool
  package let ageSeconds: Int?

  enum CodingKeys: String, CodingKey {
    case steps
    case stepsDone = "steps_done"
    case nextStep = "next_step"
    case claimState = "claim_state"
    case followUpState = "follow_up_state"
    case latestKind = "latest_kind"
    case latestAt = "latest_at"
    case latestText = "latest_text"
    case latestRef = "latest_ref"
    case questionForCaller = "question_for_caller"
    case questionForHuman = "question_for_human"
  }

  init(
    _ task: TaskDetails, activity: TaskActivity, at date: Date, caller: String,
    questionForCaller: Bool, questionForHuman: Bool
  ) {
    claimState = Self.claim(task, at: date, caller: caller)
    followUpState = Self.followUp(task, at: date)
    let boxes = MarkdownPlan.checkboxes(task.plan)
    steps = boxes.count
    stepsDone = boxes.count(where: \.done)
    nextStep = Self.firstOpenStep(in: task.plan, boxes: boxes)
    latestKind = activity.kind
    latestAt = activity.at
    latestText = Self.excerpt(activity.text)
    latestRef = activity.comment
    ageSeconds = utcInstant(activity.at).map { Int(date.timeIntervalSince($0)) }
    self.questionForCaller = questionForCaller
    self.questionForHuman = questionForHuman
  }

  /// Keep counting the original boxes. A multiline secret can cover an entire label,
  /// in which case there is no safe preview and a later box is not the next step.
  static func firstOpenStep(in plan: String, boxes: [MarkdownPlan.Checkbox]) -> String? {
    guard let box = boxes.first(where: { !$0.done }) else { return nil }
    let masked = SecretGuard.redacted(
      plan, matches: SecretGuard.matches(in: plan), preservingLineFeeds: true)
    let lines = masked.components(separatedBy: "\n")
    guard lines.indices.contains(box.line),
      let visible = MarkdownPlan.checkbox(lines[box.line])
    else { return nil }
    return excerpt(visible.title)
  }

  /// Mask the complete field before limiting it, including credentials across the cutoff.
  package static func excerpt(_ raw: String) -> String {
    let line = HumanText.line(raw)
    let prefix = line.prefix(120)
    return prefix.endIndex == line.endIndex ? line : String(prefix.dropLast()) + "…"
  }

  static func claim(_ task: TaskDetails, at date: Date, caller: String) -> Claim? {
    guard task.externalRef == nil, task.status == "doing" else { return nil }
    guard let holder = task.claimedBy else {
      return task.resumeAvailable ? .handedOff : .unclaimed
    }
    guard let stamp = task.claimedAt,
      let expiry = try? TaskService.claimExpiry(stamp)  // Report corrupt claims separately.
    else { return .unreadable }
    if date >= expiry { return .expired }
    return holder == caller ? .mine : .other
  }

  private static func followUp(_ task: TaskDetails, at date: Date) -> FollowUp? {
    guard task.waiting != nil else { return nil }
    guard let due = task.followUpAt else { return .undated }
    let today = utcDay(date)
    if due == today { return .today }
    return due < today ? .overdue : .future
  }
}
