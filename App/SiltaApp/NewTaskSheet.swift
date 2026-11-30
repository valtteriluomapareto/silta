import SiltaAppSupport
import SwiftUI

/// The human creates a todo task and can copy a prompt to hand it to an agent. The app only
/// copies the prompt and never launches an agent (D4).
struct NewTaskSheet: View {
  @Bindable var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var task = AppNewTask(title: "")
  @State private var copyPrompt = true
  @State private var opening: Opening

  private struct Opening {
    let target: ActionTarget?
    let workspaceName: String
    let apps: [AppMapApp]
    let parents: [AppTask]
  }

  init(model: AppModel) {
    self.model = model
    _opening = State(initialValue: Opening(
      target: model.target(AppModel.newTaskTarget), workspaceName: model.workspaceName ?? model.workspace ?? "",
      apps: model.visibleData?.map?.apps ?? [], parents: model.taskFormParents))
  }

  private var sending: Bool { opening.target.map { model.actions.isSending($0) } ?? false }
  private var originalWorkspaceSelected: Bool {
    opening.target != nil && model.target(AppModel.newTaskTarget) == opening.target
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 2) {
        Text("New task in " + opening.workspaceName)
          .font(.system(size: 17, weight: .bold))
        Text("Your tasks go straight to Todo. An agent picks them up by priority.")
          .font(.system(size: 12)).foregroundStyle(Color("SecondaryInk"))
      }
      TaskSheetFields {
        TaskFormFields(draft: $task, apps: opening.apps, parents: opening.parents, creating: true)
          .disabled(sending)
      }
      if let failure = opening.target.flatMap({ model.actions.failures[$0] }) {
        ActionFailureView(failure: failure)
      } else if !originalWorkspaceSelected {
        Text("The original workspace is no longer selected. Your draft is still here.")
          .font(.system(size: 12)).foregroundStyle(Color("SecondaryInk"))
      }
      Divider()
      HStack {
        Toggle("Copy agent prompt after creating", isOn: $copyPrompt).toggleStyle(.checkbox)
          .font(.system(size: 12)).disabled(sending)
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(sending)
        Button(sending ? "Creating…" : "Create task") { create() }
          .keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
          .disabled(!NewTaskForm.canCreate(task) || sending || !originalWorkspaceSelected)
      }
    }.padding(22).frame(width: 560)
      .interactiveDismissDisabled(sending)
      .onAppear {
        if let target = opening.target { model.actions.clearFailure(target) }
      }
  }

  private func create() {
    guard let target = opening.target else { return }
    let request = NewTaskForm.trimmed(task).keepingCreationChoices(
      app: opening.apps.first { $0.slug == task.app },
      parent: opening.parents.first { $0.ref == task.parent })
    guard let running = model.createTask(request, copyPrompt: copyPrompt, openingTarget: target)
    else { return }
    Task {
      if await running.value { dismiss() }
    }
  }
}

/// The sheet's rules, apart from its view.
nonisolated enum NewTaskForm {
  static func canCreate(_ task: AppNewTask) -> Bool {
    !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  static func trimmed(_ task: AppNewTask) -> AppNewTask {
    var task = task
    task.title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
    task.description = trailingTrimmed(task.description)
    task.acceptance = trailingTrimmed(task.acceptance)
    return task
  }

  /// Keeps leading indentation, which Markdown gives meaning, and drops trailing space.
  private static func trailingTrimmed(_ text: String) -> String {
    var text = text
    while let last = text.last, last.isWhitespace || last.isNewline { text.removeLast() }
    return text
  }
}

/// Confirms a created task and the prompt copied for it, then fades.
struct CreatedTaskToast: View {
  @Bindable var model: AppModel

  var body: some View {
    if let ref = model.createdTask {
      VStack(alignment: .leading, spacing: 6) {
        Label(
          "Created " + ref + (model.createdPrompt == nil ? "" : " · agent prompt copied"),
          systemImage: "checkmark.circle.fill"
        ).font(.system(size: 13, weight: .semibold))
        if let prompt = model.createdPrompt {
          Text(prompt).font(.system(size: 11, design: .monospaced)).lineLimit(3)
            .foregroundStyle(Color("SecondaryInk"))
        }
      }.padding(14).frame(maxWidth: 520, alignment: .leading)
        .background(Color("Card"), in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color("Ink").opacity(0.1)))
        .padding(.bottom, 24)
        .task(id: ref) {
          do { try await Task.sleep(for: .seconds(6)) } catch { return }
          model.createdTask = nil
          model.createdPrompt = nil
        }
        .accessibilityElement(children: .combine)
    }
  }
}
