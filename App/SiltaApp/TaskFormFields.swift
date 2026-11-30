import SiltaAppSupport
import SwiftUI

struct TaskFormFields: View {
  @Binding var draft: AppTaskFields
  let apps: [AppMapApp]
  let parents: [AppTask]
  var openingParent: AppTaskSummary?
  var creating = false
  var canMoveApp = true
  @FocusState private var titleFocused: Bool
  @State private var activePicker: Field?

  private enum Field { case app, parent }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      field("Title") {
        TextField("What should get done?", text: $draft.title).textFieldStyle(.roundedBorder)
          .focused($titleFocused)
      }
      HStack(alignment: .top, spacing: 16) {
        appPicker.frame(maxWidth: .infinity, alignment: .leading)
        field("Priority") {
          Picker("Priority", selection: $draft.priority) {
            Text("1 · High").tag(1)
            Text("2").tag(2)
            Text("3 · Low").tag(3)
          }.pickerStyle(.segmented).labelsHidden()
        }
      }
      field("Description · Markdown") {
        bodyField($draft.description, height: 60)
      }
      field("Acceptance · optional") {
        bodyField($draft.acceptance, height: 44)
      }
      TaskSearchPicker(
        title: "Parent", prompt: "Search by title or task reference",
        choices: parents.map(TaskPickerChoice.init(task:)), selected: selectedParent,
        pinned: [noParent], expanded: expanded(.parent)
      ) { choice in
        draft.parent = choice.value
      }
    }.onAppear { titleFocused = true }
  }

  private var appPicker: some View {
    TaskSearchPicker(
      title: "App", prompt: "Search by app name or slug",
      choices: apps.map(TaskPickerChoice.init(app:)), selected: selectedApp,
      pinned: appActions, expanded: expanded(.app)
    ) { choice in
      switch choice {
      case .none: draft.app = creating ? "none" : nil
      case .inheritApp: draft.app = nil
      default: draft.app = choice.value
      }
    }.disabled(!canMoveApp)
  }

  private var appActions: [TaskPickerChoice] {
    creating && draft.parent != nil ? [noApp, inheritApp] : [noApp]
  }

  private var noApp: TaskPickerChoice {
    TaskPickerChoice(id: .none, title: "No app", icon: "xmark")
  }

  private var inheritApp: TaskPickerChoice {
    TaskPickerChoice(id: .inheritApp, title: "Use parent’s app", icon: "arrow.turn.down.right")
  }

  private var selectedApp: TaskPickerChoice {
    guard let slug = draft.app else {
      return creating && draft.parent != nil ? inheritApp : noApp
    }
    if creating && slug == "none" { return noApp }
    return apps.first { $0.slug == slug }.map(TaskPickerChoice.init(app:))
      ?? TaskPickerChoice(id: .value(slug), title: slug)
  }

  private var noParent: TaskPickerChoice {
    TaskPickerChoice(id: .none, title: "No parent", icon: "xmark")
  }

  private var selectedParent: TaskPickerChoice {
    guard let ref = draft.parent else { return noParent }
    return parents.first { $0.ref == ref }.map(TaskPickerChoice.init(task:))
      ?? TaskPickerChoice(
        id: .value(ref), title: openingParent?.ref == ref ? openingParent?.title ?? ref : ref,
        detail: openingParent?.ref == ref ? ref : nil)
  }

  private func expanded(_ field: Field) -> Binding<Bool> {
    Binding(
      get: { activePicker == field },
      set: { value in
        if value { activePicker = field }
        else if activePicker == field { activePicker = nil }
      })
  }

  private func bodyField(_ text: Binding<String>, height: CGFloat) -> some View {
    TextEditor(text: text).frame(minHeight: height).scrollContentBackground(.hidden)
      .padding(6).background(Color("Card"), in: .rect(cornerRadius: 8))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color("Ink").opacity(0.12)))
  }

  private func field<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 5) {
      Text(title).font(.system(size: 12, weight: .semibold))
      content()
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
