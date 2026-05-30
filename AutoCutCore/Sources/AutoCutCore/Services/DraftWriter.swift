import Foundation

public struct DraftWriter: Sendable {
    public static let backupFileName = "draft_info.autocut.bak.json"
    static let materialImportSubpath = "material/import"

    private let settings: AppSettings

    public init(settings: AppSettings) {
        self.settings = settings
    }

    public struct WriteResult: Sendable {
        public let draftName: String
        public let draftFolder: URL
        public let draftID: String
    }

    public func write(
        plan: CutPlan,
        videoMetadata: [String: VideoAssetMetadata],
        draftName: String,
        templateURL: URL?
    ) throws -> WriteResult {
        let rootPath = settings.jianyingDraftPath
        let rootURL = URL(fileURLWithPath: rootPath, isDirectory: true)
        guard FileManager.default.fileExists(atPath: rootPath) else {
            throw AutoCutError.draftWriteFailed("剪映草稿目录不存在：\(rootPath)")
        }

        let template = try loadTemplate(preferredURL: templateURL, rootURL: rootURL)
        let draftID = UUIDGenerator.newUUID()
        let folderName = sanitizeDraftName(draftName)
        let draftFolder = rootURL.appendingPathComponent(folderName, isDirectory: true)

        if FileManager.default.fileExists(atPath: draftFolder.path) {
            try FileManager.default.removeItem(at: draftFolder)
        }
        try FileManager.default.createDirectory(at: draftFolder, withIntermediateDirectories: true)

        let resolvedVideoMetadata = try copyVideosIntoDraftFolder(
            draftFolder: draftFolder,
            videoMetadata: videoMetadata
        )

        var draftInfo = template
        draftInfo["id"] = draftID
        draftInfo["name"] = folderName
        draftInfo["duration"] = Microseconds.fromMs(plan.totalDurationMs)
        applyMaterialSaveMode(&draftInfo)

        let built = try buildDraftContent(plan: plan, videoMetadata: resolvedVideoMetadata)
        var materials = draftInfo["materials"] as? [String: Any] ?? [:]
        materials.merge(built.materials) { _, new in new }
        draftInfo["materials"] = materials
        draftInfo["tracks"] = built.tracks

        let nowUs = Int64(Date().timeIntervalSince1970 * 1_000_000)
        draftInfo["create_time"] = nowUs
        draftInfo["update_time"] = nowUs

        let draftInfoURL = draftFolder.appendingPathComponent("draft_info.json")
        let template2URL = draftFolder.appendingPathComponent("template-2.tmp")
        try JSONDictionary.write(draftInfo, to: draftInfoURL)
        try JSONDictionary.write(draftInfo, to: template2URL)

        let materialsSize = resolvedVideoMetadata.values.reduce(Int64(0)) { partial, meta in
            partial + fileSize(at: meta.path)
        }

        let metaInfo = makeDraftMetaInfo(
            draftID: draftID,
            draftName: folderName,
            draftFolder: draftFolder,
            rootPath: rootPath,
            durationUs: Microseconds.fromMs(plan.totalDurationMs),
            videoEntries: built.metaVideoEntries,
            materialsSize: materialsSize,
            nowUs: nowUs
        )
        try JSONDictionary.write(metaInfo, to: draftFolder.appendingPathComponent("draft_meta_info.json"))

        let virtualStore = makeDraftVirtualStore(localMaterialIDs: built.localMaterialIDs)
        try JSONDictionary.write(virtualStore, to: draftFolder.appendingPathComponent("draft_virtual_store.json"))

        try writeAuxiliaryDraftFiles(in: draftFolder)

        let settingsText = """
        [General]
        draft_create_time=\(nowUs / 1000)
        draft_last_edit_time=\(nowUs / 1000)
        """
        try settingsText.write(to: draftFolder.appendingPathComponent("draft_settings"), atomically: true, encoding: .utf8)

        try registerInRootMeta(
            rootURL: rootURL,
            draftID: draftID,
            draftName: folderName,
            draftFolder: draftFolder,
            durationUs: Microseconds.fromMs(plan.totalDurationMs),
            nowUs: nowUs
        )

        return WriteResult(draftName: folderName, draftFolder: draftFolder, draftID: draftID)
    }

    public func update(
        existingFolder: URL,
        plan: CutPlan,
        videoMetadata: [String: VideoAssetMetadata]
    ) throws -> WriteResult {
        let draftInfoURL = existingFolder.appendingPathComponent("draft_info.json")
        guard FileManager.default.fileExists(atPath: draftInfoURL.path) else {
            throw AutoCutError.draftWriteFailed("找不到 draft_info.json")
        }

        let backupURL = existingFolder.appendingPathComponent(Self.backupFileName)
        if FileManager.default.fileExists(atPath: backupURL.path) {
            try FileManager.default.removeItem(at: backupURL)
        }
        try FileManager.default.copyItem(at: draftInfoURL, to: backupURL)

        var draftInfo = try JSONDictionary.load(from: draftInfoURL)
        let draftID = (draftInfo["id"] as? String) ?? UUIDGenerator.newUUID()
        let folderName = (draftInfo["name"] as? String) ?? existingFolder.lastPathComponent
        let rootPath = settings.jianyingDraftPath
        let rootURL = URL(fileURLWithPath: rootPath, isDirectory: true)

        draftInfo["duration"] = Microseconds.fromMs(plan.totalDurationMs)
        applyMaterialSaveMode(&draftInfo)

        let resolvedVideoMetadata = try copyVideosIntoDraftFolder(
            draftFolder: existingFolder,
            videoMetadata: videoMetadata
        )

        let existingTracks = draftInfo["tracks"] as? [[String: Any]] ?? []
        let preservedTrackIDs = PreservedTrackIDs(
            video: existingTracks.first(where: { ($0["type"] as? String) == "video" })?["id"] as? String,
            text: existingTracks.first(where: { ($0["type"] as? String) == "text" })?["id"] as? String
        )

        let built = try buildDraftContent(
            plan: plan,
            videoMetadata: resolvedVideoMetadata,
            preservedTrackIDs: preservedTrackIDs
        )
        var materials = draftInfo["materials"] as? [String: Any] ?? [:]
        materials.merge(built.materials) { _, new in new }
        draftInfo["materials"] = materials
        draftInfo["tracks"] = built.tracks

        let nowUs = Int64(Date().timeIntervalSince1970 * 1_000_000)
        draftInfo["update_time"] = nowUs

        let template2URL = existingFolder.appendingPathComponent("template-2.tmp")
        try JSONDictionary.write(draftInfo, to: draftInfoURL)
        try JSONDictionary.write(draftInfo, to: template2URL)

        let materialsSize = resolvedVideoMetadata.values.reduce(Int64(0)) { partial, meta in
            partial + fileSize(at: meta.path)
        }

        let metaInfoURL = existingFolder.appendingPathComponent("draft_meta_info.json")
        if FileManager.default.fileExists(atPath: metaInfoURL.path) {
            var metaInfo = try JSONDictionary.load(from: metaInfoURL)
            metaInfo["tm_draft_modified"] = nowUs
            metaInfo["tm_duration"] = Microseconds.fromMs(plan.totalDurationMs)
            metaInfo["draft_name"] = folderName
            if var draftMaterials = metaInfo["draft_materials"] as? [[String: Any]],
               !draftMaterials.isEmpty
            {
                draftMaterials[0]["value"] = built.metaVideoEntries
                metaInfo["draft_materials"] = draftMaterials
            }
            metaInfo["draft_timeline_materials_size_"] = materialsSize
            try JSONDictionary.write(metaInfo, to: metaInfoURL)
        }

        let virtualStore = makeDraftVirtualStore(localMaterialIDs: built.localMaterialIDs)
        try JSONDictionary.write(virtualStore, to: existingFolder.appendingPathComponent("draft_virtual_store.json"))

        let settingsURL = existingFolder.appendingPathComponent("draft_settings")
        if FileManager.default.fileExists(atPath: settingsURL.path) {
            let settingsText = """
            [General]
            draft_last_edit_time=\(nowUs / 1000)
            """
            try settingsText.write(to: settingsURL, atomically: true, encoding: .utf8)
        }

        try updateRootMetaEntry(
            rootURL: rootURL,
            draftID: draftID,
            draftName: folderName,
            draftFolder: existingFolder,
            durationUs: Microseconds.fromMs(plan.totalDurationMs),
            nowUs: nowUs
        )

        return WriteResult(draftName: folderName, draftFolder: existingFolder, draftID: draftID)
    }

    public static func hasBackup(in draftFolder: URL) -> Bool {
        FileManager.default.fileExists(atPath: draftFolder.appendingPathComponent(backupFileName).path)
    }

    public func restoreFromBackup(draftFolder: URL) throws {
        let backupURL = draftFolder.appendingPathComponent(Self.backupFileName)
        guard FileManager.default.fileExists(atPath: backupURL.path) else {
            throw AutoCutError.draftWriteFailed("找不到 autoCut 备份（\(Self.backupFileName)）")
        }

        let draftInfoURL = draftFolder.appendingPathComponent("draft_info.json")
        let template2URL = draftFolder.appendingPathComponent("template-2.tmp")

        if FileManager.default.fileExists(atPath: draftInfoURL.path) {
            try FileManager.default.removeItem(at: draftInfoURL)
        }
        try FileManager.default.copyItem(at: backupURL, to: draftInfoURL)

        if FileManager.default.fileExists(atPath: template2URL.path) {
            try FileManager.default.removeItem(at: template2URL)
        }
        try FileManager.default.copyItem(at: backupURL, to: template2URL)

        let draftInfo = try JSONDictionary.load(from: draftInfoURL)
        let draftID = (draftInfo["id"] as? String) ?? draftFolder.lastPathComponent
        let durationUs = (draftInfo["duration"] as? NSNumber)?.int64Value
            ?? Int64((draftInfo["duration"] as? Double) ?? 0)
        let nowUs = Int64(Date().timeIntervalSince1970 * 1_000_000)

        let metaInfoURL = draftFolder.appendingPathComponent("draft_meta_info.json")
        if FileManager.default.fileExists(atPath: metaInfoURL.path) {
            var metaInfo = try JSONDictionary.load(from: metaInfoURL)
            metaInfo["tm_draft_modified"] = nowUs
            metaInfo["tm_duration"] = durationUs
            try JSONDictionary.write(metaInfo, to: metaInfoURL)
        }

        let rootURL = URL(fileURLWithPath: settings.jianyingDraftPath, isDirectory: true)
        try updateRootMetaEntry(
            rootURL: rootURL,
            draftID: draftID,
            draftName: (draftInfo["name"] as? String) ?? draftFolder.lastPathComponent,
            draftFolder: draftFolder,
            durationUs: durationUs,
            nowUs: nowUs
        )
    }

    private struct PreservedTrackIDs {
        let video: String?
        let text: String?
    }

    private struct BuiltDraftContent {
        let materials: [String: Any]
        let tracks: [[String: Any]]
        let metaVideoEntries: [[String: Any]]
        let localMaterialIDs: [String]
    }

    private func buildDraftContent(
        plan: CutPlan,
        videoMetadata: [String: VideoAssetMetadata],
        preservedTrackIDs: PreservedTrackIDs? = nil
    ) throws -> BuiltDraftContent {
        var videos: [[String: Any]] = []
        var speeds: [[String: Any]] = []
        var canvases: [[String: Any]] = []
        var vocalSeparations: [[String: Any]] = []
        var soundMappings: [[String: Any]] = []
        var animations: [[String: Any]] = []
        var texts: [[String: Any]] = []

        var metaVideoEntries: [[String: Any]] = []
        var localMaterialIDs: [String] = []

        var segments: [[String: Any]] = []
        for cut in plan.segments {
            guard let meta = videoMetadata[cut.videoPath] else { continue }
            try validateSourcePath(meta.path)

            // 剪映要求每个时间线片段拥有独立的 video material（同路径也各自一条）。
            let materialID = UUIDGenerator.newUUID()
            let localID = UUIDGenerator.newLocalMaterialID()
            videos.append(makeVideoMaterial(meta: meta, materialID: materialID, localID: localID))
            localMaterialIDs.append(localID)
            metaVideoEntries.append(makeMetaVideoEntry(meta: meta, localID: localID))

            let aux = makeVideoSegmentAuxiliaryMaterials(
                speeds: &speeds,
                canvases: &canvases,
                vocalSeparations: &vocalSeparations,
                soundMappings: &soundMappings
            )

            segments.append(
                makeVideoSegment(
                    materialID: materialID,
                    sourceStartUs: Microseconds.fromMs(cut.sourceStartMs),
                    sourceDurationUs: Microseconds.fromMs(cut.sourceDurationMs),
                    targetStartUs: Microseconds.fromMs(cut.targetStartMs),
                    targetDurationUs: Microseconds.fromMs(cut.targetDurationMs),
                    extraRefs: aux
                )
            )
        }

        var textSegments: [[String: Any]] = []
        var textRenderIndex = 0
        for cut in plan.segments {
            let entries = subtitleEntries(for: cut)
            for entry in entries {
                let textMaterialID = UUIDGenerator.newUUID()
                let animationID = UUIDGenerator.newUUID()
                animations.append([
                    "animations": [],
                    "id": animationID,
                    "multi_language_current": "none",
                    "type": "sticker_animation",
                ])
                texts.append(makeTextMaterial(id: textMaterialID, text: entry.text))

                textSegments.append(
                    makeTextSegment(
                        materialID: textMaterialID,
                        targetStartUs: Microseconds.fromMs(entry.targetStartMs),
                        targetDurationUs: Microseconds.fromMs(entry.targetDurationMs),
                        animationID: animationID,
                        renderIndex: 14000 + textRenderIndex
                    )
                )
                textRenderIndex += 1
            }
        }

        let materials: [String: Any] = [
            "videos": videos,
            "texts": texts,
            "speeds": speeds,
            "canvases": canvases,
            "vocal_separations": vocalSeparations,
            "sound_channel_mappings": soundMappings,
            "loudnesses": [] as [[String: Any]],
            "material_animations": animations,
        ]

        let videoTrack: [String: Any] = [
            "attribute": 0,
            "flag": 0,
            "id": preservedTrackIDs?.video ?? UUIDGenerator.newUUID(),
            "is_default_name": true,
            "name": "",
            "segments": segments,
            "type": "video",
        ]
        var tracks: [[String: Any]] = [videoTrack]
        if !textSegments.isEmpty {
            tracks.append([
                "attribute": 0,
                "flag": 0,
                "id": preservedTrackIDs?.text ?? UUIDGenerator.newUUID(),
                "is_default_name": true,
                "name": "",
                "segments": textSegments,
                "type": "text",
            ])
        }

        return BuiltDraftContent(
            materials: materials,
            tracks: tracks,
            metaVideoEntries: metaVideoEntries,
            localMaterialIDs: localMaterialIDs
        )
    }

    private struct SubtitleTimelineEntry {
        let text: String
        let targetStartMs: Double
        let targetDurationMs: Double
    }

    private func subtitleEntries(for cut: CutSegment) -> [SubtitleTimelineEntry] {
        if let phrases = cut.subtitlePhrases, phrases.count > 1 {
            return phrases.compactMap { phrase in
                let text = AsrTextCleaner.subtitleText(phrase.text)
                guard !text.isEmpty else { return nil }
                let timing = mapPhraseToTarget(phrase: phrase, cut: cut)
                return SubtitleTimelineEntry(
                    text: text,
                    targetStartMs: timing.startMs,
                    targetDurationMs: timing.durationMs
                )
            }
        }

        let subtitle = AsrTextCleaner.subtitleText(cut.scriptText)
        guard !subtitle.isEmpty else { return [] }
        return [
            SubtitleTimelineEntry(
                text: subtitle,
                targetStartMs: cut.targetStartMs,
                targetDurationMs: cut.targetDurationMs
            ),
        ]
    }

    private func mapPhraseToTarget(
        phrase: SubtitlePhrase,
        cut: CutSegment
    ) -> (startMs: Double, durationMs: Double) {
        let sourceDuration = cut.sourceDurationMs
        guard sourceDuration > 0 else {
            return (cut.targetStartMs, cut.targetDurationMs)
        }

        let ratioStart = max(0, min(1, (phrase.sourceStartMs - cut.sourceStartMs) / sourceDuration))
        let ratioEnd = max(ratioStart, min(1, (phrase.sourceEndMs - cut.sourceStartMs) / sourceDuration))
        let targetStart = cut.targetStartMs + ratioStart * cut.targetDurationMs
        let targetEnd = cut.targetStartMs + ratioEnd * cut.targetDurationMs
        return (targetStart, max(0, targetEnd - targetStart))
    }

    private func updateRootMetaEntry(
        rootURL: URL,
        draftID: String,
        draftName: String,
        draftFolder: URL,
        durationUs: Int64,
        nowUs: Int64
    ) throws {
        let rootMetaURL = rootURL.appendingPathComponent("root_meta_info.json")
        guard FileManager.default.fileExists(atPath: rootMetaURL.path) else { return }

        var rootMeta = try JSONDictionary.load(from: rootMetaURL)
        var store = rootMeta["all_draft_store"] as? [[String: Any]] ?? []
        guard let index = store.firstIndex(where: { ($0["draft_id"] as? String) == draftID }) else { return }

        var entry = store[index]
        entry["draft_name"] = draftName
        entry["tm_draft_modified"] = nowUs
        entry["tm_duration"] = durationUs
        store[index] = entry
        rootMeta["all_draft_store"] = store
        try JSONDictionary.write(rootMeta, to: rootMetaURL)
    }

    private func loadTemplate(preferredURL: URL?, rootURL: URL) throws -> [String: Any] {
        if let preferredURL, FileManager.default.fileExists(atPath: preferredURL.path) {
            return try JSONDictionary.load(from: preferredURL)
        }

        let candidates = [
            rootURL.appendingPathComponent("5月22日 (3)/template.tmp"),
            rootURL.appendingPathComponent("template.tmp"),
        ]
        for candidate in candidates {
            if FileManager.default.fileExists(atPath: candidate.path) {
                return try JSONDictionary.load(from: candidate)
            }
        }

        if let bundled = Bundle.main.url(forResource: "draft_template", withExtension: "json") {
            return try JSONDictionary.load(from: bundled)
        }

        throw AutoCutError.missingTemplate
    }

    private func sanitizeDraftName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = name.components(separatedBy: invalid).joined(separator: "_")
        return cleaned.isEmpty ? "autoCut_\(Int(Date().timeIntervalSince1970))" : cleaned
    }

    private func validateSourcePath(_ sourcePath: String) throws {
        guard FileManager.default.fileExists(atPath: sourcePath) else {
            throw AutoCutError.fileNotFound(sourcePath)
        }
    }

    private func applyMaterialSaveMode(_ draftInfo: inout [String: Any]) {
        var config = draftInfo["config"] as? [String: Any] ?? [:]
        config["material_save_mode"] = 1
        draftInfo["config"] = config
    }

    private func materialImportFolder(in draftFolder: URL) -> URL {
        draftFolder.appendingPathComponent(Self.materialImportSubpath, isDirectory: true)
    }

    private func copyVideosIntoDraftFolder(
        draftFolder: URL,
        videoMetadata: [String: VideoAssetMetadata]
    ) throws -> [String: VideoAssetMetadata] {
        let importFolder = materialImportFolder(in: draftFolder)
        try FileManager.default.createDirectory(at: importFolder, withIntermediateDirectories: true)

        let importPrefix = importFolder.path + "/"
        var copiedPaths: [String: String] = [:]
        var resolved: [String: VideoAssetMetadata] = [:]

        for (key, meta) in videoMetadata {
            try validateSourcePath(meta.path)

            let draftPath: String
            if meta.path.hasPrefix(importPrefix) {
                draftPath = meta.path
            } else if let existing = copiedPaths[meta.path] {
                draftPath = existing
            } else {
                let destination = importDestinationURL(
                    sourcePath: meta.path,
                    fileName: meta.fileName,
                    importFolder: importFolder
                )
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.copyItem(atPath: meta.path, toPath: destination.path)
                draftPath = destination.path
                copiedPaths[meta.path] = draftPath
            }

            resolved[key] = VideoAssetMetadata(
                path: draftPath,
                fileName: meta.fileName,
                durationUs: meta.durationUs,
                width: meta.width,
                height: meta.height,
                hasAudio: meta.hasAudio
            )
        }

        return resolved
    }

    private func importDestinationURL(
        sourcePath: String,
        fileName: String,
        importFolder: URL
    ) -> URL {
        let sanitized = sanitizeImportFileName(fileName.isEmpty ? URL(fileURLWithPath: sourcePath).lastPathComponent : fileName)
        let primary = importFolder.appendingPathComponent(sanitized)
        guard FileManager.default.fileExists(atPath: primary.path) else {
            return primary
        }

        let stem = (sanitized as NSString).deletingPathExtension
        let ext = (sanitized as NSString).pathExtension
        let suffix = String(format: "%08x", stablePathHash(sourcePath))
        let deduped = ext.isEmpty ? "\(stem)_\(suffix)" : "\(stem)_\(suffix).\(ext)"
        return importFolder.appendingPathComponent(deduped)
    }

    private func sanitizeImportFileName(_ fileName: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = fileName.components(separatedBy: invalid).joined(separator: "_")
        return cleaned.isEmpty ? "video.mov" : cleaned
    }

    private func stablePathHash(_ path: String) -> UInt32 {
        var hash: UInt32 = 5381
        for byte in path.utf8 {
            hash = ((hash &<< 5) &+ hash) &+ UInt32(byte)
        }
        return hash
    }

    private func fileSize(at path: String) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return attributes?[.size] as? Int64 ?? 0
    }

    private func writeAuxiliaryDraftFiles(in draftFolder: URL) throws {
        let attachment: [String: Any] = [
            "ai_packaging_infos": [],
            "ai_packaging_report_info": [
                "caption_id_list": [],
                "task_id": "",
                "text_style": "",
                "tos_id": "",
                "video_category": "",
            ],
            "commercial_music_category_ids": [],
            "pc_feature_flag": 0,
            "recognize_tasks": [],
            "template_item_infos": [],
            "unlock_template_ids": [],
        ]
        try JSONDictionary.write(attachment, to: draftFolder.appendingPathComponent("attachment_pc_common.json"))

        let agency = ["marterials": NSNull(), "use_converter": false, "video_resolution": 720] as [String: Any]
        try JSONDictionary.write(agency, to: draftFolder.appendingPathComponent("draft_agency_config.json"))

        try Data().write(to: draftFolder.appendingPathComponent("draft_biz_config.json"))
        try FileManager.default.createDirectory(at: draftFolder.appendingPathComponent("common_attachment", isDirectory: true), withIntermediateDirectories: true)
    }

    private func makeDraftVirtualStore(localMaterialIDs: [String]) -> [String: Any] {
        let virtualLinks = localMaterialIDs.map { localID in
            ["child_id": localID, "parent_id": ""] as [String: Any]
        }
        return [
            "draft_materials": [],
            "draft_virtual_store": [
                [
                    "type": 0,
                    "value": [[
                        "creation_time": 0,
                        "display_name": "",
                        "filter_type": 0,
                        "id": "",
                        "import_time": 0,
                        "import_time_us": 0,
                        "sort_sub_type": 0,
                        "sort_type": 0,
                    ]],
                ],
                ["type": 1, "value": virtualLinks],
                ["type": 2, "value": []],
            ],
        ]
    }

    private func makeVideoMaterial(meta: VideoAssetMetadata, materialID: String, localID: String) -> [String: Any] {
        [
            "aigc_type": "none",
            "audio_fade": NSNull(),
            "cartoon_path": "",
            "category_id": "",
            "category_name": "local",
            "check_flag": 63487,
            "crop": [
                "lower_left_x": 0.0,
                "lower_left_y": 1.0,
                "lower_right_x": 1.0,
                "lower_right_y": 1.0,
                "upper_left_x": 0.0,
                "upper_left_y": 0.0,
                "upper_right_x": 1.0,
                "upper_right_y": 0.0,
            ],
            "crop_ratio": "free",
            "crop_scale": 1.0,
            "duration": meta.durationUs,
            "extra_type_option": 0,
            "formula_id": "",
            "freeze": NSNull(),
            "has_audio": meta.hasAudio,
            "height": meta.height,
            "id": materialID,
            "intensifies_audio_path": "",
            "intensifies_path": "",
            "is_ai_generate_content": false,
            "is_copyright": false,
            "is_text_edit_overdub": false,
            "is_unified_beauty_mode": false,
            "local_id": "",
            "local_material_id": localID,
            "material_id": "",
            "material_name": meta.fileName,
            "material_url": "",
            "matting": ["flag": 0, "has_use_quick_brush": false, "has_use_quick_eraser": false, "interactiveTime": [], "path": "", "strokes": []],
            "media_path": "",
            "object_locked": NSNull(),
            "origin_material_id": "",
            "path": meta.path,
            "picture_from": "none",
            "picture_set_category_id": "",
            "picture_set_category_name": "",
            "request_id": "",
            "reverse_intensifies_path": "",
            "reverse_path": "",
            "smart_motion": NSNull(),
            "source": 0,
            "source_platform": 0,
            "stable": [
                "matrix_path": "",
                "stable_level": 0,
                "time_range": ["duration": 0, "start": 0],
            ],
            "shot_description": "",
            "team_id": "",
            "type": "video",
            "video_algorithm": [
                "algorithms": [],
                "complement_frame_config": NSNull(),
                "deflicker": NSNull(),
                "gameplay_configs": [],
                "motion_blur_config": NSNull(),
                "noise_reduction": NSNull(),
                "path": "",
                "quality_enhance": NSNull(),
                "time_range": NSNull(),
            ],
            "width": meta.width,
        ]
    }

    private func makeMetaVideoEntry(meta: VideoAssetMetadata, localID: String) -> [String: Any] {
        let nowSec = Int(Date().timeIntervalSince1970)
        return [
            "create_time": nowSec,
            "duration": meta.durationUs,
            "extra_info": meta.fileName,
            "file_Path": meta.path,
            "height": meta.height,
            "id": localID,
            "import_time": nowSec,
            "import_time_ms": Int64(Date().timeIntervalSince1970 * 1_000_000),
            "item_source": 1,
            "md5": "",
            "metetype": "video",
            "roughcut_time_range": ["duration": meta.durationUs, "start": 0],
            "sub_time_range": ["duration": -1, "start": -1],
            "type": 0,
            "width": meta.width,
        ]
    }

    private func makeVideoSegmentAuxiliaryMaterials(
        speeds: inout [[String: Any]],
        canvases: inout [[String: Any]],
        vocalSeparations: inout [[String: Any]],
        soundMappings: inout [[String: Any]]
    ) -> [String] {
        let speedID = UUIDGenerator.newUUID()
        speeds.append([
            "curve_speed": NSNull(),
            "id": speedID,
            "mode": 0,
            "speed": 1.0,
            "type": "speed",
        ])

        let canvasID = UUIDGenerator.newUUID()
        canvases.append([
            "album_image": "",
            "blur": 0.0,
            "color": "",
            "id": canvasID,
            "image": "",
            "image_id": "",
            "image_name": "",
            "source_platform": 0,
            "team_id": "",
            "type": "canvas_color",
        ])

        let soundID = UUIDGenerator.newUUID()
        soundMappings.append([
            "audio_channel_mapping": 0,
            "id": soundID,
            "is_config_open": false,
            "type": "none",
        ])

        let vocalID = UUIDGenerator.newUUID()
        vocalSeparations.append([
            "choice": 0,
            "id": vocalID,
            "production_path": "",
            "time_range": NSNull(),
            "type": "vocal_separation",
        ])

        // 剪映原生视频片段固定 4 个引用：speed → canvas → sound → vocal（不含 animation / loudness）。
        return [speedID, canvasID, soundID, vocalID]
    }

    private func makeVideoSegment(
        materialID: String,
        sourceStartUs: Int64,
        sourceDurationUs: Int64,
        targetStartUs: Int64,
        targetDurationUs: Int64,
        extraRefs: [String]
    ) -> [String: Any] {
        [
            "caption_info": NSNull(),
            "cartoon": false,
            "clip": [
                "alpha": 1.0,
                "flip": ["horizontal": false, "vertical": false],
                "rotation": 0.0,
                "scale": ["x": 1.0, "y": 1.0],
                "transform": ["x": 0.0, "y": 0.0],
            ],
            "common_keyframes": [],
            "enable_adjust": true,
            "enable_color_correct_adjust": false,
            "enable_color_curves": true,
            "enable_color_match_adjust": false,
            "enable_color_wheels": true,
            "enable_lut": true,
            "enable_smart_color_adjust": false,
            "extra_material_refs": extraRefs,
            "group_id": "",
            "hdr_settings": ["intensity": 1.0, "mode": 1, "nits": 1000],
            "id": UUIDGenerator.newUUID(),
            "intensifies_audio": false,
            "is_placeholder": false,
            "is_tone_modify": false,
            "keyframe_refs": [],
            "last_nonzero_volume": 1.0,
            "material_id": materialID,
            "render_index": 0,
            "responsive_layout": [
                "enable": false,
                "horizontal_pos_layout": 0,
                "size_layout": 0,
                "target_follow": "",
                "vertical_pos_layout": 0,
            ],
            "reverse": false,
            "source_timerange": ["duration": sourceDurationUs, "start": sourceStartUs],
            "speed": 1.0,
            "target_timerange": ["duration": targetDurationUs, "start": targetStartUs],
            "template_id": "",
            "template_scene": "default",
            "track_attribute": 0,
            "track_render_index": 0,
            "uniform_scale": ["on": true, "value": 1.0],
            "visible": true,
            "volume": 1.0,
        ]
    }

    private static let subtitleFontCandidates = [
        "/Applications/JianyingPro.app/Contents/Resources/Font/SystemFont/zh-hans.ttf",
        "/Applications/VideoFusion-macOS.app/Contents/Resources/Font/SystemFont/zh-hans.ttf",
    ]

    private var subtitleFontPath: String {
        for path in Self.subtitleFontCandidates where FileManager.default.fileExists(atPath: path) {
            return path
        }
        return Self.subtitleFontCandidates[0]
    }

    private func makeTextContentJSON(_ text: String) -> String {
        let length = text.count
        let payload: [String: Any] = [
            "styles": [[
                "fill": ["content": ["solid": ["color": [1, 1, 1]]]],
                "range": [0, length],
                "strokes": [[
                    "width": 0.08,
                    "content": ["solid": ["color": [0, 0, 0]]],
                ]],
                "useLetterColor": true,
                "size": 11,
                "font": ["path": subtitleFontPath, "id": ""],
            ]],
            "text": text,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else {
            return "{\"text\":\"\(text)\"}"
        }
        return json
    }

    private func makeTextMaterial(id: String, text: String) -> [String: Any] {
        [
            "add_type": 1,
            "alignment": 1,
            "background_alpha": 1.0,
            "background_color": "#000000",
            "background_height": 0.14,
            "background_horizontal_offset": 0.0,
            "background_round_radius": 0.0,
            "background_style": 0,
            "background_vertical_offset": 0.0,
            "background_width": 0.14,
            "base_content": "",
            "bold_width": 0.0,
            "border_alpha": 1.0,
            "border_color": "#000000",
            "border_width": 0.08,
            "check_flag": 15,
            "content": makeTextContentJSON(text),
            "fixed_height": -1.0,
            "fixed_width": -1.0,
            "font_path": subtitleFontPath,
            "font_size": 11.0,
            "font_source_platform": 0,
            "global_alpha": 1.0,
            "has_shadow": false,
            "id": id,
            "initial_scale": 1.0,
            "inner_padding": -1.0,
            "is_rich_text": false,
            "italic_degree": 0,
            "layer_weight": 1,
            "letter_spacing": 0.0,
            "line_feed": 1,
            "line_max_width": 0.82,
            "line_spacing": 0.02,
            "multi_language_current": "none",
            "name": "",
            "original_size": [],
            "shadow_alpha": 0.9,
            "shadow_angle": -45.0,
            "shadow_color": "",
            "shadow_distance": 5.0,
            "shadow_point": ["x": 0.6363961030678928, "y": -0.6363961030678927],
            "shadow_smoothing": 0.45,
            "shape_clip_x": false,
            "shape_clip_y": false,
            "sub_type": 0,
            "text_alpha": 1.0,
            "text_color": "#ffffff",
            "text_size": 30,
            "text_to_audio_ids": [],
            "tts_auto_update": false,
            "type": "subtitle",
            "typesetting": 0,
            "underline": false,
            "underline_offset": 0.22,
            "underline_width": 0.05,
            "use_effect_default_color": true,
        ]
    }

    private func makeTextSegment(
        materialID: String,
        targetStartUs: Int64,
        targetDurationUs: Int64,
        animationID: String,
        renderIndex: Int
    ) -> [String: Any] {
        [
            "caption_info": NSNull(),
            "cartoon": false,
            "clip": [
                "alpha": 1.0,
                "flip": ["horizontal": false, "vertical": false],
                "rotation": 0.0,
                "scale": ["x": 1.0, "y": 1.0],
                "transform": ["x": 0.0, "y": -0.56],
            ],
            "common_keyframes": [],
            "enable_adjust": false,
            "enable_color_correct_adjust": false,
            "enable_color_curves": true,
            "enable_color_match_adjust": false,
            "enable_color_wheels": true,
            "enable_lut": false,
            "enable_smart_color_adjust": false,
            "extra_material_refs": [animationID],
            "group_id": "",
            "hdr_settings": NSNull(),
            "id": UUIDGenerator.newUUID(),
            "intensifies_audio": false,
            "is_placeholder": false,
            "is_tone_modify": false,
            "keyframe_refs": [],
            "last_nonzero_volume": 1.0,
            "material_id": materialID,
            "render_index": renderIndex,
            "responsive_layout": [
                "enable": false,
                "horizontal_pos_layout": 0,
                "size_layout": 0,
                "target_follow": "",
                "vertical_pos_layout": 0,
            ],
            "reverse": false,
            "source_timerange": NSNull(),
            "speed": 1.0,
            "target_timerange": ["duration": targetDurationUs, "start": targetStartUs],
            "template_id": "",
            "template_scene": "default",
            "track_attribute": 0,
            "track_render_index": 2,
            "uniform_scale": ["on": true, "value": 1.0],
            "visible": true,
            "volume": 1.0,
        ]
    }

    private func makeDraftMetaInfo(
        draftID: String,
        draftName: String,
        draftFolder: URL,
        rootPath: String,
        durationUs: Int64,
        videoEntries: [[String: Any]],
        materialsSize: Int64,
        nowUs: Int64
    ) -> [String: Any] {
        [
            "cloud_package_completed_time": "",
            "draft_cloud_capcut_purchase_info": "",
            "draft_cloud_last_action_download": false,
            "draft_cloud_materials": [],
            "draft_cloud_purchase_info": "",
            "draft_cloud_template_id": "",
            "draft_cloud_tutorial_info": "",
            "draft_cloud_videocut_purchase_info": "",
            "draft_cover": "draft_cover.jpg",
            "draft_deeplink_url": "",
            "draft_enterprise_info": [
                "draft_enterprise_extra": "",
                "draft_enterprise_id": "",
                "draft_enterprise_name": "",
                "enterprise_material": [],
            ],
            "draft_fold_path": draftFolder.path,
            "draft_id": draftID,
            "draft_is_ai_packaging_used": false,
            "draft_is_ai_shorts": false,
            "draft_is_ai_translate": false,
            "draft_is_article_video_draft": false,
            "draft_is_from_deeplink": "false",
            "draft_is_invisible": false,
            "draft_materials": [
                ["type": 0, "value": videoEntries],
                ["type": 1, "value": []],
                ["type": 2, "value": []],
                ["type": 3, "value": []],
                ["type": 6, "value": []],
                ["type": 7, "value": []],
                ["type": 8, "value": []],
            ],
            "draft_materials_copied_info": [],
            "draft_name": draftName,
            "draft_new_version": "",
            "draft_removable_storage_device": "",
            "draft_root_path": rootPath,
            "draft_segment_extra_info": [],
            "draft_timeline_materials_size_": materialsSize,
            "draft_type": "",
            "tm_draft_cloud_completed": "",
            "tm_draft_cloud_modified": 0,
            "tm_draft_create": nowUs,
            "tm_draft_modified": nowUs,
            "tm_draft_removed": 0,
            "tm_duration": durationUs,
        ]
    }

    private func registerInRootMeta(
        rootURL: URL,
        draftID: String,
        draftName: String,
        draftFolder: URL,
        durationUs: Int64,
        nowUs: Int64
    ) throws {
        let rootMetaURL = rootURL.appendingPathComponent("root_meta_info.json")
        var rootMeta: [String: Any]
        if FileManager.default.fileExists(atPath: rootMetaURL.path) {
            rootMeta = try JSONDictionary.load(from: rootMetaURL)
        } else {
            rootMeta = [
                "root_path": rootURL.path,
                "draft_ids": 0,
                "all_draft_store": [],
            ]
        }

        var store = rootMeta["all_draft_store"] as? [[String: Any]] ?? []
        store.removeAll { ($0["draft_id"] as? String) == draftID }

        let entry: [String: Any] = [
            "draft_cover": draftFolder.appendingPathComponent("draft_cover.jpg").path,
            "draft_fold_path": draftFolder.path,
            "draft_id": draftID,
            "draft_name": draftName,
            "draft_root_path": rootURL.path,
            "draft_timeline_materials_size": 0,
            "tm_draft_create": nowUs,
            "draft_new_version": "",
            "draft_json_file": draftFolder.appendingPathComponent("draft_info.json").path,
            "tm_draft_modified": nowUs,
            "tm_duration": durationUs,
        ]
        store.insert(entry, at: 0)
        rootMeta["all_draft_store"] = store
        rootMeta["draft_ids"] = store.count

        try JSONDictionary.write(rootMeta, to: rootMetaURL)
    }
}
