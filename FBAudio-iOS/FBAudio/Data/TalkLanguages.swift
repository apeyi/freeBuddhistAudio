import Foundation

/// The "Talk languages" setting: which languages' talks appear in New on FBA, Popular, the
/// other site lists and search results. Pure rules; the choice is stored by AppSettings and
/// sent to FBA as the `languages` parameter. No language ticked means every language.
/// Mirrors Android `TalkLanguages`.
enum TalkLanguages {
    static let defaultSelection: Set<String> = ["en"]

    /// The order the design lists them in; anything FBA adds later follows, A to Z.
    static let order = ["en", "hi", "de", "es", "fr", "nl", "no", "pl", "pt", "ru", "fi", "sv"]

    private static let filteredLists: Set<String> = ["latest", "popular", "introductions", "meditation", "remastered"]

    /// The site lists FBA filters by language (on any other list the parameter is an error).
    static func appliesTo(_ listType: String) -> Bool {
        filteredLists.contains(listType.lowercased().replacingOccurrences(of: "_", with: ""))
    }

    /// The choice for someone updating from the old English only switch.
    static func fromLegacy(_ englishOnly: Bool?) -> Set<String> {
        englishOnly == false ? [] : defaultSelection
    }

    static func toggle(_ selected: Set<String>, _ code: String) -> Set<String> {
        var out = selected
        if out.contains(code) { out.remove(code) } else { out.insert(code) }
        return out
    }

    static func isEnglishOnly(_ selected: Set<String>) -> Bool { selected == defaultSelection }

    /// What to send as `languages`, or nil for every language. Codes FBA no longer lists are
    /// dropped (an unknown code is an error there); `known` empty means the list is not loaded.
    static func param(_ selected: Set<String>, known: Set<String> = []) -> [String]? {
        var clean = Set<String>()
        for code in selected {
            let c = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if c.count >= 2 && c.count <= 3 { clean.insert(c) }
        }
        let usable = known.isEmpty ? clean : clean.filter { known.contains($0) }
        let sorted = sort(usable)
        return sorted.isEmpty ? nil : sorted
    }

    /// Codes in the design's order.
    static func sort<C: Collection>(_ codes: C) -> [String] where C.Element == String {
        func rank(_ code: String) -> Int { order.firstIndex(of: code) ?? order.count }
        return codes.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            return ra != rb ? ra < rb : a < b
        }
    }

    /// A language's row label: its own name, with the English name added for Hindi as designed.
    static func label(code: String, name: String, nativeName: String) -> String {
        let native = isBlank(nativeName) ? name : nativeName
        if code == "hi" && !isBlank(name) && native.caseInsensitiveCompare(name) != .orderedSame {
            return "\(native) (\(name))"
        }
        return native
    }

    /// The value shown on the Settings row: "English", "English, Deutsch", "3 languages", "All languages".
    static func summary(_ selected: Set<String>, names: [String: String]) -> String {
        let codes = sort(selected)
        if codes.isEmpty { return "All languages" }
        if codes.count > 2 { return "\(codes.count) languages" }
        return codes.map { code in names[code] ?? (code == "en" ? "English" : code.uppercased()) }
            .joined(separator: ", ")
    }

    private static func isBlank(_ s: String) -> Bool {
        s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
