import SiltaAppSupport
import SwiftUI

enum TaskRelationshipAction {
  case block, link

  var title: String { self == .block ? "Add blocker" : "Add link" }
  var kinds: [AppRelationshipKind] {
    self == .block ? [.task, .party, .url] : [.task, .document, .url]
  }

  func accepts(_ task: AppTask) -> Bool {
    guard task.externalRef == nil else { return false }
    return self == .link || ["todo", "doing", "review", "blocked"].contains(task.status)
  }
}

@MainActor @Observable
final class TaskRelationshipSession: Identifiable {
  let id: ActionTarget
  let action: TaskRelationshipAction
  let original: AppTask
  let tasks: [AppTask]
  var options: AppRelationshipOptions?
  var optionsUnavailable = false
  var kind = AppRelationshipKind.task
  var selection: String?
  var text = ""
  var reason = ""
  var followUpDays = "7"
  var relation = AppTaskLinkRelation.cites

  init(target: ActionTarget, action: TaskRelationshipAction, original: AppTask, tasks: [AppTask]) {
    id = target
    self.action = action
    self.original = original
    self.tasks = tasks
  }

  var write: AppWrite? {
    guard let destination, action.kinds.contains(kind) else { return nil }
    if action == .block {
      let input = followUpDays.trimmingCharacters(in: .whitespaces)
      let days = Int(input)
      guard input.isEmpty || (days ?? -1) >= 0 else { return nil }
      return .blockTask(
        AppTaskBlockForm(
          task: original, target: destination, reason: reason, followUpDays: days))
    }
    return .linkTask(AppTaskLinkForm(task: original, target: destination, relation: relation))
  }

  private var destination: AppRelationshipTarget? {
    if let selection {
      switch kind {
      case .task:
        return tasks.first { $0.ref == selection }.map { AppRelationshipTarget(task: $0) }
      case .document:
        return options?.documents.first { $0.reference == selection }
          .map { AppRelationshipTarget(document: $0) }
      case .party: return AppRelationshipTarget(kind: .party, text: selection)
      case .url: return nil
      }
    }
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return AppRelationshipTarget(kind: kind, text: text)
  }
}

struct TaskRelationshipNotice {
  let ref: String
  let lines: [String]
}

struct TaskRelationshipSheet: View {
  @Bindable var model: AppModel
  @Bindable var editor: TaskRelationshipSession
  @Environment(\.dismiss) private var dismiss

  private var sending: Bool { model.actions.isSending(editor.id) }
  private var originalWorkspaceSelected: Bool { model.workspace == editor.id.workspace }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 3) {
        Text(editor.action.title).font(.system(size: 17, weight: .bold))
        Text(editor.original.ref + " · " + editor.original.title).lineLimit(2)
          .font(.system(size: 12, design: .monospaced)).foregroundStyle(Color("TideText"))
      }
      fields.disabled(sending)
      if let failure = model.actions.failures[editor.id] {
        ActionFailureView(failure: failure)
      } else if !originalWorkspaceSelected {
        Text("The original workspace is no longer selected. Your draft is still here.")
          .font(.system(size: 12)).foregroundStyle(Color("SecondaryInk"))
      }
      Divider()
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(sending)
        Button(sending ? "Saving…" : editor.action.title) { model.saveTaskRelationship() }
          .keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
          .disabled(sending || !originalWorkspaceSelected || editor.write == nil)
      }
    }.padding(22).frame(width: 472)
      .interactiveDismissDisabled(sending)
      .task { await model.loadRelationshipOptions(editor) }
  }

  private var fields: some View {
    VStack(alignment: .leading, spacing: 14) {
      Picker(editor.action == .block ? "Blocked on" : "Link to", selection: $editor.kind) {
        ForEach(editor.action.kinds, id: \.self) { kind in
          Text(kind.title).tag(kind)
        }
      }.pickerStyle(.segmented)
        .onChange(of: editor.kind) {
          editor.selection = nil
          editor.text = ""
        }
      targetField
      if editor.action == .block {
        TextField("Reason (optional)", text: $editor.reason, axis: .vertical)
          .textFieldStyle(.roundedBorder).lineLimit(2...5)
        LabeledContent("Follow up in days") {
          TextField("Follow up in days", text: $editor.followUpDays, prompt: Text("7"))
            .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 72)
        }
        let message =
          editor.original.status == "blocked"
          ? "Adds to the current blockers and updates the reason and follow-up."
          : editor.original.ref + " will move to Blocked."
        Text(message).font(.system(size: 12)).foregroundStyle(Color("SecondaryInk"))
      } else {
        Picker("Relationship", selection: $editor.relation) {
          ForEach(AppTaskLinkRelation.allCases, id: \.self) { relation in
            Text(relation.rawValue.capitalized).tag(relation)
          }
        }.pickerStyle(.segmented)
      }
    }
  }

  @ViewBuilder private var targetField: some View {
    if editor.kind != .url {
      Picker(editor.kind.title, selection: $editor.selection) {
        Text("Enter a reference…").tag(String?.none)
        switch editor.kind {
        case .task:
          ForEach(editor.tasks, id: \.ref) { task in
            Text(task.ref + " " + task.title).tag(String?.some(task.ref))
          }
        case .document:
          ForEach(editor.options?.documents ?? [], id: \.reference) { doc in
            Text(doc.reference + " " + doc.title).tag(String?.some(doc.reference))
          }
        case .party:
          ForEach(editor.options?.parties ?? [], id: \.self) { party in
            Text(party).tag(String?.some(party))
          }
        case .url: EmptyView()
        }
      }
    }
    if editor.selection == nil {
      TextField(editor.kind.placeholder, text: $editor.text).textFieldStyle(.roundedBorder)
    }
    if editor.optionsUnavailable, [.document, .party].contains(editor.kind) {
      Text("Choices are unavailable. Enter a reference to continue.")
        .font(.system(size: 12)).foregroundStyle(Color("SecondaryInk"))
    }
  }
}

extension AppRelationshipKind {
  fileprivate var title: String {
    switch self {
    case .task: "Task"
    case .party: "External party"
    case .document: "Doc"
    case .url: "URL"
    }
  }

  fileprivate var placeholder: String {
    switch self {
    case .task: "Task reference"
    case .party: "Party name, for example design-team"
    case .document: "Document reference"
    case .url: "https://"
    }
  }
}
