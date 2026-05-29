import AVFoundation
import Foundation

public struct VideoMetadataReader: Sendable {
    public init() {}

    public func read(url: URL) async throws -> VideoAssetMetadata {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let tracks = try await asset.load(.tracks)
        let videoTrack = tracks.first { $0.mediaType == .video }
        let size: CGSize
        if let videoTrack {
            let naturalSize = try await videoTrack.load(.naturalSize)
            let transform = try await videoTrack.load(.preferredTransform)
            let transformed = naturalSize.applying(transform)
            size = CGSize(width: abs(transformed.width), height: abs(transformed.height))
        } else {
            size = CGSize(width: 1080, height: 1920)
        }

        let audioTracks = tracks.filter { $0.mediaType == .audio }
        let durationUs = Int64(CMTimeGetSeconds(duration) * 1_000_000)

        return VideoAssetMetadata(
            path: url.path,
            fileName: url.lastPathComponent,
            durationUs: durationUs,
            width: Int(size.width.rounded()),
            height: Int(size.height.rounded()),
            hasAudio: !audioTracks.isEmpty
        )
    }
}
