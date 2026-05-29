import Foundation

public struct ScriptTheme: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let text: String

    public init(id: Int, text: String) {
        self.id = id
        self.text = text
    }
}

/// 脚本作为参考：提供顺序、主题、卖点，不要求与口播字面一致。
public struct ScriptReference: Codable, Sendable {
    public let cleanedText: String
    public let themes: [ScriptTheme]

    public init(cleanedText: String, themes: [ScriptTheme]) {
        self.cleanedText = cleanedText
        self.themes = themes
    }
}
