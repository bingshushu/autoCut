import AutoCutCore
import Foundation
import XCTest

final class ScriptParserTests: XCTestCase {
    func testParseRemovesProductionNotes() {
        let parser = ScriptParser()
        let raw = """
        封面：测试封面
        文案：快来薅迪士尼的羊毛啊，mini湿巾，虽然是mini的，但是展开也不小。（插视频）
        而且包装也很可爱。
        """
        let parsed = parser.parse(raw)
        XCTAssertFalse(parsed.sentences.isEmpty)
        XCTAssertTrue(parsed.sentences.joined(separator: " ").contains("mini湿巾"))
        XCTAssertFalse(parsed.sentences.joined(separator: " ").contains("插视频"))
    }

    func testParseReferenceThemes() {
        let parser = ScriptParser()
        let ref = parser.parseReference("""
        kappa跑鞋补货了，别去线下挨宰。
        透气网眼不闷脚，轻便软弹不累脚。
        趁活动价赶紧冲。
        """)
        XCTAssertGreaterThanOrEqual(ref.themes.count, 2)
    }

    func testSplitSentences() {
        let parser = ScriptParser()
        let sentences = parser.splitSentences(from: "第一句。第二句！第三句？")
        XCTAssertEqual(sentences.count, 3)
    }
}

final class DraftWriterTests: XCTestCase {
    func testWriteDraftCreatesJSONFiles() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("autocut_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let templateSource = "/Users/sen/Movies/JianyingPro/User Data/Projects/com.lveditor.draft/5月22日 (3)/template.tmp"
        guard FileManager.default.fileExists(atPath: templateSource) else {
            throw XCTSkip("本地剪映模板不存在，跳过集成测试")
        }
        let templateURL = tempRoot.appendingPathComponent("template.tmp")
        try FileManager.default.copyItem(atPath: templateSource, toPath: templateURL.path)

        let rootMeta: [String: Any] = [
            "root_path": tempRoot.path,
            "draft_ids": 0,
            "all_draft_store": [],
        ]
        try JSONDictionary.write(rootMeta, to: tempRoot.appendingPathComponent("root_meta_info.json"))

        let sourceVideo = tempRoot.appendingPathComponent("source.mov")
        try Data(repeating: 0, count: 1024).write(to: sourceVideo)

        let settings = AppSettings(jianyingDraftPath: tempRoot.path)
        let writer = DraftWriter(settings: settings)

        let videoPath = sourceVideo.path
        let metadata = VideoAssetMetadata(
            path: videoPath,
            fileName: "source.mov",
            durationUs: 30_000_000,
            width: 1080,
            height: 1920,
            hasAudio: true
        )

        let plan = CutPlan(
            segments: [
                CutSegment(
                    scriptIndex: 0,
                    scriptText: "测试",
                    videoFile: "source.mov",
                    videoPath: videoPath,
                    sourceStartMs: 1000,
                    sourceEndMs: 3000,
                    targetStartMs: 0,
                    targetEndMs: 2000
                ),
            ]
        )

        let result = try writer.write(
            plan: plan,
            videoMetadata: [videoPath: metadata],
            draftName: "autoCut_test",
            templateURL: templateURL
        )

        XCTAssertTrue(FileManager.default.fileExists(atPath: result.draftFolder.appendingPathComponent("draft_info.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.draftFolder.appendingPathComponent("draft_meta_info.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.draftFolder.appendingPathComponent("draft_virtual_store.json").path))

        let draftInfo = try JSONDictionary.load(from: result.draftFolder.appendingPathComponent("draft_info.json"))
        let videoMaterials = (draftInfo["materials"] as? [String: Any])?["videos"] as? [[String: Any]]
        let copiedPath = videoMaterials?.first?["path"] as? String
        XCTAssertEqual(copiedPath, result.draftFolder.appendingPathComponent("material/import/source.mov").path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: copiedPath ?? ""))
        XCTAssertEqual((draftInfo["config"] as? [String: Any])?["material_save_mode"] as? Int, 1)

        let metaInfo = try JSONDictionary.load(from: result.draftFolder.appendingPathComponent("draft_meta_info.json"))
        let metaVideos = ((metaInfo["draft_materials"] as? [[String: Any]])?.first?["value"] as? [[String: Any]]) ?? []
        XCTAssertEqual(metaVideos.first?["file_Path"] as? String, copiedPath)

        let tracks = draftInfo["tracks"] as? [[String: Any]] ?? []
        XCTAssertFalse(tracks.isEmpty)
        let videoTrack = tracks.first { ($0["type"] as? String) == "video" }
        let textTrack = tracks.first { ($0["type"] as? String) == "text" }
        let videoSegments = videoTrack?["segments"] as? [[String: Any]] ?? []
        XCTAssertEqual(videoSegments.count, 1)
        let textSegments = textTrack?["segments"] as? [[String: Any]] ?? []
        XCTAssertEqual(textSegments.count, 1)
        let textMaterials = (draftInfo["materials"] as? [String: Any])?["texts"] as? [[String: Any]] ?? []
        XCTAssertEqual(textMaterials.count, 1)
        XCTAssertEqual(videoMaterials?.count, 1)
        XCTAssertEqual(videoSegments.first?["material_id"] as? String, videoMaterials?.first?["id"] as? String)

        let virtualStore = try JSONDictionary.load(from: result.draftFolder.appendingPathComponent("draft_virtual_store.json"))
        let store = virtualStore["draft_virtual_store"] as? [[String: Any]] ?? []
        let links = store.first(where: { ($0["type"] as? Int) == 1 })?["value"] as? [[String: Any]] ?? []
        XCTAssertEqual(links.count, 1)
    }

    func testWriteDraftCreatesUniqueVideoMaterialPerSegment() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("autocut_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let templateSource = "/Users/sen/Movies/JianyingPro/User Data/Projects/com.lveditor.draft/5月22日 (3)/template.tmp"
        guard FileManager.default.fileExists(atPath: templateSource) else {
            throw XCTSkip("本地剪映模板不存在，跳过集成测试")
        }
        let templateURL = tempRoot.appendingPathComponent("template.tmp")
        try FileManager.default.copyItem(atPath: templateSource, toPath: templateURL.path)

        let rootMeta: [String: Any] = [
            "root_path": tempRoot.path,
            "draft_ids": 0,
            "all_draft_store": [],
        ]
        try JSONDictionary.write(rootMeta, to: tempRoot.appendingPathComponent("root_meta_info.json"))

        let sourceVideo = tempRoot.appendingPathComponent("source.mov")
        try Data(repeating: 0, count: 1024).write(to: sourceVideo)

        let settings = AppSettings(jianyingDraftPath: tempRoot.path)
        let writer = DraftWriter(settings: settings)
        let videoPath = sourceVideo.path
        let metadata = VideoAssetMetadata(
            path: videoPath,
            fileName: "source.mov",
            durationUs: 30_000_000,
            width: 1080,
            height: 1920,
            hasAudio: true
        )

        let plan = CutPlan(
            segments: [
                CutSegment(
                    scriptIndex: 0, scriptText: "A", videoFile: "source.mov", videoPath: videoPath,
                    sourceStartMs: 0, sourceEndMs: 2000, targetStartMs: 0, targetEndMs: 2000
                ),
                CutSegment(
                    scriptIndex: 1, scriptText: "B", videoFile: "source.mov", videoPath: videoPath,
                    sourceStartMs: 3000, sourceEndMs: 5000, targetStartMs: 2000, targetEndMs: 4000
                ),
                CutSegment(
                    scriptIndex: 2, scriptText: "C", videoFile: "source.mov", videoPath: videoPath,
                    sourceStartMs: 6000, sourceEndMs: 8000, targetStartMs: 4000, targetEndMs: 6000
                ),
            ]
        )

        let result = try writer.write(
            plan: plan,
            videoMetadata: [videoPath: metadata],
            draftName: "autoCut_multi_mat",
            templateURL: templateURL
        )

        let draftInfo = try JSONDictionary.load(from: result.draftFolder.appendingPathComponent("draft_info.json"))
        let videoMaterials = (draftInfo["materials"] as? [String: Any])?["videos"] as? [[String: Any]] ?? []
        let videoTrack = (draftInfo["tracks"] as? [[String: Any]] ?? []).first { ($0["type"] as? String) == "video" }
        let videoSegments = videoTrack?["segments"] as? [[String: Any]] ?? []
        let materialIDs = Set(videoMaterials.compactMap { $0["id"] as? String })
        let segmentMaterialIDs = videoSegments.compactMap { $0["material_id"] as? String }

        XCTAssertEqual(videoSegments.count, 3)
        XCTAssertEqual(videoMaterials.count, 3)
        XCTAssertEqual(materialIDs.count, 3)
        XCTAssertEqual(Set(segmentMaterialIDs), materialIDs)
    }

    func testWriteDraftVideoSegmentUsesNativeAuxiliaryRefOrder() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("autocut_refs_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let templateSource = "/Users/sen/Movies/JianyingPro/User Data/Projects/com.lveditor.draft/5月22日 (3)/template.tmp"
        guard FileManager.default.fileExists(atPath: templateSource) else {
            throw XCTSkip("本地剪映模板不存在，跳过集成测试")
        }
        let templateURL = tempRoot.appendingPathComponent("template.tmp")
        try FileManager.default.copyItem(atPath: templateSource, toPath: templateURL.path)
        try JSONDictionary.write(
            ["root_path": tempRoot.path, "draft_ids": 0, "all_draft_store": []],
            to: tempRoot.appendingPathComponent("root_meta_info.json")
        )

        let sourceVideo = tempRoot.appendingPathComponent("source.mov")
        try Data(repeating: 0, count: 1024).write(to: sourceVideo)
        let videoPath = sourceVideo.path
        let metadata = VideoAssetMetadata(
            path: videoPath, fileName: "source.mov", durationUs: 30_000_000,
            width: 1080, height: 1920, hasAudio: true
        )
        let plan = CutPlan(segments: [
            CutSegment(
                scriptIndex: 0, scriptText: "A", videoFile: "source.mov", videoPath: videoPath,
                sourceStartMs: 0, sourceEndMs: 2000, targetStartMs: 0, targetEndMs: 2000
            ),
        ])
        let result = try DraftWriter(settings: AppSettings(jianyingDraftPath: tempRoot.path)).write(
            plan: plan, videoMetadata: [videoPath: metadata], draftName: "refs_test", templateURL: templateURL
        )

        let draftInfo = try JSONDictionary.load(from: result.draftFolder.appendingPathComponent("draft_info.json"))
        let mats = draftInfo["materials"] as? [String: Any] ?? [:]
        func bucket(of id: String) -> String? {
            for (key, value) in mats {
                guard let arr = value as? [[String: Any]] else { continue }
                if arr.contains(where: { ($0["id"] as? String) == id }) { return key }
            }
            return nil
        }
        let videoTrack = (draftInfo["tracks"] as? [[String: Any]] ?? []).first { ($0["type"] as? String) == "video" }
        let refs = (videoTrack?["segments"] as? [[String: Any]])?.first?["extra_material_refs"] as? [String] ?? []
        XCTAssertEqual(refs.count, 4)
        XCTAssertEqual(bucket(of: refs[0]), "speeds")
        XCTAssertEqual(bucket(of: refs[1]), "canvases")
        XCTAssertEqual(bucket(of: refs[2]), "sound_channel_mappings")
        XCTAssertEqual(bucket(of: refs[3]), "vocal_separations")
        XCTAssertEqual((mats["loudnesses"] as? [[String: Any]])?.count, 0)
    }

    func testRestoreFromBackupOverwritesDraftInfo() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("autocut_restore_\(UUID().uuidString)", isDirectory: true)
        let draftFolder = tempRoot.appendingPathComponent("draft", isDirectory: true)
        try FileManager.default.createDirectory(at: draftFolder, withIntermediateDirectories: true)

        let original: [String: Any] = ["id": "draft-1", "name": "original", "duration": 1_000_000, "tracks": []]
        let modified: [String: Any] = ["id": "draft-1", "name": "modified", "duration": 2_000_000, "tracks": []]
        try JSONDictionary.write(original, to: draftFolder.appendingPathComponent(DraftWriter.backupFileName))
        try JSONDictionary.write(modified, to: draftFolder.appendingPathComponent("draft_info.json"))

        let settings = AppSettings(jianyingDraftPath: tempRoot.path)
        try DraftWriter(settings: settings).restoreFromBackup(draftFolder: draftFolder)

        let restored = try JSONDictionary.load(from: draftFolder.appendingPathComponent("draft_info.json"))
        XCTAssertEqual(restored["name"] as? String, "original")
        XCTAssertEqual((restored["duration"] as? NSNumber)?.int64Value, 1_000_000)

        let template2 = try JSONDictionary.load(from: draftFolder.appendingPathComponent("template-2.tmp"))
        XCTAssertEqual(template2["name"] as? String, "original")

        try? FileManager.default.removeItem(at: tempRoot)
    }

    func testWriteDraftSplitsSubtitlesByPunctuation() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("autocut_subtitle_split_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let templateSource = "/Users/sen/Movies/JianyingPro/User Data/Projects/com.lveditor.draft/5月22日 (3)/template.tmp"
        guard FileManager.default.fileExists(atPath: templateSource) else {
            throw XCTSkip("本地剪映模板不存在，跳过集成测试")
        }
        let templateURL = tempRoot.appendingPathComponent("template.tmp")
        try FileManager.default.copyItem(atPath: templateSource, toPath: templateURL.path)
        try JSONDictionary.write(
            ["root_path": tempRoot.path, "draft_ids": 0, "all_draft_store": []],
            to: tempRoot.appendingPathComponent("root_meta_info.json")
        )

        let sourceVideo = tempRoot.appendingPathComponent("source.mov")
        try Data(repeating: 0, count: 1024).write(to: sourceVideo)
        let videoPath = sourceVideo.path
        let metadata = VideoAssetMetadata(
            path: videoPath, fileName: "source.mov", durationUs: 30_000_000,
            width: 1080, height: 1920, hasAudio: true
        )

        let subtitlePhrases = [
            SubtitlePhrase(text: "天热了就别再给孩子穿那种又厚又闷的纸尿裤了", sourceStartMs: 0, sourceEndMs: 2000),
            SubtitlePhrase(text: "试试baby care这个又轻薄又透气", sourceStartMs: 2000, sourceEndMs: 4000),
            SubtitlePhrase(text: "孩子穿着真的很舒服", sourceStartMs: 4000, sourceEndMs: 6000),
            SubtitlePhrase(text: "而且大品牌的活动不常有哈", sourceStartMs: 6000, sourceEndMs: 8000),
        ]
        let plan = CutPlan(
            segments: [
                CutSegment(
                    scriptIndex: 0,
                    scriptText: "天热了就别再给孩子穿那种又厚又闷的纸尿裤了，试试baby care这个又轻薄又透气，孩子穿着真的很舒服，而且大品牌的活动不常有哈",
                    videoFile: "source.mov",
                    videoPath: videoPath,
                    sourceStartMs: 0,
                    sourceEndMs: 8000,
                    targetStartMs: 0,
                    targetEndMs: 8000,
                    subtitlePhrases: subtitlePhrases
                ),
            ]
        )

        let result = try DraftWriter(settings: AppSettings(jianyingDraftPath: tempRoot.path)).write(
            plan: plan,
            videoMetadata: [videoPath: metadata],
            draftName: "subtitle_split_test",
            templateURL: templateURL
        )

        let draftInfo = try JSONDictionary.load(from: result.draftFolder.appendingPathComponent("draft_info.json"))
        let videoTrack = (draftInfo["tracks"] as? [[String: Any]] ?? []).first { ($0["type"] as? String) == "video" }
        let textTrack = (draftInfo["tracks"] as? [[String: Any]] ?? []).first { ($0["type"] as? String) == "text" }
        let videoSegments = videoTrack?["segments"] as? [[String: Any]] ?? []
        let textSegments = textTrack?["segments"] as? [[String: Any]] ?? []
        let textMaterials = (draftInfo["materials"] as? [String: Any])?["texts"] as? [[String: Any]] ?? []

        XCTAssertEqual(videoSegments.count, 1)
        XCTAssertEqual(textSegments.count, 4)
        XCTAssertEqual(textMaterials.count, 4)

        var totalDurationUs: Int64 = 0
        for segment in textSegments {
            let timerange = segment["target_timerange"] as? [String: Any] ?? [:]
            totalDurationUs += (timerange["duration"] as? NSNumber)?.int64Value ?? 0
        }
        XCTAssertEqual(totalDurationUs, 8_000_000)

        try? FileManager.default.removeItem(at: tempRoot)
    }
}

private extension Array where Element == ScriptSentence {
    func joined(separator: String) -> String {
        map(\.text).joined(separator: separator)
    }
}
