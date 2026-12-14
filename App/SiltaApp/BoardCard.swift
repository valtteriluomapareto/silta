import Foundation
import SiltaAppSupport
import SwiftUI

struct BoardCard: View {
  let model: AppModel
  let content: BoardContent
  let signal: BoardSignal
  private var task: AppTask { signal.task }
  private var selected: Bool { model.boardSelection?.taskRef == task.ref }
  private var changed: Bool { content.changed.contains(task.storedUID) }
  private var compact: Bool {
    task.status == "done" && model.boardFocus == .all && !signal.asked
      && (!changed || task.activity.comment == nil)
  }
  private var age: String {
    let now = model.visibleData?.checkedAt ?? model.now()
    if compact, let closed = task.closedAt {
      return BoardSignal.completedAge(closed, now: now)
    }
    return RelativeAge.text(task.activity.at, now: now, short: true) ?? "—"
  }
  private var claim: String? {
    guard let now = model.visibleData?.checkedAt else { return nil }
    switch TaskPresentation.claim(task, now: now) {
    case .live: return (task.claimedBy.map { ActorPresentation($0).name } ?? "Agent") + " · active"
    case .expired: return "Claim expired"
    case .handedOff: return "Handed off"
    case nil: return nil
    }
  }

  var body: some View {
    Button {
      model.inspect(task: task.ref)
    } label: {
      if compact {
        HStack(spacing: 7) {
          Image(systemName: "checkmark.circle").foregroundStyle(Color("Success"))
          Text(task.title).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
          timestamp
        }.font(.system(size: 12)).padding(11).modifier(
          BoardCardSurface(task: task, selected: selected))
      } else {
        VStack(alignment: .leading, spacing: 8) {
          header
          if model.boardFocus != .all {
            ViewThatFits(in: .horizontal) {
              HStack(spacing: 14) {
                details.frame(minWidth: 240, maxWidth: .infinity, alignment: .leading)
                indicators.fixedSize()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(
                  Color("SecondaryInk"))
              }
              VStack(alignment: .leading, spacing: 8) {
                details
                indicators
              }
            }
          } else {
            details
            progress
            if signal.reason != nil || claim != nil {
              Divider()
              indicators
            }
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
          .modifier(BoardCardSurface(task: task, selected: selected))
      }
    }.buttonStyle(.plain).accessibilityAddTraits(.isButton)
      .accessibilityAddTraits(selected ? .isSelected : [])
      .accessibilityLabel(accessibility)
      .taskMenu(model.menuItems(for: task), model: model)
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(task.title).font(.system(size: 15, weight: .semibold))
        .lineLimit(3).lineSpacing(2).help(task.title)
      if signal.showsUpdate {
        excerpt(signal.excerpt)
      }
      if let blocker = signal.blocker { excerpt(blocker) }
    }
  }

  private func excerpt(_ text: String) -> some View {
    Text(text).font(.system(size: 13)).lineSpacing(2).lineLimit(2)
      .foregroundStyle(Color("SecondaryInk")).help(text)
  }

  private var accessibility: String {
    let title = content.accessibilityLabel(for: task, asked: signal.asked)
    return [
      title, changed ? "Changed since last visit" : nil, age,
      signal.showsUpdate ? signal.excerpt : nil, signal.blocker,
      signal.next.map { "Next, " + $0 }, claim, signal.reason, task.followUpAt,
    ]
    .compactMap { $0 }.joined(separator: ", ")
  }

  private var header: some View {
    HStack(spacing: 6) {
      if let app = content.appLabel(for: task) {
        RoundedRectangle(cornerRadius: 3).fill(Color(app.color ?? "SecondaryInk"))
          .frame(width: 8, height: 8)
        Text(app.name).font(.system(size: 12)).lineLimit(1).help(app.name)
      }
      Spacer(minLength: 0)
      Text(task.ref).font(.system(size: 11, design: .monospaced)).fixedSize()
      timestamp
    }.foregroundStyle(Color("SecondaryInk"))
  }

  private var timestamp: some View {
    HStack(spacing: 5) {
      if changed { StatusDot(color: Color("TideText")) }
      Text(age).font(.system(size: 11, weight: changed ? .semibold : .regular))
        .foregroundStyle(Color(changed ? "TideText" : "SecondaryInk"))
    }.help((changed ? "Changed since last visit · " : "") + task.activity.at).fixedSize()
  }

  @ViewBuilder private var progress: some View {
    if let next = signal.next {
      if !task.steps.isEmpty {
        HStack {
          TaskStepBar(steps: task.steps)
          Text("\(task.steps.filter(\.done).count)/\(task.steps.count)")
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(Color("SecondaryInk"))
        }
      }
      Text("\(Text("Next").fontWeight(.semibold))  \(next)")
        .font(.system(size: 12)).lineLimit(2).help(next)
    }
  }

  private var indicators: some View {
    VStack(alignment: .leading, spacing: 4) {
      if let claim {
        Label(claim, systemImage: task.resumeAvailable ? "arrow.turn.up.left" : "clock")
          .foregroundStyle(Color(claim == "Claim expired" ? "Warning" : "SecondaryInk"))
      }
      if let reason = signal.reason {
        Label(reason, systemImage: signal.needsMe ? "flag" : "clock")
          .foregroundStyle(
            Color(
              task.waiting?.ready == true
                ? "Success" : signal.needsMe ? "Warning" : "SecondaryInk")
          )
          .help(task.followUpAt ?? reason)
      } else if model.boardFocus != .all {
        Text(task.status.capitalized).foregroundStyle(Color("TideText"))
      }
    }.font(.system(size: 12, weight: .medium))
  }
}

private struct TaskStepBar: View {
  let steps: [AppPlanStep]
  var body: some View {
    HStack(spacing: 3) {
      ForEach(steps.indices, id: \.self) { index in
        RoundedRectangle(cornerRadius: 2)
          .fill(steps[index].done ? Color("TideText") : Color("Ink").opacity(0.12))
      }
    }.frame(height: 3).padding(.vertical, 2).accessibilityHidden(true)
  }
}

private struct BoardCardSurface: ViewModifier {
  let task: AppTask
  let selected: Bool
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  func body(content: Content) -> some View {
    content
      .background(
        reduceTransparency ? Color("Canvas") : Color(task.status == "done" ? "Pane" : "Card"),
        in: .rect(cornerRadius: 14, style: .continuous)
      )
      .overlay(cardBorder(task, selected: selected))
      .background {
        if selected {
          RoundedRectangle(cornerRadius: 17, style: .continuous)
            .fill(Color("AccentColor").opacity(0.14)).padding(-3)
        }
      }
  }

  private func cardBorder(_ task: AppTask, selected: Bool) -> some View {
    RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(
      selected
        ? Color("AccentColor")
        : task.status == "proposed" ? Color("Warning") : Color("PaneBorder"),
      style: StrokeStyle(
        lineWidth: selected ? 2 : 1, dash: task.status == "proposed" ? [4, 3] : []))
  }

}
