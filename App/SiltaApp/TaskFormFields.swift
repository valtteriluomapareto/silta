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

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      field("Title") {
        TextField("What should get done?", text: $draft.title).textFieldStyle(.roundedBorder)
          .focused($titleFocused)
      }
      HStack(alignment: .top, spacing: 16) {
        field("App") {
          Picker("App", selection: $draft.app) {
            Text(creating && draft.parent != nil ? "Parent's app" : "None").tag(String?.none)
            if creating, draft.parent != nil { Text("None").tag(String?.some("none")) }
            if let slug = draft.app, slug != "none", !apps.contains(where: { $0.slug == slug }) {
              Text(slug).tag(String?.some(slug))
            }
            ForEach(apps, id: \.slug) { app in
              Text(app.name).tag(String?.some(app.slug))
            }
          }.labelsHidden().disabled(!canMoveApp)
        }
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
      field("Parent") {
        Picker("Parent", selection: $draft.parent) {
          Text("None").tag(String?.none)
          if let ref = openingParent?.ref ?? draft.parent,
            !parents.contains(where: { $0.ref == ref })
          {
            Text(openingParent.map { ref + " " + $0.title } ?? ref).tag(String?.some(ref))
          }
          ForEach(parents, id: \.ref) { parent in
            Text(parent.ref + " " + parent.title).tag(String?.some(parent.ref))
          }
        }.labelsHidden()
      }
    }.onAppear { titleFocused = true }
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
