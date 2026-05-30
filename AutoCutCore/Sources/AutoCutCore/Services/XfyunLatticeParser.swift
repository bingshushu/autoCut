import Foundation

public enum XfyunLatticeParser {
    public static func buildSegments(from orderResult: String) throws -> [AsrRemoteSegment] {
        guard let data = orderResult.data(using: .utf8) else {
            return []
        }
        let payload = try JSONSerialization.jsonObject(with: data)
        return buildSegments(from: payload)
    }

    public static func buildSegments(from payload: Any) -> [AsrRemoteSegment] {
        guard let root = payload as? [String: Any] else { return [] }
        let lattice = (root["lattice2"] as? [Any]) ?? (root["lattice"] as? [Any]) ?? []
        var segments: [AsrRemoteSegment] = []

        for item in lattice {
            guard let dict = item as? [String: Any],
                  let st = parseST(from: dict["json_1best"]) else {
                continue
            }

            var startMs = doubleValue(st["bg"]) ?? 0
            var endMs = doubleValue(st["ed"]) ?? 0
            let text = extractSentenceText(from: st)
            guard !text.isEmpty, endMs > startMs else { continue }

            let words = extractWords(from: st, sentenceStartMs: Int(startMs))
            if let first = words.first, let last = words.last {
                startMs = first.startMs
                endMs = last.endMs
            }

            segments.append(
                AsrRemoteSegment(
                    text: text,
                    startMs: startMs,
                    endMs: endMs,
                    words: words.isEmpty ? nil : words
                )
            )
        }
        return segments
    }

    private static func parseST(from json1Best: Any?) -> [String: Any]? {
        guard let json1Best else { return nil }
        if let string = json1Best as? String,
           let data = string.data(using: .utf8),
           let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return (payload["st"] as? [String: Any]) ?? payload
        }
        if let dict = json1Best as? [String: Any] {
            return (dict["st"] as? [String: Any]) ?? dict
        }
        return nil
    }

    private static func collectWSItems(from st: [String: Any]) -> [[String: Any]] {
        var items: [[String: Any]] = []
        for rt in st["rt"] as? [[String: Any]] ?? [] {
            for ws in rt["ws"] as? [[String: Any]] ?? [] {
                items.append(ws)
            }
        }
        return items
    }

    private static func wordText(from cw: [String: Any]) -> String {
        let text = cw["w"] as? String ?? ""
        let wp = cw["wp"] as? String ?? "n"
        if wp == "g" || text.isEmpty { return "" }
        return text
    }

    private static func extractSentenceText(from st: [String: Any]) -> String {
        var parts: [String] = []
        for ws in collectWSItems(from: st) {
            for cw in ws["cw"] as? [[String: Any]] ?? [] {
                let text = wordText(from: cw)
                if !text.isEmpty {
                    parts.append(text)
                }
            }
        }
        return parts.joined().filter { !$0.isWhitespace }
    }

    private static func extractWords(from st: [String: Any], sentenceStartMs: Int) -> [TranscriptWord] {
        var words: [TranscriptWord] = []
        for ws in collectWSItems(from: st) {
            let wb = intValue(ws["wb"]) ?? 0
            let we = intValue(ws["we"]) ?? wb
            for cw in ws["cw"] as? [[String: Any]] ?? [] {
                let text = wordText(from: cw)
                guard !text.isEmpty else { continue }
                let startMs = Double(sentenceStartMs + wb * 10)
                let endMs = Double(max(sentenceStartMs + we * 10, Int(startMs) + 30))
                words.append(TranscriptWord(text: text, startMs: startMs, endMs: endMs))
            }
        }
        return words
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let number = value as? Double { return number }
        if let number = value as? Int { return Double(number) }
        if let string = value as? String { return Double(string) }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let number = value as? Double { return Int(number) }
        if let string = value as? String { return Int(string) }
        return nil
    }
}
