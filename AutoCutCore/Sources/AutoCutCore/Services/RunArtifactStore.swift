import Foundation

public struct RunArtifactStore: Sendable {
    public let runFolder: URL

    public static var baseDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("autoCut/runs", isDirectory: true)
    }

    public static func createRunFolder(draftName: String) throws -> URL {
        let sanitized = draftName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let stamp = formatter.string(from: Date())
        let folder = baseDirectory.appendingPathComponent("\(stamp)_\(sanitized)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    public init(runFolder: URL) {
        self.runFolder = runFolder
    }

    public func write<T: Encodable>(_ value: T, fileName: String, prettyPrinted: Bool = true) throws -> URL {
        let url = runFolder.appendingPathComponent(fileName)
        let encoder = JSONEncoder()
        encoder.outputFormatting = prettyPrinted ? [.prettyPrinted, .sortedKeys] : []
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)
        return url
    }

    public func writeText(_ text: String, fileName: String) throws -> URL {
        let url = runFolder.appendingPathComponent(fileName)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    public func writeManifest(
        draftName: String,
        videoCount: Int,
        alignmentSource: AlignmentSource?,
        steps: [PipelineStepReport]
    ) throws -> URL {
        let manifest = RunManifest(
            draftName: draftName,
            createdAt: Date(),
            videoCount: videoCount,
            alignmentSource: alignmentSource,
            steps: steps.map(RunManifestStep.init)
        )
        return try write(manifest, fileName: "run_manifest.json")
    }
}
