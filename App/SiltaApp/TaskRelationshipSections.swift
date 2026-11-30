import SiltaAppSupport
import SwiftUI

struct TaskBlockersSection: View {
  let model: AppModel
  let task: AppTask

  private var canAdd: Bool { model.writer != nil && TaskRelationshipAction.block.accepts(task) }

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      blockers
      if let notice = model.taskRelationshipNotice, notice.ref == task.ref {
        ForEach(notice.lines, id: \.self) { line in
          Label(line, systemImage: "info.circle")
            .font(.system(size: 12)).foregroundStyle(Color("SecondaryInk"))
        }
      }
    }
  }

  @ViewBuilder private var blockers: some View {
    if let waiting = TaskFacts.waiting(task) {
      let addBlocker: (() -> Void)? = canAdd ? { open() } : nil
      WaitingSection(waiting: waiting, addBlocker: addBlocker)
    } else if canAdd {
      HStack {
        Overline("Blockers")
        Spacer()
        Button("Add blocker…", action: open).controlSize(.small)
      }
      Text("No open blockers").font(.system(size: 12)).foregroundStyle(Color("SecondaryInk"))
    }
  }

  private func open() { model.openTaskRelationship(task, action: .block) }
}

struct TaskLinksSection: View {
  let model: AppModel
  let task: AppTask

  var body: some View {
    let links = TaskFacts.otherLinks(task)
    let canAdd = model.writer != nil && TaskRelationshipAction.link.accepts(task)
    if !links.isEmpty || canAdd {
      VStack(alignment: .leading, spacing: 7) {
        HStack {
          Overline("Links")
          Spacer()
          if canAdd {
            Button("Add link…") { model.openTaskRelationship(task, action: .link) }
              .controlSize(.small)
          }
        }
        ForEach(Array(links.enumerated()), id: \.offset) { _, link in
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(link.rel).font(.system(size: 11, design: .monospaced))
              .foregroundStyle(Color("SecondaryInk")).frame(width: 54, alignment: .leading)
            if link.target.hasPrefix("url:"),
              let url = URL(string: String(link.target.dropFirst("url:".count)))
            {
              Link(link.target, destination: url).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(Color("TideText"))
            } else {
              Text(link.target).lineLimit(2).textSelection(.enabled)
            }
            Spacer(minLength: 0)
            RelationshipRemovalMenu(model: model, task: task, links: [link])
          }.font(.system(size: 12))
        }
        if let target = model.target(AppModel.relationshipTarget(task.ref)),
          let failure = model.actions.failures[target], model.taskRelationshipEditor == nil
        {
          ActionFailureView(failure: failure)
        }
      }
    }
  }
}

struct RelationshipRemovalMenu: View {
  let model: AppModel
  let task: AppTask
  let links: [AppTaskLink]

  var body: some View {
    let choices = links.filter { AppTaskLinkRemoval(task: task, link: $0) != nil }
    if model.writer != nil, task.externalRef == nil, !choices.isEmpty {
      let groups = Dictionary(grouping: choices, by: \.rel)
      Menu {
        ForEach(Array(choices.enumerated()), id: \.offset) { index, link in
          let title = choices.count == 1 ? "Remove link" : "Remove " + link.rel + " link"
          let number = (groups[link.rel]?.count ?? 0) > 1 ? " \(index + 1)" : ""
          Button(title + number, role: .destructive) { model.removeTaskLink(link, from: task) }
        }
      } label: {
        Image(systemName: "ellipsis").accessibilityLabel("Link actions")
      }
      .menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize()
      .disabled(
        model.target(AppModel.relationshipTarget(task.ref)).map {
          model.actions.isSending($0)
        } ?? true)
    }
  }
}
