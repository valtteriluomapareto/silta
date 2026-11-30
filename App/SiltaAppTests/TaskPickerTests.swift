#if DEBUG
  @testable import SiltaApp
  import Testing

  @MainActor struct TaskPickerTests {
    @Test func findsAllMatchesByNameAndReferenceAndRanksExactMatchesFirst() {
      let choices =
        (1...8).map {
          TaskPickerChoice(id: .value("AC-\($0)"), title: "Order item \($0)", detail: "AC-\($0)")
        } + [TaskPickerChoice(id: .value("AC-80"), title: "order item 8", detail: "AC-80")]
      #expect(TaskPickerChoice.matches(choices, query: "   ").count == 4)
      #expect(TaskPickerChoice.matches(choices, query: "ORDER").count == 9)
      #expect(
        TaskPickerChoice.matches(choices, query: "ac-8").map(\.id) == [
          .value("AC-8"), .value("AC-80"),
        ])
      #expect(TaskPickerChoice.matches(choices, query: "item ac-7").map(\.id) == [.value("AC-7")])
      #expect(TaskPickerChoice.matches(choices, query: "invoice").isEmpty)
    }

    @Test func keyboardMovesPastTheVisibleRowsAndSettlesOnACurrentMatch() {
      let ids: [TaskPickerChoice.Key] = (1...6).map { .value("AC-\($0)") }
      var cursor = TaskPickerCursor()
      #expect(cursor.active(in: []) == nil)
      #expect(cursor.active(in: ids) == .value("AC-1"))
      for _ in 1...4 { cursor.move(1, in: ids) }
      #expect(cursor.active(in: ids) == .value("AC-5"))
      cursor.move(1, in: ids)
      cursor.move(1, in: ids)
      #expect(cursor.active(in: ids) == .value("AC-6"))
      #expect(cursor.active(in: [.value("AC-2")]) == .value("AC-2"))
      cursor.move(-1, in: ids)
      #expect(cursor.active(in: ids) == .value("AC-5"))
    }

    @Test func noMatchDoesNotChooseAPinnedActionWithoutMovingToIt() {
      let actions: [TaskPickerChoice.Key] = [.none, .inheritApp]
      var cursor = TaskPickerCursor()
      #expect(cursor.active(in: actions, defaultToFirst: false) == nil)
      cursor.move(1, in: actions, defaultToFirst: false)
      #expect(cursor.active(in: actions, defaultToFirst: false) == TaskPickerChoice.Key.none)
      cursor.move(1, in: actions, defaultToFirst: false)
      #expect(cursor.active(in: actions, defaultToFirst: false) == .inheritApp)
    }
  }
#endif
