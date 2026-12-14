import ArgumentParser
import SiltaCore

struct TaskListCommand: OutputCommand {
  static let configuration = CommandConfiguration(
    commandName: "ls",
    abstract: "List workspace tasks, including your own proposals.",
    discussion: """
      Work the backlog: silta task ls --status todo
      Scan recent activity: silta task ls --overview
      """)

  static let dataShape = Shape.object(["tasks": .array(TaskOutput.summaryShape)])

  static let workspaceSource = WorkspaceSource.option

  @OptionGroup(title: "Global Options") var global: GlobalOptions

  @Option(
    help: ArgumentHelp(
      "Show this status: \(TaskService.statuses.joined(separator: ", ")); default is all.")
  ) var status: String?

  @Option(help: "Show this app; default is all.") var app: String?

  var appSlug: String? { app }

  @Option(help: "Show tasks blocked on this task, ext:party or URL; default is any.")
  var on: String?

  @Option(help: "Show tasks linking an exact URL or commit; default is any.")
  var link: String?

  @Option(help: "Show this topic; default is all.") var topic: String?

  @Flag(help: "Show tasks created or claimed by this exact actor.") var mine = false

  @Flag(help: "Include other actors' proposals; --status proposed implies it.")
  var proposed = false

  @Flag(help: "Include tasks promoted to a tracker.") var promoted = false

  @Flag(help: "Include archived tasks.") var archived = false

  @Flag(help: "Show updates, next steps, blockers and questions.") var overview = false

  func execute(_ context: CommandContext) throws -> CommandOutput {
    var filter = TaskFilter()
    filter.status = status
    filter.on = on
    filter.link = link
    filter.app = app
    filter.topic = topic
    filter.mine = mine
    filter.proposed = proposed
    filter.promoted = promoted
    filter.archived = archived
    let (tasks, warnings) = try TaskService(environment: context.environment, workspace: global.ws)
      .listWithWarnings(filter, overview: overview)
    let workspace = context.taskWorkspace(global.ws)
    let text: String
    if tasks.isEmpty {
      text = "No tasks."
    } else if overview {
      let viewer = TaskOverviewText(
        callerIsMaintainer: context.environment.actor == context.environment.human)
      text = viewer.render(tasks, workspace: workspace)
    } else {
      text = tasks.map(TaskOutput.summary).joined(separator: "\n")
    }
    return CommandOutput(
      text: text, quiet: text, data: Data(tasks: tasks.map(TaskSummary.init)), warnings: warnings
    )
    .reporting(workspace)
  }

  private struct Data: Encodable {
    let tasks: [TaskSummary]
  }
}

/// The fields of `TaskOutput.summaryShape`; bodies come from `task show`. Links are
/// short and masked as in `show`, and they find a task by its issue URL.
private struct TaskSummary: Encodable {
  let ref: String
  let title: String
  let status: String
  let priority: Int
  let app: String?
  let parent: String?
  let claimedBy: String?
  let claimedAt: String?
  let externalRef: String?
  let waiting: TaskWaiting?
  let followUpAt: String?
  let createdBy: String
  let createdAt: String
  let updatedAt: String
  let archived: Bool
  let links: [TaskLink]
  let overview: TaskOverview?

  init(_ task: TaskDetails) {
    ref = task.ref
    title = task.title
    status = task.status
    priority = task.priority
    app = task.app
    parent = task.parent
    claimedBy = task.claimedBy
    claimedAt = task.claimedAt
    externalRef = task.externalRef
    waiting = task.waiting
    followUpAt = task.followUpAt
    createdBy = task.createdBy
    createdAt = task.createdAt
    updatedAt = task.updatedAt
    archived = task.archived
    links = task.links
    overview = task.overview
  }

  enum CodingKeys: String, CodingKey {
    case ref, title, status, priority, app, parent, waiting, archived, links, overview
    case claimedBy = "claimed_by"
    case claimedAt = "claimed_at"
    case externalRef = "external_ref"
    case followUpAt = "follow_up_at"
    case createdBy = "created_by"
    case createdAt = "created_at"
    case updatedAt = "updated_at"
  }
}
