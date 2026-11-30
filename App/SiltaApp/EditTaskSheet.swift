import SiltaAppSupport
import SwiftUI

@MainActor @Observable final class TaskEditSession: Identifiable {
  let id: ActionTarget
  let workspaceName: String
  let original: AppTask
  let apps: [AppMapApp]
  let parents: [AppTask]
  var draft: AppTaskFields

  init(
    target: ActionTarget, workspaceName: String, original: AppTask, apps: [AppMapApp],
    parents: [AppTask]
  ) {
    id = target
    self.workspaceName = workspaceName
    self.original = original
    self.apps = apps
    self.parents = parents
    draft = AppTaskFields(original)
  }

  var edit: AppTaskEdit {
    AppTaskEdit(
      original: original, fields: draft, app: apps.first { $0.slug == draft.app },
      parent: parents.first { $0.ref == draft.parent })
  }

  var canMoveApp: Bool { original.status != "done" && original.status != "dropped" }

  var clearsAttribution: Bool {
    guard original.app != draft.app, original.branch != nil || original.worktree != nil
    else { return false }
    let prior = apps.first { $0.slug == original.app }?.repo
    let next = apps.first { $0.slug == draft.app }?.repo
    return prior != next
  }
}

struct TaskEditNotice {
  let ref: String
  let children: [String]
}

/// A native document sheet presented from the Board's window.
struct EditTaskSheet: View {
  @Bindable var model: AppModel
  @Bindable var editor: TaskEditSession
  @Environment(\.dismiss) private var dismiss

  private var sending: Bool { model.actions.isSending(editor.id) }
  private var originalWorkspaceSelected: Bool { model.workspace == editor.id.workspace }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 3) {
        Text("Edit task").font(.system(size: 17, weight: .bold))
        Text(editor.original.ref + " · " + editor.workspaceName)
          .font(.system(size: 12, design: .monospaced)).foregroundStyle(Color("TideText"))
      }
      TaskSheetFields { scroll in
        TaskFormFields(
          draft: $editor.draft, apps: editor.apps, parents: editor.parents, scroll: scroll,
          openingParent: editor.original.detail?.parent,
          canMoveApp: editor.canMoveApp
        ).disabled(sending)
      }
      if editor.clearsAttribution {
        Label("This app change clears the saved branch and worktree.", systemImage: "info.circle")
          .font(.system(size: 12)).foregroundStyle(Color("SecondaryInk"))
      }
      if let failure = model.actions.failures[editor.id] {
        ActionFailureView(failure: failure)
      } else if !originalWorkspaceSelected {
        Label(
          "The original workspace is no longer selected. Your draft is still here.",
          systemImage: "exclamationmark.triangle"
        )
        .font(.system(size: 12)).foregroundStyle(Color("SecondaryInk"))
      }
      Divider()
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(sending)
        Button(sending ? "Saving…" : "Save changes") { model.saveTaskEdit() }
          .keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
          .disabled(
            sending || !originalWorkspaceSelected || editor.draft == AppTaskFields(editor.original)
              || !NewTaskForm.canCreate(editor.draft))
      }
    }.padding(22).frame(width: 560)
      .interactiveDismissDisabled(sending)
  }
}
