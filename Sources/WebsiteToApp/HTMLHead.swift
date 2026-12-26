import Foundation

/// The few parts of a page's HTML that describe the site: its title, <meta> tags and <link> tags.
struct HTMLHead {
    let title: String?
    private let metas: [[String: String]]
    private let links: [[String: String]]

    init(html: String) {
        title = html.firstMatch(of: #/(?is)<title[^>]*>(.*?)</title>/#).map { Self.decodeEntities(String($0.1)) }
        metas = html.matches(of: #/(?is)<meta\s[^>]*>/#).map { Self.attributes(of: $0.0) }
        links = html.matches(of: #/(?is)<link\s[^>]*>/#).map { Self.attributes(of: $0.0) }
    }

    func meta(_ name: String) -> String? {
        let tag = metas.first { ($0["name"] ?? $0["property"])?.lowercased() == name }
        return tag?["content"]?.nonEmpty
    }

    /// The href of each link whose rel contains one of the given words, with that word.
    func links(rel wanted: Set<String>) -> [(rel: String, href: String)] {
        links.compactMap { link in
            guard let href = link["href"]?.nonEmpty else { return nil }
            let words = (link["rel"] ?? "").lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
            return words.first(where: wanted.contains).map { ($0, href) }
        }
    }

    private static func attributes(of tag: Substring) -> [String: String] {
        var result: [String: String] = [:]
        for match in tag.matches(of: #/([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/#) {
            let value = match.2 ?? match.3 ?? match.4 ?? ""
            result[match.1.lowercased()] = decodeEntities(String(value))
        }
        return result
    }

    private static func decodeEntities(_ text: String) -> String {
        let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ndash": "–",
                     "mdash": "—", "middot": "·", "bull": "•", "raquo": "»", "laquo": "«", "reg": "®", "trade": "™"]
        return text.replacing(#/&(#x[0-9a-fA-F]+|#\d+|\w+);/#) { match in
            let code = match.1
            let scalar: Unicode.Scalar? = if code.hasPrefix("#x") {
                UInt32(code.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init)
            } else if code.hasPrefix("#") {
                UInt32(code.dropFirst()).flatMap(Unicode.Scalar.init)
            } else { nil }
            return scalar.map { String($0) } ?? named[String(code)] ?? String(match.0)
        }
        .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
