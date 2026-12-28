import Foundation

extension BinaryFloatingPoint {
    /// Coerce into a valid 0...1 progress/slider fraction. NaN or infinite
    /// inputs become 0 — passing NaN to a SwiftUI Slider or ProgressView
    /// produces CoreGraphics errors and broken layout, so all such values
    /// funnel through here.
    func safeFraction() -> Self {
        if isNaN || isInfinite { return 0 }
        return Swift.min(Swift.max(self, 0), 1)
    }
}

/// "1x", "1.5x", "1.25x" — up to two decimals, trailing zeros stripped.
/// (%.2g was wrong: two SIGNIFICANT digits renders 1.25 as "1.2".)
func formatSpeed(_ speed: Float) -> String {
    var s = String(format: "%.2f", speed)
    while s.hasSuffix("0") { s.removeLast() }
    if s.hasSuffix(".") { s.removeLast() }
    return s + "x"
}

func formatDuration(_ seconds: Int) -> String {
    let h = seconds / 3600
    let m = (seconds % 3600) / 60
    let s = seconds % 60
    if h > 0 {
        return String(format: "%d:%02d:%02d", h, m, s)
    }
    return String(format: "%d:%02d", m, s)
}

/// Decimal units, as the iPhone's own storage screens use and as `MyFbaRules.formatBytes` does:
/// the same download must not read "86 MB" on My FBA and "82.3 MB" on the Downloads screen.
func formatFileSize(_ bytes: Int64) -> String {
    if bytes <= 0 { return "" }
    if bytes < 1000 { return "\(bytes) B" }
    if bytes < 1_000_000 { return String(format: "%.1f KB", Double(bytes) / 1e3) }
    if bytes < 1_000_000_000 { return String(format: "%.1f MB", Double(bytes) / 1e6) }
    return String(format: "%.2f GB", Double(bytes) / 1e9)
}

/// What to say when FBA's server answers with an error status. Mirrors Android `httpErrorMessage`.
func httpErrorMessage(_ status: Int) -> String {
    switch status {
    case 404, 410: return "We couldn't find that on Free Buddhist Audio."
    case 429: return "Free Buddhist Audio is busy just now. Please try again in a moment."
    case 500...599: return "Free Buddhist Audio isn't responding just now. Please try again in a moment."
    default: return "Something went wrong. Please try again."
    }
}

func friendlyError(_ error: Error) -> String {
    // The API client wraps everything: a status the server sent, or the network error underneath.
    if case ErrorResponse.error(let status, _, _, let underlying) = error {
        if underlying is URLError { return "Connection error. Check your internet." }
        return httpErrorMessage(status)
    }
    let desc = error.localizedDescription.lowercased()
    if desc.contains("timeout") || desc.contains("connect") || desc.contains("host") {
        return "Connection error. Check your internet."
    }
    return error.localizedDescription
}

/// "bodhisattva ideal" → "Bodhisattva ideal" (menu labels are lower-case on the website).
func capitalizedFirst(_ s: String) -> String {
    guard let first = s.first else { return s }
    return String(first).uppercased() + s.dropFirst()
}

/// The first paragraph of a longer text, for a card that has room for a few lines only.
func firstParagraph(_ text: String) -> String {
    let lines = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines)
    return (lines.first ?? "").trimmingCharacters(in: .whitespaces)
}
