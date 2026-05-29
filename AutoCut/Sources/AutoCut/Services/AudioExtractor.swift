import AutoCutCore
import AVFoundation
import Foundation

enum AudioExtractor {
    static func extractAudio(
        from videoURL: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        let asset = AVURLAsset(url: videoURL)
        guard let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw AutoCutError.transcriptionFailed("无法创建音频导出会话")
        }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("autocut_\(UUID().uuidString).m4a")

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        exportSession.outputURL = outputURL
        exportSession.outputFileType = .m4a

        let monitor = Task {
            while !Task.isCancelled {
                let status = exportSession.status
                if status == .exporting {
                    onProgress?(Double(exportSession.progress))
                }
                if status == .completed || status == .failed || status == .cancelled {
                    break
                }
                try await Task.sleep(nanoseconds: 200_000_000)
            }
        }

        await exportSession.export()
        monitor.cancel()

        switch exportSession.status {
        case .completed:
            onProgress?(1)
            return outputURL
        case .failed, .cancelled:
            throw AutoCutError.transcriptionFailed(exportSession.error?.localizedDescription ?? "音频提取失败")
        default:
            throw AutoCutError.transcriptionFailed("音频提取状态异常")
        }
    }
}
