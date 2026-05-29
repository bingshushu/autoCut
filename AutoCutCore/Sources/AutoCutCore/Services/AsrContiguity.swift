import Foundation

/// 将 LLM 选中的 asrIds 按源视频时间轴拆成连续块，避免跳号并集吞掉中间重拍。
public enum AsrContiguity {
    public struct Group: Sendable {
        public let asrIds: [Int]
        public let sourceStartMs: Double
        public let sourceEndMs: Double
    }

    public static func groups(
        selectedIds: [Int],
        pool: [TranscriptSegment]
    ) -> [Group] {
        let idSet = Set(selectedIds)
        let selected = pool.filter { idSet.contains($0.id) }.sorted { $0.startMs < $1.startMs }
        guard !selected.isEmpty else { return [] }

        let chron = pool.sorted { $0.startMs < $1.startMs }
        var result: [Group] = []
        var current: [TranscriptSegment] = [selected[0]]

        for index in 1..<selected.count {
            let previous = current.last!
            let next = selected[index]
            if hasExcludedSegment(between: previous, and: next, selectedIds: idSet, pool: chron) {
                result.append(makeGroup(from: current))
                current = [next]
            } else {
                current.append(next)
            }
        }
        result.append(makeGroup(from: current))
        return result
    }

    private static func hasExcludedSegment(
        between left: TranscriptSegment,
        and right: TranscriptSegment,
        selectedIds: Set<Int>,
        pool: [TranscriptSegment]
    ) -> Bool {
        pool.contains { segment in
            guard !selectedIds.contains(segment.id) else { return false }
            return segment.startMs >= left.endMs - 1 && segment.endMs <= right.startMs + 1
        }
    }

    private static func makeGroup(from segments: [TranscriptSegment]) -> Group {
        Group(
            asrIds: segments.map(\.id),
            sourceStartMs: segments.map(\.startMs).min() ?? 0,
            sourceEndMs: segments.map(\.endMs).max() ?? 0
        )
    }
}

public enum AsrTextCleaner {
    private static let trailingSubtitlePunctuation = CharacterSet(
        charactersIn: "，。！？、；：,.!?;:\"'\"\"''…—～~）】》」』〉〕〗〉》」』"
    )

    public static func displayText(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"<\|[^|]+\|"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 剪映字幕：去掉句末标点（口播 ASR 常带逗号、句号等）。
    public static func subtitleText(_ raw: String) -> String {
        var text = displayText(raw)
        while let last = text.unicodeScalars.last,
              trailingSubtitlePunctuation.contains(last) {
            text.removeLast()
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func joinedDisplayText(from segments: [TranscriptSegment], separator: String = " ") -> String {
        segments
            .sorted { $0.startMs < $1.startMs }
            .map { displayText($0.text) }
            .filter { !$0.isEmpty }
            .joined(separator: separator)
    }
}
