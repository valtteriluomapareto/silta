import Foundation

extension BriefDiscussion {
  /// Notes are historical. The current task and its last claim event determine ownership.
  func resume(
    _ original: TaskDetails, handoff: CommentDetails?, posts: [CommentDetails], shown: Set<String>
  ) throws -> [BriefSection] {
    var task = original
    let release = try TaskService.releases([original], in: db)[original.id]
    guard handoff != nil || release != nil else { return [] }
    // A deleted release is still a timeline boundary, never a displayable ref.
    let releasedAt = release.flatMap { ref in posts.first { $0.ref == ref } }
    task.resumeAvailable = release != nil
    if let releasedAt, !releasedAt.deleted { task.handedOff = releasedAt.ref }
    if let tracker = task.externalRef {
      return [BriefSection(id: "claim", text: "read-only: " + TaskError.shown(tracker) + "\n")]
    }
    var sections: [BriefSection] = []
    let archived = try TaskService.isArchived(task, at: now, in: db)
    if archived {
      sections.append(BriefSection(id: "claim", text: "archived\n"))
    }
    if let claim = TaskOverview.claim(task, at: now, caller: caller.description),
      !archived || task.claimedBy != nil
    {
      sections.append(ownership(claim, task: task))
    }
    if let boundary = releasedAt ?? handoff {
      sections += try updates(task, after: boundary, posts: posts, shown: shown)
    }
    if caller != service.environment.human,
      let question = posts.first(where: {
        $0.kind == "question" && !$0.deleted && $0.resolvedAt == nil && $0.answered == false
          && $0.mentions.contains(service.environment.human.description)
      })
    {
      sections.append(
        BriefSection(id: "questions", text: "question for maintainer: \(question.ref)\n"))
    }
    if !archived, task.status == "doing",
      let step = TaskOverview.firstOpenStep(
        in: task.plan, boxes: MarkdownPlan.checkboxes(task.plan))
    {
      sections.append(BriefSection(id: "next_step", text: "first unchecked step:\n> \(step)\n"))
    }
    return sections
  }

  private func ownership(_ claim: TaskOverview.Claim, task: TaskDetails) -> BriefSection {
    let description =
      switch claim {
      case .mine: "held by you"
      case .other: "held by " + TaskError.shown(task.claimedBy ?? "")
      case .expired: "expired"
      case .unreadable: "unreadable"
      case .unclaimed: "unclaimed"
      case .handedOff:
        "released" + (task.handedOff.map { " by " + $0 } ?? "")
          + "\nafter inspection, if still available: \(command) task start \(task.ref)"
      }
    return BriefSection(id: "claim", text: "claim: \(description)\n")
  }

  /// The timeline already sorts equal timestamps by id. Retain the newest visible
  /// decision even when a later block, question or plan edit wins the activity slot.
  private func updates(
    _ task: TaskDetails, after boundary: CommentDetails, posts: [CommentDetails], shown: Set<String>
  ) throws -> [BriefSection] {
    let highlights = try TaskService.highlights([task], in: db)[task.id] ?? TaskHighlights()
    let latest = TaskActivity(task, highlights)
    let later = posts.drop(while: { $0.id != boundary.id }).dropFirst()
    var updates: [BriefSection] = []
    if let decision = later.last(where: {
      $0.kind == "decision" && !$0.deleted
        && ($0.resolvedAt == nil || ($0.replyTo != nil && $0.replyTo == highlights.handoff?.ref))
    }), !shown.contains(decision.ref) {
      updates.append(update("decision " + decision.ref, decision.body))
    }
    if let ref = latest.comment {
      if !["decision", "handoff"].contains(latest.kind), !shown.contains(ref),
        later.contains(where: { $0.ref == ref })
      {
        updates.append(update(latest.kind + " " + ref, latest.text))
      }
    } else if latest.at > boundary.createdAt,
      !["created", "block", "claim", "handoff"].contains(latest.kind)
    {
      updates.append(update("\(latest.kind) on \(task.ref) at \(latest.at)", latest.text))
    }
    return updates
  }

  private func update(_ source: String, _ body: String) -> BriefSection {
    BriefSection(
      id: "update", text: "update: \(HumanText.line(source))\n> \(TaskOverview.excerpt(body))\n")
  }
}
