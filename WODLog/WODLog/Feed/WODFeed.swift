import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

struct FeedWOD: Hashable {
    let guid: String
    let title: String
    let date: Date
    let body: String
    let link: String
}

enum WODFeedService {
    /// The gym's WordPress post feed. (`/workout-wod/feed/` is only the comments feed.)
    static let feedURL = URL(string: "https://www.850crossfit.com/feed/")!

    static func fetch() async throws -> [FeedWOD] {
        var request = URLRequest(url: feedURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try RSSParser.parse(data)
    }
}

// MARK: - RSS parsing

final class RSSParser: NSObject, XMLParserDelegate {
    private var items: [FeedWOD] = []
    private var current: [String: String]?
    private var text = ""

    static func parse(_ data: Data) throws -> [FeedWOD] {
        let delegate = RSSParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw parser.parserError ?? URLError(.cannotParseResponse)
        }
        return delegate.items
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "item" { current = [:] }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        if elementName == "item" {
            if let item = current, let wod = Self.makeWOD(item) { items.append(wod) }
            current = nil
        } else if current != nil {
            current?[elementName] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        text = ""
    }

    private static func makeWOD(_ item: [String: String]) -> FeedWOD? {
        let title = HTMLText.decodeEntities(item["title"] ?? "")
        let html = item["content:encoded"].flatMap { $0.isEmpty ? nil : $0 } ?? item["description"] ?? ""
        let body = HTMLText.plain(html)
        let link = item["link"] ?? ""
        let guid = item["guid"].flatMap { $0.isEmpty ? nil : $0 } ?? link
        guard !guid.isEmpty else { return nil }
        let date = dateFromTitle(title) ?? item["pubDate"].flatMap(parsePubDate) ?? Date()
        return FeedWOD(guid: guid, title: title, date: date, body: body, link: link)
    }

    /// Titles look like "Thursday 12-17-26".
    static func dateFromTitle(_ title: String) -> Date? {
        guard let m = Pattern.firstMatch(#"(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})"#, in: title),
              let month = Int(m[1]), let day = Int(m[2]), var year = Int(m[3]) else { return nil }
        if year < 100 { year += 2000 }
        var c = DateComponents()
        c.year = year; c.month = month; c.day = day; c.hour = 12
        return Calendar.current.date(from: c)
    }

    static func parsePubDate(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return f.date(from: s)
    }
}

// MARK: - HTML -> plain text

enum HTMLText {
    static func plain(_ html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"</(p|div|h[1-6]|li|ul|ol)>"#, with: "\n\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"<li[^>]*>"#, with: "• ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        s = decodeEntities(s)

        var lines: [String] = []
        for raw in s.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if let last = lines.last, !last.isEmpty { lines.append("") }
            } else {
                lines.append(line)
            }
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    static func decodeEntities(_ input: String) -> String {
        var s = input
        let named: [String: String] = [
            "&nbsp;": " ", "&quot;": "\"", "&apos;": "'", "&lt;": "<", "&gt;": ">",
            "&ldquo;": "“", "&rdquo;": "”", "&lsquo;": "‘", "&rsquo;": "’",
            "&ndash;": "–", "&mdash;": "—", "&hellip;": "…", "&times;": "×",
        ]
        for (k, v) in named { s = s.replacingOccurrences(of: k, with: v) }

        // Numeric entities: &#8220; and &#x201C;
        for m in Pattern.allMatches(#"&#(x?)([0-9a-fA-F]+);"#, in: s).reversed() {
            let isHex = !m.groups[1].isEmpty
            if let code = UInt32(m.groups[2], radix: isHex ? 16 : 10), let scalar = Unicode.Scalar(code) {
                s.replaceSubrange(m.range, with: String(Character(scalar)))
            }
        }
        return s.replacingOccurrences(of: "&amp;", with: "&")
    }
}

// MARK: - Tiny NSRegularExpression helper

enum Pattern {
    struct Match {
        let range: Range<String.Index>
        let groups: [String]   // groups[0] is the whole match; missing groups are ""
        subscript(i: Int) -> String { i < groups.count ? groups[i] : "" }
    }

    static func allMatches(_ pattern: String, in s: String, caseInsensitive: Bool = true) -> [Match] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []) else { return [] }
        let ns = NSRange(s.startIndex..., in: s)
        return re.matches(in: s, range: ns).compactMap { r in
            guard let whole = Range(r.range, in: s) else { return nil }
            let groups = (0..<r.numberOfRanges).map { i -> String in
                Range(r.range(at: i), in: s).map { String(s[$0]) } ?? ""
            }
            return Match(range: whole, groups: groups)
        }
    }

    static func firstMatch(_ pattern: String, in s: String, caseInsensitive: Bool = true) -> Match? {
        allMatches(pattern, in: s, caseInsensitive: caseInsensitive).first
    }
}
