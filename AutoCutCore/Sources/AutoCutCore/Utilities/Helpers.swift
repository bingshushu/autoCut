import Foundation

public enum AsrTextSanitizer {
    private static let specialTokenPattern = #/<\|[^|]+\|>/#

    public static func stripSpecialTokens(_ text: String) -> String {
        text.replacing(specialTokenPattern, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum UUIDGenerator {
    static func newUUID() -> String {
        UUID().uuidString.uppercased()
    }

    static func newLocalMaterialID() -> String {
        UUID().uuidString.lowercased()
    }
}

enum Microseconds {
    static func fromMs(_ ms: Double) -> Int64 {
        Int64((ms * 1000).rounded())
    }

    static func toMs(_ us: Int64) -> Double {
        Double(us) / 1000.0
    }
}

public enum JSONDictionary {
    public typealias Dict = [String: Any]

    public static func load(from url: URL) throws -> Dict {
        let data = try Data(contentsOf: url)
        guard let object = try JSONSerialization.jsonObject(with: data) as? Dict else {
            throw AutoCutError.invalidResponse
        }
        return object
    }

    public static func load(from data: Data) throws -> Dict {
        guard let object = try JSONSerialization.jsonObject(with: data) as? Dict else {
            throw AutoCutError.invalidResponse
        }
        return object
    }

    public static func write(_ object: Dict, to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [])
        try data.write(to: url, options: .atomic)
    }

    public static func prettyWrite(_ object: Dict, to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: .atomic)
    }
}

extension String {
    func normalizedForMatching() -> String {
        var s = self.lowercased()
        let removeChars = CharacterSet.punctuationCharacters
            .union(.symbols)
            .union(.whitespacesAndNewlines)
        s = s.components(separatedBy: removeChars).joined()
        s = s.replacingOccurrences(of: "**", with: "")
        s = s.replacingOccurrences(of: "~~", with: "")
        return s
    }
}
