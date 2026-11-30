import Foundation
import Observation
import SiltaAppSupport

@MainActor @Observable
final class TaskRelationshipSession: Identifiable {
  let id: ActionTarget
  let action: TaskRelationshipAction
  let original: AppTask
  let tasks: [AppTask]
  enum OptionsState { case idle, loading, ready, failed }

  private(set) var options: AppRelationshipOptions?
  private(set) var optionsState = OptionsState.idle
  private(set) var selected: TaskPickerChoice?
  private var target: AppRelationshipTarget?
  var kind = AppRelationshipKind.task {
    didSet {
      guard oldValue != kind else { return }
      selected = nil
      target = nil
      text = ""
    }
  }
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

  var choices: [TaskPickerChoice] {
    switch kind {
    case .task: tasks.map(TaskPickerChoice.init(task:))
    case .document:
      (options?.documents ?? []).map {
        TaskPickerChoice(id: .value($0.reference), title: $0.title, detail: $0.reference)
      }
    case .party:
      (options?.parties ?? []).map {
        TaskPickerChoice(id: .value($0), title: String($0.dropFirst(4)), detail: $0)
      }
    case .url: []
    }
  }

  func loadOptions(
    using read: @MainActor () async throws -> AppRelationshipOptions,
    canApply: @MainActor () -> Bool
  ) async {
    guard optionsState != .loading else { return }
    optionsState = .loading
    defer {
      if optionsState == .loading { optionsState = options == nil ? .idle : .ready }
    }
    do {
      let result = try await read()
      guard canApply(), !Task.isCancelled else { return }
      options = result
      optionsState = .ready
    } catch {
      guard canApply(), !Task.isCancelled else { return }
      optionsState = .failed
    }
  }

  func manualReference(_ text: String) -> String? {
    if kind == .document { return AppRelationshipTarget.documentReference(text) }
    guard kind == .task else { return nil }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let ref = trimmed.hasPrefix("task:") ? String(trimmed.dropFirst(5)) : trimmed
    guard let separator = original.ref.lastIndex(of: "-") else { return nil }
    let prefix = String(original.ref[...separator])
    guard ref.hasPrefix(prefix), let number = Int64(ref.dropFirst(prefix.count)), number > 0,
      ref == prefix + String(number)
    else { return nil }
    return ref
  }

  func newPartyChoice(_ text: String) -> TaskPickerChoice? {
    guard kind == .party, let ref = AppRelationshipTarget.partyReference(text),
      options?.parties.contains(ref) != true
    else { return nil }
    return TaskPickerChoice(id: .newParty(ref), title: "Use new party " + ref, icon: "plus")
  }

  func choose(_ id: TaskPickerChoice.Key) {
    switch id {
    case .value(let key):
      guard let choice = choices.first(where: { $0.id == id }),
        let picked = pickedTarget(key)
      else { return }
      selected = choice
      target = picked
    case .reference(let raw):
      guard let ref = manualReference(raw) else { return }
      if choices.contains(where: { $0.id == .value(ref) }) {
        choose(.value(ref))
      } else {
        selected = TaskPickerChoice(id: .reference(ref), title: ref)
        target = AppRelationshipTarget(kind: kind, text: ref)
      }
    case .newParty(let name):
      guard let choice = newPartyChoice(name), case .newParty(let ref) = choice.id else { return }
      selected = TaskPickerChoice(id: choice.id, title: String(ref.dropFirst(4)), detail: ref)
      target = AppRelationshipTarget(kind: .party, text: ref)
    default: return
    }
  }

  private func pickedTarget(_ key: String) -> AppRelationshipTarget? {
    switch kind {
    case .task: tasks.first { $0.ref == key }.map { AppRelationshipTarget(task: $0) }
    case .document:
      options?.documents.first { $0.reference == key }.map { AppRelationshipTarget(document: $0) }
    case .party: AppRelationshipTarget(kind: .party, text: key)
    case .url: nil
    }
  }

  private var destination: AppRelationshipTarget? {
    guard kind == .url else { return target }
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return AppRelationshipTarget(kind: .url, text: text)
  }
}
