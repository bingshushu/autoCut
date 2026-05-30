import Foundation

public enum TranscriptSpeechRepairApplier: Sendable {
    public static func apply(
        _ response: LLMTranscriptRepairResponse,
        to transcripts: [VideoTranscript]
    ) -> TranscriptSpeechRepairResult {
        let repairsById = Dictionary(uniqueKeysWithValues: response.repairs.map { ($0.asrId, $0) })
        var discardedRepairIds = Set<Int>()

        let repaired = transcripts.map { transcript in
            let segments = transcript.segments.compactMap { segment -> TranscriptSegment? in
                guard let repair = repairsById[segment.id] else {
                    return segment
                }

                if repair.discard == true {
                    discardedRepairIds.insert(segment.id)
                    return nil
                }

                return applyRepair(repair, to: segment) ?? segment
            }
            return VideoTranscript(
                videoFile: transcript.videoFile,
                videoPath: transcript.videoPath,
                segments: segments
            )
        }

        return TranscriptSpeechRepairResult(
            transcripts: TranscriptBoundaryDeduper.dedupeAdjacentBoundaries(in: repaired),
            discardedRepairIds: discardedRepairIds
        )
    }

    private static func applyRepair(
        _ repair: LLMTranscriptRepairResponse.Repair,
        to segment: TranscriptSegment
    ) -> TranscriptSegment? {
        let sourceWords = wordsForRepair(segment)
        guard validateIndices(repair.keepWordIndices, wordCount: sourceWords.count) else {
            return nil
        }

        let correctedIndices = WordSpeechAnalyzer.preferLaterStutterOccurrences(
            sourceWords: sourceWords,
            keepIndices: repair.keepWordIndices
        )
        guard validateIndices(correctedIndices, wordCount: sourceWords.count) else {
            return nil
        }

        let indexGroups = groupContiguousIndices(correctedIndices)
        let clipRuns = indexGroups.map { indices in
            let words = indices.map { sourceWords[$0] }
            return TranscriptClipRun(
                startMs: words[0].startMs,
                endMs: words[words.count - 1].endMs,
                text: words.map(\.text).joined(),
                words: words
            )
        }
        let keptWords = clipRuns.flatMap(\.words)
        guard !keptWords.isEmpty else { return nil }

        let joinedText = keptWords.map(\.text).joined()
        let cleaned = repair.cleanedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let text: String
        if cleaned.isEmpty {
            text = joinedText
        } else if WordSpeechAnalyzer.textSimilarity(cleaned, joinedText) >= 0.55 {
            text = cleaned
        } else {
            text = joinedText
        }

        return TranscriptSegment(
            id: segment.id,
            text: text,
            startMs: keptWords[0].startMs,
            endMs: keptWords[keptWords.count - 1].endMs,
            videoFile: segment.videoFile,
            words: keptWords,
            clipRuns: clipRuns.count > 1 ? clipRuns : nil
        )
    }

    private static func groupContiguousIndices(_ indices: [Int]) -> [[Int]] {
        guard let first = indices.first else { return [] }
        var groups: [[Int]] = [[first]]
        for index in indices.dropFirst() {
            if index == groups[groups.count - 1].last! + 1 {
                groups[groups.count - 1].append(index)
            } else {
                groups.append([index])
            }
        }
        return groups
    }

    private static func wordsForRepair(_ segment: TranscriptSegment) -> [TranscriptWord] {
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

    private static func validateIndices(_ indices: [Int], wordCount: Int) -> Bool {
        guard wordCount > 0, !indices.isEmpty else { return false }
        var previous = -1
        for index in indices {
            guard index >= 0, index < wordCount, index > previous else { return false }
            previous = index
        }
        return true
    }
}
