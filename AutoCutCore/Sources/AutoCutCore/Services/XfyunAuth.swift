import CryptoKit
import Foundation

public enum XfyunAuth {
    public static func standardSigna(
        appId: String,
        secretKey: String,
        timestamp: Int? = nil
    ) -> (timestamp: Int, signa: String) {
        let ts = timestamp ?? Int(Date().timeIntervalSince1970)
        let baseString = "\(appId)\(ts)"
        let md5Hex = Insecure.MD5.hash(data: Data(baseString.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        let key = SymmetricKey(data: Data(secretKey.utf8))
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: Data(md5Hex.utf8), using: key)
        return (ts, Data(mac).base64EncodedString())
    }

    public static func llmDateTimeString(from date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.string(from: date) + "+0800"
    }

    /// 与 Java `URLEncoder.encode(value, UTF_8)` 一致（空格 -> `+`）。
    public static func javaURLEncode(_ value: String) -> String {
        var result = ""
        for byte in value.utf8 {
            switch byte {
            case 0x61...0x7A, 0x41...0x5A, 0x30...0x39, 0x2D, 0x5F, 0x2E, 0x2A:
                result.append(Character(UnicodeScalar(byte)))
            case 0x20:
                result.append("+")
            default:
                result += String(format: "%%%02X", byte)
            }
        }
        return result
    }

    public static func llmSignature(accessKeySecret: String, queryParams: [String: String]) -> String {
        let baseString = buildLLMSignatureBaseString(queryParams: queryParams)
        let key = SymmetricKey(data: Data(accessKeySecret.utf8))
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: Data(baseString.utf8), using: key)
        return Data(mac).base64EncodedString()
    }

    public static func buildLLMSignatureBaseString(queryParams: [String: String]) -> String {
        queryParams
            .filter { $0.key != "signature" && !$0.value.isEmpty }
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\(javaURLEncode($0.value))" }
            .joined(separator: "&")
    }

    public static func buildPostURL(baseURL: String, path: String, queryParams: [String: String]) throws -> URL {
        let trimmedBase = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        let query = buildQuery(queryParams)
        guard let url = URL(string: "\(trimmedBase)\(normalizedPath)?\(query)") else {
            throw AutoCutError.transcriptionFailed("无效的讯飞请求参数")
        }
        return url
    }

    public static func buildQuery(_ params: [String: String]) -> String {
        params
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\(javaURLEncode($0.value))" }
            .joined(separator: "&")
    }

    public static func llmCredentialHint(
        appId: String,
        accessKeyId: String,
        accessKeySecret: String
    ) -> String? {
        let trimmedAppId = appId.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedId = accessKeyId.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSecret = accessKeySecret.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedId.count <= 12, trimmedId.allSatisfy(\.isHexDigit) {
            return "APIKey 看起来像 APPID（8 位），请填控制台 32 位的 APIKey"
        }
        if trimmedAppId == trimmedSecret, !trimmedAppId.isEmpty {
            return "AppId 与 Access Key Secret 相同，请检查是否填反"
        }
        if trimmedId == trimmedSecret, !trimmedId.isEmpty {
            return "Access Key Id 与 Secret 相同，请检查是否填反"
        }
        return nil
    }
}

private extension Character {
    var isHexDigit: Bool {
        ("0"..."9").contains(self) || ("a"..."f").contains(self) || ("A"..."F").contains(self)
    }
}
