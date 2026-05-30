import Foundation

/// 将 ASR 原始短句按字级间隔合并为完整句子。
public enum AsrSentenceMerger {
    public static let maxContinuousGapMs: Double = 10

    public static func merge(_ transcripts: [VideoTranscript]) -> [VideoTranscript] {
        var nextID = 0
        return transcripts.map { transcript in
            let merged = merge(transcript, startingSegmentID: nextID)
            nextID += merged.segments.count
            return merged
        }
    }

    public static func merge(_ transcript: VideoTranscript, startingSegmentID: Int = 0) -> VideoTranscript {
        let tokens = collectTokens(from: transcript.segments)
        guard !tokens.isEmpty else {
            return transcript
        }

        var groups: [[TranscriptWord]] = []
        var current: [TranscriptWord] = [tokens[0].word]

        for index in 1..<tokens.count {
            let previous = tokens[index - 1].word
            let next = tokens[index].word
            let gap = next.startMs - previous.endMs
            if gap <= maxContinuousGapMs {
                current.append(next)
            } else {
                groups.append(current)
                current = [next]
            }
        }
        groups.append(current)

        var nextID = startingSegmentID
        let segments = groups.map { words -> TranscriptSegment in
            let segment = TranscriptSegment(
                id: nextID,
                text: words.map(\.text).joined(),
                startMs: words[0].startMs,
                endMs: words[words.count - 1].endMs,
                videoFile: transcript.videoFile,
                words: words
            )
            nextID += 1
            return segment
        }

        return VideoTranscript(
            videoFile: transcript.videoFile,
            videoPath: transcript.videoPath,
            segments: segments
        )
    }

    private struct WordToken {
        let word: TranscriptWord
    }

    private static func collectTokens(from segments: [TranscriptSegment]) -> [WordToken] {
        var tokens: [WordToken] = []
        for segment in segments {
            if segment.words.isEmpty {
                tokens.append(
                    WordToken(
                        word: TranscriptWord(
                            text: segment.text,
                            startMs: segment.startMs,
                            endMs: segment.endMs
                        )
                    )
                )
            } else {
                for word in segment.words {
                    tokens.append(WordToken(word: word))
                }
            }
        }
        return tokens.sorted {
            if $0.word.startMs == $1.word.startMs {
                return $0.word.endMs < $1.word.endMs
            }
            return $0.word.startMs < $1.word.startMs
        }
    }
}
