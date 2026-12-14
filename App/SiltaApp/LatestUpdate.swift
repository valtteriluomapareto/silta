import SiltaAppSupport
import SwiftUI

struct LatestUpdate: View {
  let model: AppModel
  let task: AppTask
  let reveal: (String) -> Void
  private var activity: AppActivity { task.activity }

  private var source: (title: String, id: String) {
    if let ref = activity.comment {
      let post = task.comments.first { $0.ref == ref }
      return ("View in discussion", post?.replyTo ?? ref)
    }
    switch activity.kind {
    case "plan", "step": return ("Show plan", "plan")
    case "discussion": return ("Show discussion", "discussion-" + task.ref)
    case "block": return ("Show blockers", "blockers")
    case "link": return ("Show links", "links")
    default:
      return TaskFacts.result(task) == nil
        ? ("Show properties", "properties") : ("Show result", "result")
    }
  }

  var body: some View {
    let now = model.visibleData?.checkedAt ?? model.now()
    VStack(alignment: .leading, spacing: 9) {
      HStack {
        Text(activity.comment == nil ? "Latest update" : "Latest " + activity.kind)
          .foregroundStyle(Color("TideText")).fontWeight(.semibold)
        Spacer()
        Text(RelativeAge.text(activity.at, now: now) ?? activity.at)
          .foregroundStyle(Color("SecondaryInk"))
      }.font(.system(size: 12))
      Text(activity.text).textSelection(.enabled).font(.system(size: 13)).lineLimit(5)
      HStack {
        if let ref = activity.comment {
          Text(ref).foregroundStyle(Color("SecondaryInk"))
        }
        Spacer()
        Button(source.title) { reveal(source.id) }.buttonStyle(.link)
      }.font(.system(size: 12))
    }.padding(12).background(Color("TideText").opacity(0.08), in: .rect(cornerRadius: 12))
    if let next = BoardSignal(task: task, asked: false, today: "").next {
      VStack(alignment: .leading, spacing: 5) {
        Overline("Next step")
        Text(next).font(.system(size: 14, weight: .medium)).textSelection(.enabled)
      }
    }
    if let ref = activity.handoff, ref != activity.comment,
      let post = task.comments.first(where: { $0.ref == ref && !$0.deleted })
    {
      VStack(alignment: .leading, spacing: 5) {
        Overline("Earlier handoff")
        Text(post.body).lineLimit(3).font(.system(size: 12))
        Button("Show handoff " + ref) { reveal(ref) }.buttonStyle(.link).font(.system(size: 12))
      }
    }
  }
}

struct BoardFollowUp: View {
  let model: AppModel
  let task: AppTask

  var body: some View {
    if let waiting = task.waiting, !waiting.ready && waiting.dropped.isEmpty {
      if let today = model.visibleData?.snapshot?.board.today,
        let followUp = BoardSignal(task: task, asked: false, today: today).followUp
      {
        Label(followUp, systemImage: "clock").font(.system(size: 13, weight: .semibold))
          .foregroundStyle(Color("Warning"))
      }
      let target = model.target(AppModel.followUpTarget(task.ref))
      HStack {
        CopyTextButton(
          title: "Copy follow-up",
          value: "Any update on \(task.ref) — \(task.title)?\n\(waiting.why)")
        if model.writer != nil, let target {
          Menu("Snooze") {
            ForEach([3, 7, 14, 30], id: \.self) { days in
              Button("Snooze \(days) days") { model.snooze(task.ref, days: days) }
            }
          }.fixedSize().controlSize(.small).disabled(model.actions.isSending(target))
        }
      }
      if let target, let failure = model.actions.failures[target] {
        ActionFailureView(failure: failure)
      }
    }
  }
}
