import AutoCutCore
import Foundation
import Testing

@Test func runLoggerWritesTextAndJsonl() async throws {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("autoCut-log-test-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    let logger = try RunLogger(runFolder: folder)
    await logger.log(
        level: .info,
        category: "test",
        step: .transcribe,
        message: "hello",
        metadata: ["key": "value"]
    )

    let textURL = folder.appendingPathComponent(RunLogger.textLogFileName)
    let jsonlURL = folder.appendingPathComponent(RunLogger.jsonlLogFileName)
    let text = try String(contentsOf: textURL, encoding: .utf8)
    #expect(text.contains("hello"))
    #expect(text.contains("transcribe"))

    let jsonl = try String(contentsOf: jsonlURL, encoding: .utf8)
    #expect(jsonl.contains("\"message\":\"hello\""))
    #expect(jsonl.contains("\"category\":\"test\""))
}
