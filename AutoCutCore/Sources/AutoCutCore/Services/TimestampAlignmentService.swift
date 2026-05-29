import Foundation

public struct TimestampAlignmentService: Sendable {
    private let settings: AppSettings
    private let clientFactory: @Sendable (AppSettings) throws -> ForcedAlignClient

    public init(
        settings: AppSettings,
        clientFactory: @escaping @Sendable (AppSettings) throws -> ForcedAlignClient = { settings in
            try ForcedAlignClient(baseURLString: settings.forcedAlignServiceURL)
        }
    ) {
        self.settings = settings
        self.clientFactory = clientFactory
    }

    public func shouldAlign() async -> Bool {
        switch settings.forcedAlignMode {
        case .off:
            return false
        case .remote:
            return true
        case .auto:
            guard let client = try? clientFactory(settings) else { return false }
            return await client.isAvailable()
        }
    }

    public func align(
        transcript: VideoTranscript,
        audioPath: String
    ) async throws -> VideoTranscript {
        let client = try clientFactory(settings)
        let request = ForcedAlignRequest(
            audioPath: audioPath,
            videoFile: transcript.videoFile,
            segments: transcript.segments.map { segment in
                ForcedAlignSegmentRequest(
                    text: AsrTextSanitizer.stripSpecialTokens(segment.text),
                    startMs: segment.startMs,
                    endMs: segment.endMs,
                    words: segment.words.isEmpty ? nil : segment.words
                )
            }
        )
        let response = try await client.align(request)
        return apply(response: response, to: transcript)
    }

    private func apply(response: ForcedAlignResponse, to transcript: VideoTranscript) -> VideoTranscript {
        // 句级起止时间以 Paraformer 为准；fa-zh 只用于更新词级 words，避免对齐服务把整句压成一点。
        let segments = zip(transcript.segments, response.segments).map { original, aligned in
            let cleanedText = AsrTextSanitizer.stripSpecialTokens(aligned.text)
            return TranscriptSegment(
                id: original.id,
                text: cleanedText.isEmpty
                    ? AsrTextSanitizer.stripSpecialTokens(original.text)
                    : cleanedText,
                startMs: original.startMs,
                endMs: original.endMs,
                videoFile: original.videoFile,
                words: aligned.words ?? original.words
            )
        }
        return VideoTranscript(
            videoFile: transcript.videoFile,
            videoPath: transcript.videoPath,
            segments: segments
        )
    }
}
