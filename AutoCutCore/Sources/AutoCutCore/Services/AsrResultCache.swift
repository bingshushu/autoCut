import Foundation

/// 按「ASR 引擎 + 视频文件名」缓存转写结果；同文件名命中后跳过 ASR 调用。
public struct AsrResultCache: Sendable {
    public struct CachedAsrEntry: Codable, Sendable {
        public let videoFile: String
        public let engine: String
        public let cachedAt: Date
        public let response: AsrTranscribeResponse

        public init(videoFile: String, engine: String, cachedAt: Date, response: AsrTranscribeResponse) {
            self.videoFile = videoFile
            self.engine = engine
            self.cachedAt = cachedAt
            self.response = response
        }
    }

    private let cacheDirectory: URL
    private let fileManager: FileManager

    public static var defaultCacheDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("autoCut/asr_cache", isDirectory: true)
    }

    public init(cacheDirectory: URL = AsrResultCache.defaultCacheDirectory, fileManager: FileManager = .default) {
        self.cacheDirectory = cacheDirectory
        self.fileManager = fileManager
    }

    public func load(videoFile: String, engine: AsrEngine) -> AsrTranscribeResponse? {
        let url = cacheFileURL(videoFile: videoFile, engine: engine)
        guard fileManager.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let entry = try? decoder.decode(CachedAsrEntry.self, from: data) else {
            return nil
        }
        return entry.response
    }

    public func save(videoFile: String, engine: AsrEngine, response: AsrTranscribeResponse) throws {
        try fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let entry = CachedAsrEntry(
            videoFile: videoFile,
            engine: engine.rawValue,
            cachedAt: Date(),
            response: response
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(entry)
        let url = cacheFileURL(videoFile: videoFile, engine: engine)
        try data.write(to: url, options: .atomic)
    }

    func cacheFileURL(videoFile: String, engine: AsrEngine) -> URL {
        let sanitizedName = sanitizeFileName(videoFile)
        return cacheDirectory.appendingPathComponent("\(engine.rawValue)_\(sanitizedName).json")
    }

    private func sanitizeFileName(_ fileName: String) -> String {
        let trimmed = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let sanitized = trimmed.unicodeScalars.map { invalid.contains($0) ? "_" : Character($0) }
        let result = String(sanitized)
        return result.isEmpty ? "unknown" : result
    }
}
