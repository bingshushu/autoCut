import Foundation

/// 基于逐字 words 分析口播边界、段内停顿与口吃。
public enum WordSpeechAnalyzer {
    public struct SpeechBounds: Sendable {
        public let startMs: Double
        public let endMs: Double
        public let words: [TranscriptWord]
        public let maxInternalGapMs: Double
        public let isIncompleteTake: Bool

        public init(
            startMs: Double,
            endMs: Double,
            words: [TranscriptWord],
            maxInternalGapMs: Double,
            isIncompleteTake: Bool
        ) {
            self.startMs = startMs
            self.endMs = endMs
            self.words = words
            self.maxInternalGapMs = maxInternalGapMs
            self.isIncompleteTake = isIncompleteTake
        }
    }

    public static let tailPadMs: Double = 80
    public static let largeGapMs: Double = 800
    public static let incompleteTailMs: Double = 500

    public static func refineWords(_ words: [TranscriptWord]) -> [TranscriptWord] {
        let deduped = dedupeStutter(words)
        return trimBeforeFirstLargeGap(deduped, threshold: largeGapMs)
    }

    public static func effectiveBounds(for segment: TranscriptSegment, refineWords: Bool = false) -> SpeechBounds {
        let workingWords = refineWords ? self.refineWords(segment.words) : segment.words
        guard !workingWords.isEmpty else {
            return SpeechBounds(
                startMs: segment.startMs,
                endMs: segment.endMs,
                words: [],
                maxInternalGapMs: 0,
                isIncompleteTake: false
            )
        }

        let startMs = absoluteWordStartMs(workingWords[0], segment: segment)
        let lastWordEnd = absoluteWordEndMs(workingWords[workingWords.count - 1], segment: segment)
        let endMs = min(segment.endMs, lastWordEnd + tailPadMs)
        let maxGap = maxInternalGapMs(in: workingWords)
        let incomplete = segment.endMs - lastWordEnd > incompleteTailMs

        return SpeechBounds(
            startMs: startMs,
            endMs: endMs,
            words: workingWords,
            maxInternalGapMs: maxGap,
            isIncompleteTake: incomplete
        )
    }

    /// 计算 clip 边界；words 应已由 TranscriptRefiner 预处理。
    public static func clipBounds(for segment: TranscriptSegment) -> SpeechBounds {
        effectiveBounds(for: segment, refineWords: false)
    }

    public static func maxInternalGapMs(in words: [TranscriptWord]) -> Double {
        guard words.count > 1 else { return 0 }
        var maxGap = 0.0
        for index in 0..<(words.count - 1) {
            let gap = words[index + 1].startMs - words[index].endMs
            if gap > maxGap {
                maxGap = gap
            }
        }
        return max(0, maxGap)
    }

    /// 短语口吃重复时保留**后一次**发音，去掉前一次（LLM 常会反选）。
    public static func preferLaterStutterOccurrences(
        sourceWords: [TranscriptWord],
        keepIndices: [Int]
    ) -> [Int] {
        var keep = Set(keepIndices)
        guard sourceWords.count > 1, !keep.isEmpty else { return keepIndices }

        let maxPhraseLen = min(4, sourceWords.count)
        for phraseLen in stride(from: maxPhraseLen, through: 1, by: -1) {
            guard sourceWords.count >= phraseLen else { continue }

            var phraseStarts: [String: [Int]] = [:]
            for start in 0...(sourceWords.count - phraseLen) {
                let phrase = sourceWords[start..<(start + phraseLen)].map(\.text).joined()
                guard normalizedCore(phrase).count >= 2 else { continue }
                phraseStarts[phrase, default: []].append(start)
            }

            for starts in phraseStarts.values where starts.count >= 2 {
                let sortedStarts = starts.sorted()
                for index in 0..<(sortedStarts.count - 1) {
                    let firstStart = sortedStarts[index]
                    let secondStart = sortedStarts[index + 1]
                    let firstEnd = firstStart + phraseLen
                    guard secondStart >= firstEnd else { continue }

                    let gap = sourceWords[secondStart].startMs - sourceWords[firstEnd - 1].endMs
                    guard gap >= 0, gap <= 1500 else { continue }

                    for wordIndex in firstStart..<firstEnd {
                        keep.remove(wordIndex)
                    }
                    for wordIndex in secondStart..<(secondStart + phraseLen) {
                        keep.insert(wordIndex)
                    }
                }
            }
        }

        return keep.sorted()
    }

    public static func dedupeStutter(_ words: [TranscriptWord]) -> [TranscriptWord] {
        guard !words.isEmpty else { return words }
        var result: [TranscriptWord] = [words[0]]
        for index in 1..<words.count {
            if words[index].text == result.last?.text {
                continue
            }
            result.append(words[index])
        }
        return result
    }

    public static func trimBeforeFirstLargeGap(
        _ words: [TranscriptWord],
        threshold: Double
    ) -> [TranscriptWord] {
        guard words.count > 1 else { return words }

        for index in 0..<(words.count - 1) {
            let gap = words[index + 1].startMs - words[index].endMs
            if gap > threshold {
                return Array(words[(index + 1)...])
            }
        }
        return words
    }

    public static func trimBeforeLargestGap(
        _ words: [TranscriptWord],
        threshold: Double
    ) -> [TranscriptWord] {
        guard words.count > 1 else { return words }

        var maxGap = 0.0
        var gapIndex = -1
        for index in 0..<(words.count - 1) {
            let gap = words[index + 1].startMs - words[index].endMs
            if gap > maxGap {
                maxGap = gap
                gapIndex = index
            }
        }

        guard maxGap > threshold, gapIndex >= 0 else { return words }
        return Array(words[(gapIndex + 1)...])
    }

    public static func normalizedCore(_ text: String) -> String {
        AsrTextCleaner.displayText(text).filter { character in
            guard let scalar = character.unicodeScalars.first else { return false }
            return !character.isWhitespace && !CharacterSet.punctuationCharacters.contains(scalar)
        }
    }

    public static func textSimilarity(_ lhs: String, _ rhs: String) -> Double {
        let left = normalizedCore(lhs)
        let right = normalizedCore(rhs)
        if left.isEmpty || right.isEmpty {
            return left == right ? 1 : 0
        }
        if left == right {
            return 1
        }
        if left.hasPrefix(right) || right.hasPrefix(left) {
            return Double(min(left.count, right.count)) / Double(max(left.count, right.count))
        }

        var commonPrefix = 0
        for pair in zip(left, right) {
            if pair.0 == pair.1 {
                commonPrefix += 1
            } else {
                break
            }
        }
        return Double(commonPrefix) / Double(max(left.count, right.count))
    }

    private static func absoluteWordStartMs(_ word: TranscriptWord, segment: TranscriptSegment) -> Double {
        if word.startMs >= segment.startMs {
            return word.startMs
        }
        return segment.startMs + word.startMs
    }

    private static func absoluteWordEndMs(_ word: TranscriptWord, segment: TranscriptSegment) -> Double {
        if word.endMs >= segment.startMs {
            return word.endMs
        }
        return segment.startMs + word.endMs
    }
}
