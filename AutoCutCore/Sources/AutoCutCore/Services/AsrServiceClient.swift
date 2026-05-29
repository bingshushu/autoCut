import Foundation

public struct AsrServiceClient: Sendable {
    public static let defaultBaseURL = URL(string: "http://127.0.0.1:9849")!

    private let baseURL: URL
    private let session: URLSession

    public init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    public init(baseURLString: String, session: URLSession = .shared) throws {
        guard let url = URL(string: baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)),
              !url.absoluteString.isEmpty else {
            throw AutoCutError.transcriptionFailed("无效的转写服务地址")
        }
        self.baseURL = url
        self.session = session
    }

    public func isAvailable() async -> Bool {
        (try? await health())?.ready == true
    }

    public func health() async throws -> AsrServiceHealth {
        let url = baseURL.appendingPathComponent("health")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 2

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AutoCutError.transcriptionFailed("转写服务不可用")
        }
        return try JSONDecoder().decode(AsrServiceHealth.self, from: data)
    }

    public func transcribe(_ requestBody: AsrTranscribeRequest) async throws -> AsrTranscribeResponse {
        let url = baseURL.appendingPathComponent("transcribe")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(requestBody)
        request.timeoutInterval = 3600

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AutoCutError.transcriptionFailed("转写服务无响应")
        }

        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw AutoCutError.transcriptionFailed("转写服务错误 HTTP \(http.statusCode)：\(body)")
        }

        return try JSONDecoder().decode(AsrTranscribeResponse.self, from: data)
    }
}
