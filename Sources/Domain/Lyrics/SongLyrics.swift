import Foundation

package struct SongLyrics {
    package struct Line: Equatable {
        package let start: Double
        package let text: String
    }

    package let text: String
    package let lines: [Line]
    package let source: String?
    package let url: URL?

    package init(_ text: String, source: String? = nil, url: String? = nil) {
        self.text = text
        self.source = source
        self.url = url.flatMap(URL.init(string:))
        lines = Self.parse(text)
    }

    package func index(at seconds: Double) -> Int? {
        var lower = 0
        var upper = lines.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if lines[middle].start <= seconds {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return lower == 0 ? nil : lower - 1
    }

    private static func parse(_ text: String) -> [Line] {
        var offset = 0.0
        var entries: [Line] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            var body = raw.trimmingCharacters(in: .whitespaces)
            if body.hasPrefix("[offset:"), body.hasSuffix("]"),
               let ms = Int(body.dropFirst(8).dropLast()) {
                offset = Double(ms) / 1000
                continue
            }
            var times: [Double] = []
            while body.first == "[", let end = body.firstIndex(of: "]") {
                let parts = body[body.index(after: body.startIndex)..<end].split(separator: ":", maxSplits: 1)
                guard parts.count == 2, let minutes = UInt(parts[0]),
                      let seconds = Double(parts[1].replacingOccurrences(of: ":", with: ".")),
                      (0..<60).contains(seconds) else { break }
                times.append(Double(minutes) * 60 + seconds)
                body = body[body.index(after: end)...].trimmingCharacters(in: .whitespaces)
            }
            if times.isEmpty {
                if body.isEmpty || (body.hasPrefix("[") && body.hasSuffix("]")) { continue }
                return [] // Preserve mixed or untimed text in full.
            }
            for start in times { entries.append(Line(start: start, text: body)) }
        }
        guard entries.contains(where: { !$0.text.isEmpty }) else { return [] }
        return entries.sorted { $0.start < $1.start }.map {
            Line(start: max(0, $0.start - offset), text: $0.text)
        }
    }
}

package struct LyricSearchHit: Sendable {
    package let title: String
    package let artist: String

    package init(title: String, artist: String) {
        self.title = title
        self.artist = artist
    }
}
