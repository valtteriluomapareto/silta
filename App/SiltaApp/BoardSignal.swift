import Foundation
import SiltaAppSupport

nonisolated enum BoardFocus: String, CaseIterable {
  case all = "All"
  case changed = "Changed"
  case waiting = "Waiting"
  case needsMe = "Needs me"
}

nonisolated struct BoardSignal {
  let task: AppTask
  let asked: Bool
  let today: String

  var needsMe: Bool {
    asked || task.status == "review" || task.status == "proposed" || actionable
  }

  var actionable: Bool {
    guard let waiting = task.waiting else { return false }
    return waiting.ready || !waiting.dropped.isEmpty
      || (task.followUpAt.map { $0 <= today } ?? false)
  }

  var order: (Int, String) {
    if actionable { return (0, task.followUpAt ?? "") }
    if asked || task.status == "review" { return (1, task.createdAt) }
    return (2, task.followUpAt ?? task.createdAt)
  }

  var followUp: String? {
    guard let waiting = task.waiting else { return nil }
    if !waiting.dropped.isEmpty { return "Needs replanning" }
    if waiting.ready { return "Ready to unblock" }
    guard let day = task.followUpAt else { return "No follow-up date" }
    if day == today { return "Follow up today" }
    if day > today { return "Follow up " + day }
    let format = Date.ISO8601FormatStyle().year().month().day()
    do {
      let days = Int(try format.parse(today).timeIntervalSince(format.parse(day)) / 86400)
      return days == 1 ? "1 day overdue" : "\(days) days overdue"
    } catch { return "Overdue" }
  }

  var reason: String? {
    if task.status == "review" { return asked ? "Review and answer" : "Review" }
    let action = task.status == "proposed" ? "Decide on proposal" : followUp
    if asked { return action.map { $0 + " · Answer" } ?? "Answer question" }
    return action
  }

  var next: String? {
    guard task.status == "doing" else { return nil }
    return task.steps.first { !$0.done }?.title
      ?? (task.steps.isEmpty ? "No next step recorded" : "All steps complete")
  }

  static func completedAge(_ stamp: String, now: Date) -> String {
    do {
      let date = try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(stamp)
      if now.timeIntervalSince(date) >= 86400 {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated)
        style.timeZone = .gmt
        return date.formatted(style)
      }
    } catch { return "—" }
    return RelativeAge.text(stamp, now: now, short: true) ?? "—"
  }

  var showsUpdate: Bool {
    task.waiting == nil || !["block", "created"].contains(task.activity.kind)
  }

  var excerpt: String {
    let activity = task.activity
    if activity.kind == "created", task.description.isEmpty {
      return "Created by " + ActorPresentation(task.createdBy).name
    }
    let text = activity.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return activity.comment == nil ? text : activity.kind.capitalized + " · " + text
  }

  var blocker: String? {
    if let waiting = task.waiting {
      let on = waiting.on.map { target in
        if target.hasPrefix("ext:") { return String(target.dropFirst(4)) }
        if target.hasPrefix("task:") { return String(target.dropFirst(5)) }
        return target
      }.joined(separator: ", ")
      return on + " · " + waiting.why
    }
    return nil
  }
}
