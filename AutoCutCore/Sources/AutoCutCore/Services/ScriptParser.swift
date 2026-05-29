import Foundation

public struct ScriptParser: Sendable {
    public init() {}

    public func parse(_ rawText: String) -> ParsedScript {
        let cleaned = clean(rawText)
        let sentences = splitSentences(from: cleaned)
        let mapped = sentences.enumerated().map { index, text in
            ScriptSentence(id: index, text: text, originalIndex: index)
        }
        return ParsedScript(sentences: mapped, rawText: rawText)
    }

    /// 将脚本解析为参考结构：主题/顺序提示，不要求与 ASR 字面匹配。
    public func parseReference(_ rawText: String) -> ScriptReference {
        let cleaned = clean(rawText)
        var themes = splitThemes(from: cleaned)
        if themes.isEmpty, !cleaned.isEmpty {
            themes = [ScriptTheme(id: 0, text: cleaned)]
        }
        return ScriptReference(cleanedText: cleaned, themes: themes)
    }

    public func splitThemes(from text: String) -> [ScriptTheme] {
        let sentences = splitSentences(from: text)
        var themes: [String] = sentences

        if themes.count <= 2 {
            themes = []
            for sentence in sentences {
                themes.append(contentsOf: splitClauses(from: sentence))
            }
        }

        if themes.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            themes = [text.trimmingCharacters(in: .whitespacesAndNewlines)]
        }

        return themes.enumerated().map { index, theme in
            ScriptTheme(id: index, text: theme)
        }
    }

    /// 将主题文案拆成字幕级短句（优先按逗号/顿号，否则按句号）。
    public func splitSubtitleClauses(from themeText: String) -> [String] {
        let trimmed = themeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let clauses = splitClauses(from: trimmed)
        if clauses.count >= 2 { return clauses }
        let sentences = splitSentences(from: trimmed)
        if sentences.count >= 2 { return sentences }
        return [trimmed]
    }

    private func splitClauses(from sentence: String) -> [String] {
        var clauses: [String] = []
        var buffer = ""
        for char in sentence {
            buffer.append(char)
            if "，,、".contains(char) {
                let clause = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if clause.count >= 6 {
                    clauses.append(clause)
                }
                buffer = ""
            }
        }
        let tail = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if tail.count >= 6 {
            clauses.append(tail)
        }
        return clauses.isEmpty ? [sentence] : clauses
    }

    public func clean(_ text: String) -> String {
        var result = text

        // Remove base64 embedded images
        if let regex = try? NSRegularExpression(pattern: "!\\[[^\\]]*\\]\\(data:image[^)]*\\)", options: []) {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "")
        }

        // Remove markdown bold/strikethrough markers
        result = result.replacingOccurrences(of: "**", with: "")
        result = result.replacingOccurrences(of: "~~", with: "")

        // Remove production notes in parentheses / brackets
        let notePatterns = [
            "（[^）]*）",
            "\\([^)]*\\)",
            "【[^】]*】",
            "\\[[^\\]]*\\]",
        ]
        for pattern in notePatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "")
            }
        }

        let lines = result.components(separatedBy: .newlines)
        let filtered = lines.compactMap { line -> String? in
            var trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if trimmed.hasPrefix("#") { return nil }
            if trimmed.hasPrefix("封面：") || trimmed.hasPrefix("封面:") { return nil }
            if trimmed.hasPrefix("文案：") { trimmed = String(trimmed.dropFirst(3)) }
            if trimmed.hasPrefix("文案:") { trimmed = String(trimmed.dropFirst(3)) }
            if trimmed.hasPrefix("* 合集") { return nil }
            if trimmed.hasPrefix("ps:") || trimmed.hasPrefix("PS:") { return nil }
            if trimmed.hasPrefix("字幕") { return nil }
            if trimmed == "文案" { return nil }
            trimmed = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        return filtered.joined(separator: "\n")
    }

    public func splitSentences(from text: String) -> [String] {
        var sentences: [String] = []
        let paragraphs = text.components(separatedBy: .newlines)

        for paragraph in paragraphs {
            let trimmed = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            var buffer = ""
            for char in trimmed {
                buffer.append(char)
                if "。！？!?；;".contains(char) {
                    let sentence = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                    if sentence.count >= 4 {
                        sentences.append(sentence)
                    }
                    buffer = ""
                }
            }

            let tail = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if tail.count >= 4 {
                sentences.append(tail)
            }
        }

        if sentences.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [text.trimmingCharacters(in: .whitespacesAndNewlines)]
        }

        return sentences
    }
}
