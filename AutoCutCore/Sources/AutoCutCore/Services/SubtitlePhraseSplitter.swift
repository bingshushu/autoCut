import Foundation

public struct SubtitlePhrase: Codable, Hashable, Sendable {
    public let text: String
    public let sourceStartMs: Double
    public let sourceEndMs: Double

    public init(text: String, sourceStartMs: Double, sourceEndMs: Double) {
        self.text = text
        self.sourceStartMs = sourceStartMs
        self.sourceEndMs = sourceEndMs
    }
}

/// 按标点将长口播拆成多条短字幕，优先使用逐字时间戳。
public enum SubtitlePhraseSplitter {
    private static let splitPunctuation = CharacterSet(
        charactersIn: "，。！？、；：,.!?;:"
    )

    /// 词级分割；仅当有效 phrase 数 > 1 时返回非 nil。
    public static func phrases(
        from words: [TranscriptWord],
        clipStartMs: Double,
        clipEndMs: Double
    ) -> [SubtitlePhrase]? {
        let clipped = words.filter { word in
            word.endMs >= clipStartMs && word.startMs <= clipEndMs
        }
        guard !clipped.isEmpty else { return nil }

        var groups: [[TranscriptWord]] = []
        var current: [TranscriptWord] = []

        for word in clipped {
            if isSplitPunctuationOnly(word.text) {
                if !current.isEmpty {
                    groups.append(current)
                    current = []
                }
                continue
            }

            current.append(word)
            if endsWithSplitPunctuation(word.text) {
                groups.append(current)
                current = []
            }
        }
        if !current.isEmpty {
            groups.append(current)
        }

        let result = groups.compactMap { group -> SubtitlePhrase? in
            let text = AsrTextCleaner.subtitleText(group.map(\.text).joined())
            guard !text.isEmpty else { return nil }
            return SubtitlePhrase(
                text: text,
                sourceStartMs: group[0].startMs,
                sourceEndMs: group[group.count - 1].endMs
            )
        }

        return result.count > 1 ? result : nil
    }

    /// 文本回退：无 words 时按标点切分并按字符数比例分配源时间。
    public static func phrases(
        from scriptText: String,
        clipStartMs: Double,
        clipEndMs: Double
    ) -> [SubtitlePhrase]? {
        let cleaned = AsrTextCleaner.displayText(scriptText)
        guard !cleaned.isEmpty else { return nil }

        let chunks = splitTextChunks(cleaned)
        guard chunks.count > 1 else { return nil }

        let clipDuration = max(0, clipEndMs - clipStartMs)
        let weights = chunks.map { chunkWeight($0) }
        let totalWeight = weights.reduce(0, +)
        guard totalWeight > 0, clipDuration > 0 else { return nil }

        var result: [SubtitlePhrase] = []
        var cursor = clipStartMs
        for (index, chunk) in chunks.enumerated() {
            let text = AsrTextCleaner.subtitleText(chunk)
            guard !text.isEmpty else { continue }

            let fraction = weights[index] / totalWeight
            let endMs = index == chunks.count - 1 ? clipEndMs : cursor + clipDuration * fraction
            result.append(
                SubtitlePhrase(
                    text: text,
                    sourceStartMs: cursor,
                    sourceEndMs: endMs
                )
            )
            cursor = endMs
        }

        return result.count > 1 ? result : nil
    }

    public static func phrases(
        scriptText: String,
        words: [TranscriptWord],
        clipStartMs: Double,
        clipEndMs: Double
    ) -> [SubtitlePhrase]? {
        if !words.isEmpty, let wordPhrases = phrases(from: words, clipStartMs: clipStartMs, clipEndMs: clipEndMs) {
            return wordPhrases
        }
        return phrases(from: scriptText, clipStartMs: clipStartMs, clipEndMs: clipEndMs)
    }

    private static func isSplitPunctuationOnly(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return trimmed.unicodeScalars.allSatisfy { splitPunctuation.contains($0) }
    }

    private static func endsWithSplitPunctuation(_ text: String) -> Bool {
        guard let last = text.unicodeScalars.last else { return false }
        return splitPunctuation.contains(last)
    }

    private static func splitTextChunks(_ text: String) -> [String] {
        var chunks: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if let scalar = character.unicodeScalars.first, splitPunctuation.contains(scalar) {
                chunks.append(current)
                current = ""
            }
        }
        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks
    }

    private static func chunkWeight(_ chunk: String) -> Double {
        Double(
            chunk.filter { character in
                guard let scalar = character.unicodeScalars.first else { return false }
                return !character.isWhitespace && !splitPunctuation.contains(scalar)
            }.count
        )
    }
}
