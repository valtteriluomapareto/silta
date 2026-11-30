import SiltaCore

/// The fields shared by the New Task and Edit Task sheets.
public struct AppTaskFields: Equatable, Sendable {
  /// The required title.
  public var title: String
  /// Optional Markdown description.
  public var description = ""
  /// Optional Markdown acceptance criteria.
  public var acceptance = ""
  /// An app slug. Nil inherits on creation and clears the app on edit.
  public var app: String?
  /// An explicit No app choice when creating a task, even when it has a parent.
  public var createsWithoutApp = false
  /// A parent task reference, for a subtask.
  public var parent: String?
  /// Backlog priority, from one (first) to three.
  public var priority = 2

  /// Starts a task with its title.
  public init(title: String) {
    self.title = title
  }

  /// Captures an existing task's editable values.
  public init(_ task: AppTask) {
    self.init(title: task.title)
    description = task.description
    acceptance = task.acceptance
    app = task.app
    parent = task.parent
    priority = task.priority
  }

  var creationAppUID: String?
  var creationParentUID: String?

  /// Retains the identity of explicit choices shown by the New Task sheet.
  public func keepingCreationChoices(app: AppMapApp?, parent: AppTask?) -> Self {
    var fields = self
    fields.creationAppUID = !createsWithoutApp && app?.slug == self.app ? app?.storedUID : nil
    fields.creationParentUID = parent?.ref == self.parent ? parent?.storedUID : nil
    return fields
  }

  public static func == (left: Self, right: Self) -> Bool {
    left.core == right.core && left.createsWithoutApp == right.createsWithoutApp
      && left.creationAppUID == right.creationAppUID
      && left.creationParentUID == right.creationParentUID
  }

  var core: TaskEditFields {
    TaskEditFields(
      title: title, description: description, acceptance: acceptance, priority: priority,
      app: app, parent: parent)
  }
}

/// The values used to create a human's todo task.
public typealias AppNewTask = AppTaskFields

/// An edit and the task and options seen when the form was opened.
public struct AppTaskEdit: Equatable, Sendable {
  let value: TaskFieldEdit

  /// Protects opening values and destinations against concurrent edits or reused identities.
  public init(
    original: AppTask, fields: AppTaskFields, app: AppMapApp? = nil, parent: AppTask? = nil
  ) {
    value = TaskFieldEdit(
      ref: original.ref, taskUID: original.storedUID, baseline: AppTaskFields(original).core,
      fields: fields.core, appUID: app?.slug == fields.app ? app?.storedUID : nil,
      parentUID: parent?.ref == fields.parent ? parent?.storedUID : nil)
  }
}

/// A committed edit's notices for the inspector.
public struct AppTaskEditReceipt: Equatable, Sendable {
  /// Direct open children that retained the task's previous app.
  public let childrenOnPreviousApp: [String]
}
