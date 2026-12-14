import SiltaAppSupport
import SwiftUI

struct BoardView: View {
  @Bindable var model: AppModel
  @AppStorage(SeaInspectorMetrics.storageKey) private var inspectorWidth = SeaInspectorMetrics.width

  var body: some View {
    Group {
      if let data = model.visibleData, let snapshot = data.snapshot {
        let changed = Set(
          model.boardVersions.compactMap { uid, version in
            model.visits.changed(uid, version) ? uid : nil
          })
        let content = BoardContent(
          snapshot: snapshot, apps: data.map?.apps ?? [],
          filter: model.boardFilter, search: model.search, colours: model.chosenAppColours,
          focus: model.boardFocus, changed: changed)
        VStack(alignment: .leading, spacing: 14) {
          ViewThatFits(in: .horizontal) {
            filters(content)
            ScrollView(.horizontal) { filters(content) }.scrollIndicators(.hidden)
          }.fixedSize(horizontal: false, vertical: true)
          Divider()
          if content.hiddenMatches > 0 {
            hidden(content)
          }
          if model.boardFocus == .all {
            GeometryReader { geometry in
              let compact = geometry.size.width < 900
              let groups =
                geometry.size.width < 440
                ? [["Waiting", "Doing", "Review", "Todo", "Proposed", "Done · last 7 days"]]
                : compact
                  ? [["Waiting", "Todo", "Proposed"], ["Doing", "Review", "Done · last 7 days"]]
                  : [
                    ["Todo", "Proposed"], ["Doing"], ["Waiting"], ["Review", "Done · last 7 days"],
                  ]
              HStack(alignment: .top, spacing: 12) {
                ForEach(groups, id: \.self) { titles in
                  ScrollView {
                    LazyVStack(alignment: .leading, spacing: 11) {
                      ForEach(titles, id: \.self) { title in
                        if let lane = content.lanes.first(where: { $0.title == title }) {
                          laneView(lane, content: content)
                        }
                      }
                    }.padding(3)
                  }.frame(maxWidth: .infinity)
                }
              }
            }
          } else {
            focused(content)
          }
        }
      }
    }.foregroundStyle(Color("Ink"))
      .seaInspector(isPresented: model.boardInspectorPresented, width: $inspectorWidth) {
        TaskInspector(model: model)
      }
  }

  private func filters(_ content: BoardContent) -> some View {
    HStack(spacing: 4) {
      ForEach(BoardFocus.allCases, id: \.self) { focus in
        let selected = focus == model.boardFocus
        Button {
          model.boardFocus = focus
        } label: {
          HStack(spacing: 5) {
            switch focus {
            case .changed: StatusDot(color: Color("TideText"))
            case .waiting: Image(systemName: "pause.circle")
            case .needsMe: Image(systemName: "flag").foregroundStyle(Color("Warning"))
            case .all: EmptyView()
            }
            Text(focus.rawValue)
            if focus != .all {
              Text(content.totals[focus, default: 0], format: .number).monospacedDigit()
            }
          }.font(.system(size: 13, weight: selected ? .semibold : .medium))
            .foregroundStyle(Color(selected ? "TideText" : "Ink"))
            .padding(.horizontal, 10).frame(height: 30)
            .background(selected ? Color("Card") : .clear, in: .rect(cornerRadius: 9))
            .contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
      }.fixedSize()
      Spacer(minLength: 0)
      if let previous = model.visits.previous {
        ViewThatFits {
          Text("Since \(previous.formatted(.dateTime.weekday().hour().minute()))")
          Text("Since last visit")
          EmptyView()
        }.font(.system(size: 12)).foregroundStyle(Color("SecondaryInk"))
      }
    }
  }

  private func hidden(_ content: BoardContent) -> some View {
    HStack {
      let count = content.hiddenMatches
      Text("Search and filters hide \(count) \(count == 1 ? "task" : "tasks")")
      Button("Clear search and filters") {
        model.search = ""
        model.resetBoardFilter()
      }.buttonStyle(.link)
    }.font(.system(size: 12)).foregroundStyle(Color("SecondaryInk"))
  }

  @ViewBuilder private func focused(_ content: BoardContent) -> some View {
    if content.matches.isEmpty {
      let caughtUp = model.boardFocus == .changed && content.hiddenMatches == 0
      ContentUnavailableView {
        Label(
          caughtUp ? "No changes since your last visit" : "No matching tasks",
          systemImage: caughtUp ? "checkmark.circle" : "magnifyingglass")
      } actions: {
        if caughtUp, let count = content.totals[.needsMe], count > 0 {
          Button("Needs me · \(count)") { model.boardFocus = .needsMe }
        }
      }
    } else {
      HStack {
        Text("\(content.matches.count) \(content.matches.count == 1 ? "task" : "tasks")")
          .font(.system(size: 14, weight: .semibold))
        Spacer()
        Text(
          model.boardFocus == .changed
            ? "Latest first"
            : model.boardFocus == .waiting ? "Follow-up date" : "Most urgent first"
        )
        .font(.system(size: 12)).foregroundStyle(Color("SecondaryInk"))
      }
      ScrollView {
        LazyVStack(spacing: 10) {
          ForEach(content.matches, id: \.storedUID) { task in
            card(task, content)
          }
        }.padding(3)
      }.id(model.boardFocus)
    }
  }

  @ViewBuilder private func laneView(_ lane: BoardContent.Lane, content: BoardContent) -> some View
  {
    let title = lane.title
    HStack(spacing: 7) {
      if title == "Todo" {
        Circle().strokeBorder(Color("ShoreInk"), lineWidth: 1.5).frame(width: 8, height: 8)
      } else if title == "Waiting" || title == "Proposed" {
        Image(systemName: title == "Waiting" ? "pause.circle" : "flag")
          .font(.system(size: 12)).foregroundStyle(Color("Warning"))
      } else {
        StatusDot(
          color: Color(title == "Doing" ? "TideText" : title == "Review" ? "Warning" : "Success"))
      }
      Text(title).font(.system(size: 13, weight: .semibold))
      Spacer(minLength: 0)
      Text(lane.tasks.count, format: .number).font(.system(size: 12))
        .foregroundStyle(Color("ShoreInk"))
    }.padding(.horizontal, 4).padding(.top, 5).accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isHeader)
    if lane.tasks.isEmpty {
      Text(model.search.isEmpty ? "No tasks" : "No matches")
        .font(.system(size: 12)).foregroundStyle(Color("ShoreInk")).padding(.vertical, 6)
    }
    ForEach(lane.tasks, id: \.storedUID) { task in
      card(task, content)
    }
  }

  private func card(_ task: AppTask, _ content: BoardContent) -> some View {
    let visit = model.boardVisit
    return BoardCard(model: model, content: content, signal: content.signal(task))
      .onScrollVisibilityChange(threshold: 0.5) { visible in
        if visible, let visit { model.displayed(task, during: visit) }
      }.id("\(visit ?? 0):\(model.failure == nil):\(task.storedUID):" + task.activity.version)
  }
}
