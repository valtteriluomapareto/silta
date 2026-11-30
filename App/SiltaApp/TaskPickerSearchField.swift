import AppKit
import SwiftUI

/// Receives list navigation in the macOS field editor before it moves the text caret.
struct TaskPickerSearchField: NSViewRepresentable {
  enum Command { case up, down, choose, close }

  let label: String
  let prompt: String
  @Binding var text: String
  @Binding var focused: Bool
  let focusRequest: Int
  let command: (Command) -> Void
  @Environment(\.isEnabled) private var enabled

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeNSView(context: Context) -> SearchTextField {
    let field = SearchTextField()
    field.isEditable = true
    field.isSelectable = true
    field.isBezeled = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.usesSingleLineMode = true
    field.setContentHuggingPriority(.defaultLow, for: .horizontal)
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    field.font = .systemFont(ofSize: NSFont.systemFontSize)
    field.delegate = context.coordinator
    return field
  }

  func updateNSView(_ field: SearchTextField, context: Context) {
    let coordinator = context.coordinator
    coordinator.input = self
    field.isEnabled = enabled
    if field.stringValue != text { field.stringValue = text }
    field.placeholderString = prompt
    field.setAccessibilityLabel(label)
    if coordinator.focusRequest != focusRequest {
      coordinator.focusRequest = focusRequest
      field.requestFocus()
    }
  }

  final class SearchTextField: NSTextField {
    private var focusPending = false

    func requestFocus() {
      focusPending = true
      focusWhenAttached()
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      focusWhenAttached()
    }

    private func focusWhenAttached() {
      guard focusPending, window != nil else { return }
      Task { @MainActor [weak self] in
        guard let self, focusPending, let window, window.makeFirstResponder(self) else { return }
        focusPending = false
        (delegate as? Coordinator)?.input.focused = true
      }
    }
  }

  @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
    var input: TaskPickerSearchField
    var focusRequest: Int?

    init(_ input: TaskPickerSearchField) {
      self.input = input
    }

    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSTextField else { return }
      input.text = field.stringValue
    }

    func controlTextDidBeginEditing(_ notification: Notification) {
      input.focused = true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
      Task { @MainActor in input.focused = false }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector)
      -> Bool
    {
      let modifiers = NSApp.currentEvent?.modifierFlags ?? []
      guard !textView.hasMarkedText(),
        modifiers.isDisjoint(with: [.command, .control, .option, .shift])
      else {
        return false
      }
      switch selector {
      case #selector(NSResponder.moveUp(_:)): input.command(.up)
      case #selector(NSResponder.moveDown(_:)): input.command(.down)
      case #selector(NSResponder.insertNewline(_:)): input.command(.choose)
      case #selector(NSResponder.cancelOperation(_:)): input.command(.close)
      default: return false
      }
      return true
    }
  }
}
