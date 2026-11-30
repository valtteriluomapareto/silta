import AppKit
import SwiftUI

/// A task-form choice stays in the draft until a row or explicit action is chosen.
struct TaskSearchPicker: View {
  let title: String
  let prompt: String
  let choices: [TaskPickerChoice]
  var selected: TaskPickerChoice?
  var pinned: [TaskPickerChoice] = []
  var additionalChoice: ((String) -> TaskPickerChoice?)?
  var manualReference: ((String) -> String?)?
  @Binding var expanded: Bool
  let choose: (TaskPickerChoice.Key) -> Void

  @State private var query = ""
  @State private var reference = ""
  @State private var enteringReference = false
  @State private var cursor = TaskPickerCursor()
  @FocusState private var field: Field?

  private enum Field { case search, reference }
  private let rowHeight: CGFloat = 36

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title).font(.system(size: 12, weight: .semibold))
      if selected != nil || !expanded { summary }
      if expanded {
        if enteringReference { referenceField } else { search }
      }
    }.onChange(of: expanded, initial: true) {
      if expanded {
        field = .search
      } else {
        clear()
      }
    }
  }

  private var summary: some View {
    HStack(spacing: 8) {
      if let selected {
        Text(selected.title).lineLimit(1)
        if let detail = selected.detail {
          Text(detail).font(.system(size: 11, design: .monospaced))
            .foregroundStyle(Color("SecondaryInk")).lineLimit(1)
        }
      } else {
        Text("Choose " + title.lowercased()).foregroundStyle(Color("SecondaryInk"))
      }
      Spacer(minLength: 0)
      Button(expanded ? "Done" : selected == nil ? "Choose" : "Change") {
        expanded.toggle()
      }.accessibilityLabel((expanded ? "Close " : "Choose ") + title.lowercased())
    }.frame(minHeight: 24)
      .accessibilityElement(children: .contain)
      .accessibilityLabel(title + " selection")
  }

  private var search: some View {
    let results = TaskPickerChoice.matches(choices, query: query)
    let actions = pinned + [additionalChoice?(query)].compactMap { $0 }
    let matches = results + actions
    let active = cursor.active(in: matches.map(\.id), defaultToFirst: !results.isEmpty)
    return VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass").foregroundStyle(Color("SecondaryInk"))
          .accessibilityHidden(true)
        TextField("Search " + title.lowercased(), text: $query, prompt: Text(prompt))
          .textFieldStyle(.plain).focused($field, equals: .search)
          .onKeyPress(keys: [.upArrow, .downArrow, .return, .escape]) { key in
            handle(key, choices: matches, defaultToFirst: !results.isEmpty)
          }
        if !query.isEmpty {
          Button {
            query = ""
            field = .search
          } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(Color("SecondaryInk"))
          }.buttonStyle(.plain).accessibilityLabel("Clear search")
        }
      }.padding(.horizontal, 8).padding(.vertical, 6)
        .background(Color("Card"), in: .rect(cornerRadius: 6))
        .overlay(
          RoundedRectangle(cornerRadius: 6).strokeBorder(
            field == .search ? Color.accentColor : Color("PaneBorder")))
      if results.isEmpty {
        Text(
          query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "No choices available" : "No matches"
        )
        .font(.callout).foregroundStyle(Color("SecondaryInk")).padding(8)
      } else {
        resultList(results, active: active)
        if results.count > TaskPickerChoice.visibleRows {
          Text("\(results.count) matches · Scroll for more").font(.caption)
            .foregroundStyle(Color("SecondaryInk")).padding(.horizontal, 6)
        } else if choices.count > results.count,
          query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
          Text("Type to search all \(choices.count) choices").font(.caption)
            .foregroundStyle(Color("SecondaryInk")).padding(.horizontal, 6)
        }
      }
      ForEach(actions) { choice in
        row(choice, highlighted: choice.id == active)
      }
    }.onChange(of: query) {
      cursor = TaskPickerCursor()
    }.onChange(of: results.count) {
      announce(results.count)
    }.onChange(of: field) {
      if field == .search { announce(results.count) }
    }
  }

  private func resultList(_ choices: [TaskPickerChoice], active: TaskPickerChoice.Key?) -> some View
  {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(choices) { choice in
            row(choice, highlighted: active == choice.id).id(choice.id)
          }
        }
      }.frame(height: CGFloat(min(choices.count, TaskPickerChoice.visibleRows)) * rowHeight)
        .scrollBounceBehavior(.basedOnSize)
        .background(Color("Card"), in: .rect(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color("PaneBorder")))
        .onChange(of: active) {
          if let active, choices.contains(where: { $0.id == active }) { proxy.scrollTo(active) }
        }
    }
  }

  private func row(_ choice: TaskPickerChoice, highlighted: Bool) -> some View {
    let committed = selected?.id == choice.id
    let active = highlighted && field == .search
    return Button {
      select(choice.id)
    } label: {
      HStack(spacing: 6) {
        Image(systemName: committed ? "checkmark" : choice.icon ?? "circle")
          .opacity(committed || choice.icon != nil ? 1 : 0)
          .foregroundStyle(Color.accentColor)
          .frame(width: 16).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 1) {
          Text(choice.title).lineLimit(1)
          if let detail = choice.detail {
            Text(detail).font(.system(size: 11, design: .monospaced))
              .foregroundStyle(Color("SecondaryInk")).lineLimit(1)
          }
        }
        Spacer(minLength: 0)
        if active {
          Image(systemName: "return").foregroundStyle(Color("SecondaryInk"))
            .accessibilityHidden(true)
        }
      }.padding(.horizontal, 7).frame(height: rowHeight)
        .background(active ? Color.accentColor.opacity(0.14) : .clear, in: .rect(cornerRadius: 5))
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
      .accessibilityLabel([choice.title, choice.detail].compactMap { $0 }.joined(separator: ", "))
      .accessibilityAddTraits(committed ? .isSelected : [])
  }

  private var referenceField: some View {
    let candidate = manualReference?(reference)
    return HStack {
      Button("Back to search", systemImage: "chevron.left") { backToSearch() }.labelStyle(.iconOnly)
      TextField(title + " reference", text: $reference)
        .textFieldStyle(.roundedBorder).focused($field, equals: .reference)
        .onKeyPress(keys: [.return, .escape]) { key in
          guard key.modifiers.isEmpty else { return .ignored }
          if key.key == .escape {
            expanded = false
          } else if let candidate {
            select(.reference(candidate))
          }
          return .handled
        }
      Button("Use reference") {
        if let candidate { select(.reference(candidate)) }
      }.disabled(candidate == nil)
    }
  }

  private func handle(
    _ press: KeyPress, choices: [TaskPickerChoice], defaultToFirst: Bool
  ) -> KeyPress.Result {
    guard press.modifiers.isEmpty else { return .ignored }
    let ids = choices.map(\.id)
    switch press.key {
    case .upArrow, .downArrow:
      cursor.move(press.key == .upArrow ? -1 : 1, in: ids, defaultToFirst: defaultToFirst)
      if let active = cursor.active(in: ids, defaultToFirst: defaultToFirst),
        let row = choices.first(where: { $0.id == active })
      {
        announce([row.title, row.detail].compactMap { $0 }.joined(separator: ", "))
      }
    case .return:
      if let active = cursor.active(in: ids, defaultToFirst: defaultToFirst) { select(active) }
    case .escape: expanded = false
    default: return .ignored
    }
    return .handled
  }

  private func announce(_ count: Int) {
    guard field == .search else { return }
    announce(count == 1 ? "1 result" : "\(count) results")
  }

  private func announce(_ message: String) {
    guard let window = NSApp.keyWindow else { return }
    NSAccessibility.post(
      element: window, notification: .announcementRequested,
      userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
  }

  private func select(_ id: TaskPickerChoice.Key) {
    if id == .manual {
      enteringReference = true
      field = .reference
    } else {
      choose(id)
      expanded = false
    }
  }

  private func backToSearch() {
    reference = ""
    enteringReference = false
    field = .search
  }

  private func clear() {
    field = nil
    query = ""
    reference = ""
    enteringReference = false
    cursor = TaskPickerCursor()
  }
}

/// Keeps the sheet footer visible when a picker expands.
struct TaskSheetFields<Content: View>: View {
  @ViewBuilder let content: () -> Content
  @State private var height: CGFloat = 420

  var body: some View {
    ScrollView {
      content().padding(3).onGeometryChange(
        for: CGFloat.self, of: { $0.size.height }, action: { height = $0 })
    }.frame(height: min(height, 470)).padding(.horizontal, -3)
      .scrollBounceBehavior(.basedOnSize)
  }
}
