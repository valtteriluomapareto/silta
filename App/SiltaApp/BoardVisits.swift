import Foundation
import SiltaAppSupport

/// The baseline stays frozen throughout a visit. Checkpoint only versions that reached
/// the viewport so a quit, a filter change or a concurrent refresh cannot clear others.
@MainActor final class BoardVisits {
  private let defaults: UserDefaults?
  private var memory: [String: [String: String]] = [:]
  private var dates: [String: Date] = [:]
  private var baseline: [String: String] = [:]
  private var key: String?
  private(set) var previous: Date?
  private(set) var token = 0

  init(defaults: UserDefaults?) { self.defaults = defaults }

  @discardableResult func begin(
    _ workspace: String, initial: [String: String], at date: Date = Date()
  ) -> Int {
    token += 1
    let name = "board.seen." + workspace
    key = name
    baseline = memory[name] ?? (defaults?.dictionary(forKey: name) as? [String: String]) ?? initial
    previous = dates[name] ?? defaults?.object(forKey: name + ".date") as? Date
    memory[name] = baseline
    dates[name] = date
    defaults?.set(baseline, forKey: name)
    defaults?.set(date, forKey: name + ".date")
    return token
  }

  func changed(_ uid: String, _ version: String) -> Bool {
    key != nil && baseline[uid] != version
  }

  func display(_ uid: String, _ version: String, visit: Int) {
    guard visit == token, let key, memory[key]?[uid] != version else { return }
    memory[key]?[uid] = version
    defaults?.set(memory[key], forKey: key)
  }

  func end() { key = nil }
}

extension AppBoard {
  nonisolated var cards: [AppTask] { todo + doing + review + proposals + recentlyDone }
}

extension AppModel {
  func updateBoardVisit() {
    guard route == .board, let workspace, let data = visibleData,
      let board = data.snapshot?.board, failure == nil
    else { return }
    let versions = Dictionary(
      uniqueKeysWithValues: board.cards.map { ($0.storedUID, $0.activity.version) })
    if boardVisit == nil {
      boardVisit = visits.begin(workspace, initial: versions, at: data.checkedAt)
    }
    boardVersions = versions
  }

  func leaveBoard() {
    visits.end()
    boardVisit = nil
    boardVersions = [:]
    boardFocus = .all
  }

  func displayed(_ task: AppTask, during visit: Int) {
    guard failure == nil, boardVersions[task.storedUID] == task.activity.version else { return }
    visits.display(task.storedUID, task.activity.version, visit: visit)
  }
}
