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

struct TaskRelationshipNotice {
  let ref: String
  let lines: [String]
}

struct TaskRelationshipSheet: View {
  @Bindable var model: AppModel
  @Bindable var editor: TaskRelationshipSession
  @Environment(\.dismiss) private var dismiss
  @State private var pickerExpanded = true

  private var sending: Bool { model.actions.isSending(editor.id) }
  private var originalWorkspaceSelected: Bool { model.workspace == editor.id.workspace }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 3) {
        Text(editor.action.title).font(.system(size: 17, weight: .bold))
        Text(editor.original.ref + " · " + editor.original.title).lineLimit(2)
          .font(.system(size: 12, design: .monospaced)).foregroundStyle(Color("TideText"))
      }
      TaskSheetFields { _ in fields.disabled(sending) }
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
      .onChange(of: editor.kind, initial: true) {
        pickerExpanded = true
        if editor.optionsState == .idle { Task { await model.loadRelationshipOptions(editor) } }
      }
  }

  private var fields: some View {
    VStack(alignment: .leading, spacing: 14) {
      Picker(editor.action == .block ? "Blocked on" : "Link to", selection: $editor.kind) {
        ForEach(editor.action.kinds, id: \.self) { kind in
          Text(kind.title).tag(kind)
        }
      }.pickerStyle(.segmented)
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
    if editor.kind == .url {
      TextField("URL", text: $editor.text, prompt: Text("https://")).textFieldStyle(.roundedBorder)
    } else {
      relationshipPicker.id(editor.kind)
      optionsStatus
    }
  }

  private var relationshipPicker: TaskSearchPicker {
    TaskSearchPicker(
      title: editor.kind.pickerTitle, prompt: editor.kind.searchPrompt, choices: editor.choices,
      selected: editor.selected, pinned: manualAction,
      additionalChoice: { editor.newPartyChoice($0) },
      manualReference: { editor.manualReference($0) },
      expanded: $pickerExpanded, choose: { editor.choose($0) })
  }

  private var manualAction: [TaskPickerChoice] {
    guard editor.kind == .task || editor.kind == .document else { return [] }
    let entity = editor.kind == .task ? "task" : "document"
    return [
      TaskPickerChoice(id: .manual, title: "Enter a " + entity + " reference…", icon: "plus")
    ]
  }

  @ViewBuilder private var optionsStatus: some View {
    if editor.kind == .document || editor.kind == .party {
      switch editor.optionsState {
      case .idle:
        Button("Load choices") { Task { await model.loadRelationshipOptions(editor) } }
          .disabled(!originalWorkspaceSelected)
      case .loading:
        ProgressView("Loading choices…").controlSize(.small)
      case .failed:
        HStack {
          Text("Couldn’t load choices.").font(.callout).foregroundStyle(Color("SecondaryInk"))
          Button("Retry") { Task { await model.loadRelationshipOptions(editor) } }
            .disabled(!originalWorkspaceSelected)
        }
      case .ready: EmptyView()
      }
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

  fileprivate var pickerTitle: String { self == .document ? "Document" : title }

  fileprivate var searchPrompt: String {
    switch self {
    case .task: "Search by title or task reference"
    case .party: "Search or enter a party name"
    case .document: "Search by title or document reference"
    case .url: ""
    }
  }
}
