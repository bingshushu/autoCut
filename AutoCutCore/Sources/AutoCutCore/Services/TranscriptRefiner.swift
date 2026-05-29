import Foundation

/// 精修对齐后的 transcript：口吃去重、段内大停顿裁剪、标记不完整 take。
public struct TranscriptRefiner: Sendable {
    public struct RefineResult: Sendable {
        public let transcripts: [VideoTranscript]
        public let incompleteTakeAsrIds: Set<Int>

        public init(transcripts: [VideoTranscript], incompleteTakeAsrIds: Set<Int>) {
            self.transcripts = transcripts
            self.incompleteTakeAsrIds = incompleteTakeAsrIds
        }
    }

    public init() {}

    public func refine(_ transcripts: [VideoTranscript]) -> RefineResult {
        var incompleteIds = Set<Int>()
        let refined = transcripts.map { transcript in
            let segments = transcript.segments.map { segment -> TranscriptSegment in
                let bounds = WordSpeechAnalyzer.effectiveBounds(for: segment, refineWords: true)
                if bounds.isIncompleteTake {
                    incompleteIds.insert(segment.id)
                }
                var updated = segment
                updated.words = bounds.words
                return updated
            }
            return VideoTranscript(
                videoFile: transcript.videoFile,
                videoPath: transcript.videoPath,
                segments: segments
            )
        }
        return RefineResult(transcripts: refined, incompleteTakeAsrIds: incompleteIds)
    }
}
