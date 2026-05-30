import AVFoundation
import Foundation

public enum AudioDurationReader {
    public static func durationMs(at url: URL) async throws -> Int {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let seconds = CMTimeGetSeconds(duration)
        guard seconds.isFinite, seconds > 0 else {
            throw AutoCutError.transcriptionFailed("无法读取音频时长")
        }
        return max(1, Int((seconds * 1000).rounded()))
    }
}
