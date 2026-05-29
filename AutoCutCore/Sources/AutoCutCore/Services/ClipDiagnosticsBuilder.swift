import Foundation

public struct ClipDiagnosticEntry: Codable, Sendable {
    public let scriptIndex: Int
    public let asrIds: [Int]
    public let scriptText: String
    public let sourceStartMs: Double
    public let sourceEndMs: Double
    public let wordCount: Int
    public let maxInternalGapMs: Double
    public let jumpFromPrevMs: Double
    public let flags: [String]

    public init(
        scriptIndex: Int,
        asrIds: [Int],
        scriptText: String,
        sourceStartMs: Double,
        sourceEndMs: Double,
        wordCount: Int,
        maxInternalGapMs: Double,
        jumpFromPrevMs: Double,
        flags: [String]
    ) {
        self.scriptIndex = scriptIndex
        self.asrIds = asrIds
        self.scriptText = scriptText
        self.sourceStartMs = sourceStartMs
        self.sourceEndMs = sourceEndMs
        self.wordCount = wordCount
        self.maxInternalGapMs = maxInternalGapMs
        self.jumpFromPrevMs = jumpFromPrevMs
        self.flags = flags
    }
}

public struct ClipDiagnosticsReport: Codable, Sendable {
    public let clips: [ClipDiagnosticEntry]
    public let recoveries: [TakeContinuityValidator.RecoveryRecord]
    public let incompleteTakeAsrIds: [Int]

    public init(
        clips: [ClipDiagnosticEntry],
        recoveries: [TakeContinuityValidator.RecoveryRecord],
        incompleteTakeAsrIds: [Int]
    ) {
        self.clips = clips
        self.recoveries = recoveries
        self.incompleteTakeAsrIds = incompleteTakeAsrIds
    }
}

public enum ClipDiagnosticsBuilder {
    public static let largeJumpMs: Double = 3000
    public static let internalSilenceMs: Double = 400

    public static func build(
        plan: CutPlan,
        transcripts: [VideoTranscript],
        recoveries: [TakeContinuityValidator.RecoveryRecord] = [],
        incompleteTakeAsrIds: Set<Int> = []
    ) -> ClipDiagnosticsReport {
        let asrById = Dictionary(uniqueKeysWithValues: transcripts.flatMap(\.segments).map { ($0.id, $0) })
        var previousEndMs: Double?
        var entries: [ClipDiagnosticEntry] = []

        for clip in plan.segments {
            let asrIds = clip.asrIds ?? []
            let segments = asrIds.compactMap { asrById[$0] }
            let wordCount = segments.reduce(0) { $0 + $1.words.count }
            let maxGap = segments
                .map { WordSpeechAnalyzer.maxInternalGapMs(in: $0.words) }
                .max() ?? 0
            let jump = previousEndMs.map { clip.sourceStartMs - $0 } ?? 0
            previousEndMs = clip.sourceEndMs

            var flags: [String] = []
            if jump > largeJumpMs {
                flags.append("largeJump")
            }
            if maxGap > internalSilenceMs {
                flags.append("internalSilence")
            }
            if asrIds.contains(where: incompleteTakeAsrIds.contains) {
                flags.append("incompleteTake")
            }
            if recoveries.contains(where: { recovery in asrIds.contains(recovery.asrId) }) {
                flags.append("recoveredFromDiscard")
            }

            entries.append(
                ClipDiagnosticEntry(
                    scriptIndex: clip.scriptIndex,
                    asrIds: asrIds,
                    scriptText: clip.scriptText,
                    sourceStartMs: clip.sourceStartMs,
                    sourceEndMs: clip.sourceEndMs,
                    wordCount: wordCount,
                    maxInternalGapMs: maxGap,
                    jumpFromPrevMs: jump,
                    flags: flags
                )
            )
        }

        return ClipDiagnosticsReport(
            clips: entries,
            recoveries: recoveries,
            incompleteTakeAsrIds: incompleteTakeAsrIds.sorted()
        )
    }
}
