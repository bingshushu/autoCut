import Foundation

/// 相邻 ASR 句之间的接话/重说去重：去掉前一句句尾与后一句句首重复的词。
public enum TranscriptBoundaryDeduper: Sendable {
    public static let minOverlapNormalizedLength = 4
    public static let maxOverlapWords = 8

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
        guard prevWords.count > 1, !nextWords.isEmpty else { return 0 }

        let maxK = min(prevWords.count - 1, nextWords.count, maxOverlapWords)
        guard maxK >= 1 else { return 0 }

        var best = 0
        for wordCount in 1...maxK {
            let prevSuffix = prevWords.suffix(wordCount).map(\.text).joined()
            let nextPrefix = nextWords.prefix(wordCount).map(\.text).joined()
            let normalized = WordSpeechAnalyzer.normalizedCore(prevSuffix)
            if normalized == WordSpeechAnalyzer.normalizedCore(nextPrefix),
               normalized.count >= minNormalizedLength {
                best = wordCount
            }
        }
        return best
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
