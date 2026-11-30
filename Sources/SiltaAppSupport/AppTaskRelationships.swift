import Foundation
import SiltaCore

public enum AppRelationshipKind: String, CaseIterable, Equatable, Sendable {
  case task
  case party = "ext"
  case document = "doc"
  case url
}

public struct AppRelationshipDocument: Equatable, Sendable {
  public let reference: String
  public let title: String
  let uid: String
}

public struct AppRelationshipOptions: Equatable, Sendable {
  public let documents: [AppRelationshipDocument]
  public let parties: [String]
}

/// A picker keeps the identity it showed. Typed text resolves at save.
public struct AppRelationshipTarget: Equatable, Sendable {
  public let kind: AppRelationshipKind
  let reference: String
  let uid: String?

  public init(kind: AppRelationshipKind, text: String) {
    self.kind = kind
    let prefix = kind.rawValue + ":"
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    reference = value.hasPrefix(prefix) ? value : prefix + value
    uid = nil
  }

  /// Canonical party reference accepted by the blocker form.
  public static func partyReference(_ text: String) -> String? {
    let target = Self(kind: .party, text: text)
    return TaskBlock.party(target.reference).map { "ext:" + $0 }
  }

  /// Accepts the shape of an unpinned document reference. The writer resolves it in the workspace.
  public static func documentReference(_ text: String) -> String? {
    let target = Self(kind: .document, text: text)
    return try? DocService.documentFilter(target.reference).map { "doc:" + $0 }  // invalid input
  }

  public init(task: AppTask) {
    kind = .task
    reference = "task:" + task.ref
    uid = task.storedUID
  }

  public init(document: AppRelationshipDocument) {
    kind = .document
    reference = document.reference
    uid = document.uid
  }

  func scope(taskUID: String) -> TaskRelationshipScope {
    TaskRelationshipScope(sourceUID: taskUID, kind: kind.rawValue, targetUID: uid)
  }
}

public struct AppTaskBlockForm: Equatable, Sendable {
  let task: String
  let taskUID: String
  let target: AppRelationshipTarget
  let reason: String
  let followUpDays: Int?

  public init(task: AppTask, target: AppRelationshipTarget, reason: String, followUpDays: Int?) {
    self.task = task.ref
    taskUID = task.storedUID
    self.target = target
    self.reason = reason
    self.followUpDays = followUpDays
  }
}

public enum AppTaskLinkRelation: String, CaseIterable, Equatable, Sendable {
  case cites, relates, source
}

public struct AppTaskLinkForm: Equatable, Sendable {
  let task: String
  let taskUID: String
  let target: AppRelationshipTarget
  let relation: AppTaskLinkRelation

  public init(task: AppTask, target: AppRelationshipTarget, relation: AppTaskLinkRelation = .cites)
  {
    self.task = task.ref
    taskUID = task.storedUID
    self.target = target
    self.relation = relation
  }
}

/// Describes a displayed outgoing link without making its stored identity public.
public struct AppTaskLinkRemoval: Equatable, Sendable {
  let task: String
  let taskUID: String
  let relationship: TaskRelationshipLink

  public init?(task: AppTask, link: AppTaskLink) {
    guard let relationship = link.relationship else { return nil }
    self.task = task.ref
    taskUID = task.storedUID
    self.relationship = relationship
  }
}

extension AppReader {
  /// Reads current document and known external-party choices without changing the workspace.
  public func relationshipOptions(workspace: String, kind: AppRelationshipKind? = nil) throws
    -> AppRelationshipOptions
  {
    try Self.checked(home: environment.home.url) {
      try checkSchema()
      let options = try TaskService(environment: environment, workspace: workspace)
        .relationshipOptions(
          includingDocuments: kind == nil || kind == .document,
          includingParties: kind == nil || kind == .party)
      return AppRelationshipOptions(
        documents: options.documents.map {
          AppRelationshipDocument(reference: $0.reference, title: $0.title, uid: $0.uid)
        }, parties: options.parties)
    }
  }
}
