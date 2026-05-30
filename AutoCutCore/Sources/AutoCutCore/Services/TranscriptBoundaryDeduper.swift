import Foundation

/// 相邻 ASR 句之间的接话/重说去重。
public enum TranscriptBoundaryDeduper: Sendable {
    public static let minOverlapNormalizedLength = 4
    public static let maxOverlapWords = 8

    /// 系统检测到的跨句边界重复，供 LLM 句内修复优先处理。
    public struct Hint: Sendable, Codable, Equatable {
        public let prevAsrId: Int
        public let nextAsrId: Int
        /// 应从前一句句尾去掉的重复文本（已归一化，无标点）。
        public let overlapText: String

        public init(prevAsrId: Int, nextAsrId: Int, overlapText: String) {
            self.prevAsrId = prevAsrId
            self.nextAsrId = nextAsrId
            self.overlapText = overlapText
        }
    }

    public static func detectBoundaryHints(in transcripts: [VideoTranscript]) -> [Hint] {
        transcripts.flatMap(detectBoundaryHints(in:))
    }

    private static func detectBoundaryHints(in transcript: VideoTranscript) -> [Hint] {
        let segments = transcript.segments.sorted { $0.startMs < $1.startMs }
        guard segments.count > 1 else { return [] }

        var hints: [Hint] = []
        for index in 0..<(segments.count - 1) {
            if let overlapText = overlapText(
                prevWords: effectiveWords(for: segments[index]),
                nextWords: effectiveWords(for: segments[index + 1])
            ) {
                hints.append(
                    Hint(
                        prevAsrId: segments[index].id,
                        nextAsrId: segments[index + 1].id,
                        overlapText: overlapText
                    )
                )
            }
        }
        return hints
    }

    public static func dedupeAdjacentBoundaries(in transcripts: [VideoTranscript]) -> [VideoTranscript] {
        transcripts.map(dedupeAdjacentBoundaries(in:))
    }

    private static func dedupeAdjacentBoundaries(in transcript: VideoTranscript) -> VideoTranscript {
        var segments = transcript.segments.sorted { $0.startMs < $1.startMs }
        guard segments.count > 1 else { return transcript }

        for index in 0..<(segments.count - 1) {
            let overlap = longestSuffixPrefixWordOverlap(
                prevWords: effectiveWords(for: segments[index]),
                nextWords: effectiveWords(for: segments[index + 1])
            )
            if overlap > 0 {
                segments[index] = trimTrailingWords(from: segments[index], count: overlap)
            }
        }

        return VideoTranscript(
            videoFile: transcript.videoFile,
            videoPath: transcript.videoPath,
            segments: segments
        )
    }

    public static func longestSuffixPrefixWordOverlap(
        prevWords: [TranscriptWord],
        nextWords: [TranscriptWord],
        minNormalizedLength: Int = minOverlapNormalizedLength
    ) -> Int {
        guard let contentWordCount = matchingContentOverlapCount(
            prevWords: prevWords,
            nextWords: nextWords,
            minNormalizedLength: minNormalizedLength
        ) else {
            return 0
        }

        return trimWordCountForSuffixContentOverlap(
            prevWords: prevWords,
            contentOverlapCount: contentWordCount
        )
    }

    public static func overlapText(
        prevWords: [TranscriptWord],
        nextWords: [TranscriptWord],
        minNormalizedLength: Int = minOverlapNormalizedLength
    ) -> String? {
        guard let contentWordCount = matchingContentOverlapCount(
            prevWords: prevWords,
            nextWords: nextWords,
            minNormalizedLength: minNormalizedLength
        ) else {
            return nil
        }

        let nextContent = Array(contentWords(from: nextWords, skipLeading: true))
        let text = nextContent.prefix(contentWordCount).map(\.text).joined()
        let normalized = WordSpeechAnalyzer.normalizedCore(text)
        return normalized.isEmpty ? nil : normalized
    }

    private static func matchingContentOverlapCount(
        prevWords: [TranscriptWord],
        nextWords: [TranscriptWord],
        minNormalizedLength: Int
    ) -> Int? {
        guard prevWords.count > 1, !nextWords.isEmpty else { return nil }

        let prevContent = Array(contentWords(from: prevWords, skipLeading: true))
        let nextContent = Array(contentWords(from: nextWords, skipLeading: true))
        guard !prevContent.isEmpty, !nextContent.isEmpty else { return nil }

        let maxNextPrefix = min(nextContent.count, maxOverlapWords)

        for nextPrefixCount in stride(from: maxNextPrefix, through: 1, by: -1) {
            let nextNorm = WordSpeechAnalyzer.normalizedCore(
                nextContent.prefix(nextPrefixCount).map(\.text).joined()
            )
            guard nextNorm.count >= minNormalizedLength else { continue }

            let prevSuffixNorm = WordSpeechAnalyzer.normalizedCore(
                prevContent.suffix(nextPrefixCount).map(\.text).joined()
            )
            guard prevSuffixNorm == nextNorm else { continue }

            let trimCount = trimWordCountForSuffixContentOverlap(
                prevWords: prevWords,
                contentOverlapCount: nextPrefixCount
            )
            if trimCount > 0 {
                return nextPrefixCount
            }
        }
        return nil
    }

    /// 从 prev 句尾数出应裁掉的词数：重叠内容词 + 其后的句尾纯标点词，不含重叠前的标点。
    private static func trimWordCountForSuffixContentOverlap(
        prevWords: [TranscriptWord],
        contentOverlapCount: Int
    ) -> Int {
        var remaining = contentOverlapCount
        var trimCount = 0
        var index = prevWords.count - 1

        while index >= 0, isPunctuationOnlyWord(prevWords[index].text) {
            trimCount += 1
            index -= 1
        }

        while index >= 0, remaining > 0 {
            if !isPunctuationOnlyWord(prevWords[index].text) {
                remaining -= 1
            }
            trimCount += 1
            index -= 1
        }

        guard remaining == 0, prevWords.count > trimCount else { return 0 }
        return trimCount
    }

    /// 去掉词数组首/尾的纯标点 token，用于边界比对（不改变实际 trim 的下标范围）。
    private static func contentWords(from words: [TranscriptWord], skipLeading: Bool) -> ArraySlice<TranscriptWord> {
        var slice = words[...]
        if skipLeading {
            while let first = slice.first, isPunctuationOnlyWord(first.text) {
                slice = slice.dropFirst()
            }
        }
        while let last = slice.last, isPunctuationOnlyWord(last.text) {
            slice = slice.dropLast()
        }
        return slice
    }

    private static func isPunctuationOnlyWord(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && WordSpeechAnalyzer.normalizedCore(text).isEmpty
    }

    public static func trimTrailingWords(from segment: TranscriptSegment, count: Int) -> TranscriptSegment {
        guard count > 0 else { return segment }

        var words = effectiveWords(for: segment)
        guard words.count > count else { return segment }
        words = Array(words.dropLast(count))

        var clipRuns = segment.clipRuns
        if var runs = clipRuns, !runs.isEmpty {
            var remaining = count
            while remaining > 0, !runs.isEmpty {
                let lastIndex = runs.count - 1
                let runWords = runs[lastIndex].words
                if runWords.count <= remaining {
                    remaining -= runWords.count
                    runs.removeLast()
                } else {
                    let kept = Array(runWords.dropLast(remaining))
                    remaining = 0
                    if kept.isEmpty {
                        runs.removeLast()
                    } else {
                        runs[lastIndex] = TranscriptClipRun(
                            startMs: kept[0].startMs,
                            endMs: kept[kept.count - 1].endMs,
                            text: kept.map(\.text).joined(),
                            words: kept
                        )
                    }
                }
            }
            clipRuns = runs.count > 1 ? runs : nil
        }

        let text = AsrTextCleaner.displayText(words.map(\.text).joined())
        return TranscriptSegment(
            id: segment.id,
            text: text,
            startMs: words[0].startMs,
            endMs: words[words.count - 1].endMs,
            videoFile: segment.videoFile,
            words: words,
            clipRuns: clipRuns
        )
    }

    private static func effectiveWords(for segment: TranscriptSegment) -> [TranscriptWord] {
        if !segment.words.isEmpty {
            return segment.words
        }
        return [
            TranscriptWord(
                text: segment.text,
                startMs: segment.startMs,
                endMs: segment.endMs
            ),
        ]
    }
}
