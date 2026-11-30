import Foundation
import SiltaAppSupport

struct TaskPickerChoice: Equatable, Identifiable {
  enum Key: Hashable {
    case value(String)
    case none
    case inheritApp
    case manual
    case reference(String)
    case newParty(String)
  }

  static let visibleRows = 4

  let id: Key
  let title: String
  let detail: String?
  let icon: String?

  init(id: Key, title: String, detail: String? = nil, icon: String? = nil) {
    self.id = id
    self.title = title
    self.detail = detail
    self.icon = icon
  }

  init(task: AppTask) {
    self.init(
      id: .value(task.ref), title: task.title,
      detail: [task.ref, task.app].compactMap { $0 }.joined(separator: " · "))
  }

  init(app: AppMapApp) {
    self.init(id: .value(app.slug), title: app.name, detail: app.name == app.slug ? nil : app.slug)
  }

  static func matches(_ choices: [Self], query: String) -> [Self] {
    let phrase = folded(query).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !phrase.isEmpty else { return Array(choices.prefix(visibleRows)) }
    let words = phrase.split(whereSeparator: \.isWhitespace)
    var exact: [Self] = []
    var partial: [Self] = []
    for choice in choices {
      let title = folded(choice.title)
      let detail = folded(choice.detail ?? "")
      let key = choice.id.value.map(folded) ?? ""
      if [title, key, detail].contains(phrase) {
        exact.append(choice)
      } else if words.allSatisfy({ title.contains($0) || detail.contains($0) || key.contains($0) })
      {
        partial.append(choice)
      }
    }
    return exact + partial
  }

  private static func folded(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
  }
}

extension TaskPickerChoice.Key {
  var value: String? {
    guard case .value(let value) = self else { return nil }
    return value
  }
}

struct TaskPickerCursor {
  private var highlight: TaskPickerChoice.Key?

  func active(
    in ids: [TaskPickerChoice.Key], defaultToFirst: Bool = true
  ) -> TaskPickerChoice.Key? {
    if let highlight, ids.contains(highlight) { return highlight }
    return defaultToFirst ? ids.first : nil
  }

  mutating func move(_ offset: Int, in ids: [TaskPickerChoice.Key], defaultToFirst: Bool = true) {
    guard let current = active(in: ids, defaultToFirst: defaultToFirst),
      let index = ids.firstIndex(of: current)
    else {
      highlight = ids.first
      return
    }
    highlight = ids[min(max(0, index + offset), ids.count - 1)]
  }
}
