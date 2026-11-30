import Foundation

/// A task link rendered using the shared reference vocabulary.
package struct TaskLink: Encodable, Equatable, Sendable {
  /// Describes the relationship to the target.
  package let rel: String

  /// Identifies an internal or external target.
  package let target: String

  package var relationship: TaskRelationshipLink?

  private enum CodingKeys: String, CodingKey { case rel, target }
}

extension TaskLink {
  /// Masks secrets in either literal or percent-encoded display targets.
  package var displayTarget: String { Self.displayTarget(target) }

  static func displayTarget(_ target: String) -> String {
    let literal = SecretGuard.redacted(target)
    let decoded =
      literal.removingPercentEncoding
      ?? literal.replacing(/%([0-9A-Fa-f]{2})/) { match in
        guard let byte = UInt8(match.output.1, radix: 16), byte < 128 else {
          return "\u{FFFD}"
        }
        return String(UnicodeScalar(byte))
      }
    guard decoded != literal else { return literal }
    let matches = SecretGuard.matches(in: decoded)
    return matches.isEmpty ? literal : SecretGuard.redacted(decoded, matches: matches)
  }
}
