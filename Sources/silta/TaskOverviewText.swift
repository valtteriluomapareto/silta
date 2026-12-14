import Foundation
import SiltaCore

/// Group only the human-readable list. The service supplies priority order within each group.
struct TaskOverviewText {
  let callerIsMaintainer: Bool

  func render(_ tasks: [TaskDetails], workspace: String?) -> String {
    let groups = Dictionary(grouping: tasks, by: \.status)
    let order = ["doing", "blocked", "review", "todo", "proposed", "done", "dropped"]
    let unknown = groups.keys.filter { !order.contains($0) }.sorted()
    var sections: [String] = []
    var example: String?
    for status in order + unknown {
      guard let matches = groups[status] else { continue }
      if example == nil { example = matches.first?.ref }
      let title = status == "blocked" ? "Waiting" : HumanText.line(status).capitalized
      sections.append(title + "\n" + matches.map(row).joined(separator: "\n"))
    }
    if let example, let workspace {
      let show = workspaceCommand("silta task show " + example, workspace: workspace)
      sections.append("Inspect before acting, e.g. " + show)
    }
    return sections.joined(separator: "\n\n")
  }

  private func quote(_ field: String) -> String {
    TaskOverview.excerpt(field).debugDescription
  }

  private func row(_ task: TaskDetails) -> String {
    guard let facts = task.overview else { return TaskOutput.summary(task) }
    var lines = [headline(task, facts)]
    if let waiting = task.waiting, facts.latestKind != "block" {
      lines.append("Reason · " + quote(waiting.why))
    }
    let kind =
      facts.latestKind == "block" ? "Blocked" : HumanText.line(facts.latestKind).capitalized
    lines.append("\(kind) \(age(facts)) · \(facts.latestText.debugDescription)")
    if let step = facts.nextStep {
      let inactive =
        task.externalRef != nil || task.archived || ["done", "dropped"].contains(task.status)
      lines.append((inactive ? "Unchecked · " : "Next · ") + step.debugDescription)
    }
    return lines.joined(separator: "\n" + String(repeating: " ", count: task.ref.count + 2))
  }

  private func headline(_ task: TaskDetails, _ facts: TaskOverview) -> String {
    var labels = [task.ref + "  " + quote(task.title)]
    if let app = task.app { labels.append(HumanText.line(app)) }
    if let parent = task.parent { labels.append("Parent " + parent) }
    if let tracker = task.externalRef { labels.append("Read-only " + quote(tracker)) }
    if task.archived { labels.append("Archived") }
    if let claim = facts.claimState { labels.append(ownership(claim, task.claimedBy)) }
    if facts.steps > 0 {
      labels.append("\(facts.stepsDone)/\(facts.steps) steps")
    } else if task.status == "doing" {
      labels.append(task.plan.isEmpty ? "No plan" : "No checklist")
    }
    if facts.questionForCaller { labels.append("Question for you") }
    if facts.questionForHuman, !callerIsMaintainer { labels.append("Question for maintainer") }
    if let waiting = task.waiting {
      labels += blockers(waiting, date: task.followUpAt, state: facts.followUpState)
    }
    return labels.joined(separator: " · ")
  }

  private func ownership(_ claim: TaskOverview.Claim, _ actor: String?) -> String {
    switch claim {
    case .mine: "Claimed by you"
    case .other: "Claimed by " + quote(actor ?? "")
    case .handedOff: "Handed off"
    case .expired: "Claim expired"
    case .unclaimed: "Unclaimed"
    case .unreadable: "Claim unreadable"
    }
  }

  private func blockers(
    _ waiting: TaskWaiting, date: String?,
    state: TaskOverview.FollowUp?
  ) -> [String] {
    var labels = [
      waiting.on.isEmpty ? "Awaiting an answer" : waiting.on.map(quote).joined(separator: ", "),
      "Waiting \(waiting.ageDays) d",
    ]
    if waiting.ready { labels.append("Ready to unblock") }
    if !waiting.dropped.isEmpty {
      labels.append("Re-plan · dropped " + waiting.dropped.joined(separator: ", "))
    }
    let day = HumanText.line(date ?? "") + " UTC"
    switch state {
    case .today: labels.append("Today (\(day))")
    case .overdue: labels.append("Overdue (\(day))")
    case .future: labels.append("Follow up " + day)
    case .undated, nil: labels.append("No follow-up date")
    }
    return labels
  }

  private func age(_ facts: TaskOverview) -> String {
    guard let seconds = facts.ageSeconds, seconds >= 0 else {
      return HumanText.line(facts.latestAt)
    }
    switch seconds {
    case ..<60: return "just now"
    case ..<3600: return "\(seconds / 60) min ago"
    case ..<86400: return "\(seconds / 3600) h ago"
    default: return "\(seconds / 86400) d ago"
    }
  }
}
