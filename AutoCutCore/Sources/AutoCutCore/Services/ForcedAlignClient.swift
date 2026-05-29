import Foundation

public struct ForcedAlignClient: Sendable {
    public static let defaultBaseURL = URL(string: "http://127.0.0.1:9848")!

    private let baseURL: URL
    private let session: URLSession

    public init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    public init(baseURLString: String, session: URLSession = .shared) throws {
        guard let url = URL(string: baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)),
              !url.absoluteString.isEmpty else {
            throw AutoCutError.alignmentFailed("无效的对齐服务地址")
        }
        self.baseURL = url
        self.session = session
    }

    public func isAvailable() async -> Bool {
        (try? await health())?.ready == true
    }

    public func health() async throws -> ForcedAlignHealth {
        let url = baseURL.appendingPathComponent("health")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 2

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AutoCutError.alignmentFailed("对齐服务不可用")
        }
        return try JSONDecoder().decode(ForcedAlignHealth.self, from: data)
    }

    public func align(_ requestBody: ForcedAlignRequest) async throws -> ForcedAlignResponse {
        let url = baseURL.appendingPathComponent("align")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(requestBody)
        request.timeoutInterval = 3600

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AutoCutError.alignmentFailed("对齐服务无响应")
        }

        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw AutoCutError.alignmentFailed("对齐服务错误 HTTP \(http.statusCode)：\(body)")
        }

        return try JSONDecoder().decode(ForcedAlignResponse.self, from: data)
    }
}
