import Foundation

/// A conservative screening result, not a determination of factual truth.
public enum ClaimGuardOutcome: String, Codable, Sendable {
    case passed
    case blocked
}

/// Requires every source token to remain in the same order. This intentionally
/// blocks most paraphrases. It cannot detect every change in meaning.
public enum ClaimGuard {
    public static func evaluate(source: String, proposed: String) -> ClaimGuardOutcome {
        let original = tokens(in: source)
        let revision = tokens(in: proposed)
        guard !original.isEmpty, !revision.isEmpty, original == revision else {
            return .blocked
        }
        return .passed
    }

    private static func tokens(in text: String) -> [String] {
        // Keep case: names and technology identifiers can change meaning when
        // capitalized differently (for example, US/us or Go/go).
        let normalized = text.precomposedStringWithCanonicalMapping
        // Preserve common technology names, numbers, currency, signs, and hyphens.
        // Punctuation separating ordinary words is ignored.
        let pattern = #"(?:[+-]?\d+(?:[.,]\d+)*%?)|(?:\.[Nn][Ee][Tt]\b)|(?:[\p{L}\p{N}]+(?:[+#]+|(?:[.'’\-][\p{L}\p{N}]+)*))|(?:[\p{S}%\-/\\&@#?!])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(normalized.startIndex..., in: normalized)
        return regex.matches(in: normalized, range: range).compactMap { match in
            Range(match.range, in: normalized).map { String(normalized[$0]) }
        }
    }
}
