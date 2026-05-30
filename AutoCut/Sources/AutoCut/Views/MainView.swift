import AutoCutCore
import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    @Environment(\.openSettings) private var openSettings
    @EnvironmentObject private var settingsStore: SettingsStore
    @StateObject private var viewModel: MainViewModel

    init(settingsStore: SettingsStore) {
        _viewModel = StateObject(wrappedValue: MainViewModel(settingsStore: settingsStore))
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            if viewModel.selectedProject != nil {
                detail
            } else {
                ContentUnavailableView("暂无草稿", systemImage: "doc.text")
            }
        }
        .onChange(of: viewModel.showSettings) { _, shouldOpen in
            if shouldOpen {
                openSettings()
                viewModel.showSettings = false
            }
        }
        .alert("出错了", isPresented: errorAlertPresented) {
            Button("好的", role: .cancel) {
                viewModel.dismissError()
            }
        } message: {
            Text(viewModel.selectedProject?.errorMessage ?? "")
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("autoCut")
                    .font(.largeTitle.bold())
                Spacer()
                Button {
                    viewModel.createProject()
                } label: {
                    Image(systemName: "plus")
                }
                .help("新建草稿")
            }

            if viewModel.runningProjectCount > 0 {
                Text("\(viewModel.runningProjectCount) 个任务进行中，可切换编辑其他草稿")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            List(selection: $viewModel.selectedProjectID) {
                ForEach(viewModel.projects) { project in
                    DraftProjectRow(project: project)
                        .tag(project.id)
                        .contextMenu {
                            Button("复制草稿") {
                                viewModel.duplicateProject(project.id)
                            }
                            if viewModel.projects.count > 1, !project.isRunning {
                                Button("删除", role: .destructive) {
                                    viewModel.deleteProject(project.id)
                                }
                            }
                        }
                }
            }
            .listStyle(.sidebar)

            if let selected = viewModel.selectedProject {
                VStack(alignment: .leading, spacing: 8) {
                    Text("草稿名称")
                        .font(.headline)
                    TextField("autoCut_产品名_日期", text: viewModel.binding(for: \.draftName, default: ""))
                        .textFieldStyle(.roundedBorder)
                }

                HStack {
                    Button("设置…") {
                        openSettings()
                    }
                    Spacer()
                    if selected.lastDraftFolder != nil {
                        Button("打开草稿") {
                            viewModel.openInJianying()
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(minWidth: 280, maxWidth: 320)
    }

    private var detail: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    videoPanel
                    statusBar
                    PipelineStepsView(
                        steps: viewModel.selectedProject?.pipelineSteps ?? [],
                        runFolder: viewModel.selectedProject?.runArtifactsFolder,
                        expandedStepID: viewModel.bindingOptional(for: \.expandedStepID),
                        alignmentSource: viewModel.selectedProject?.alignmentSource,
                        onRevealArtifact: { step in
                            viewModel.revealArtifact(for: step)
                        },
                        onOpenRunFolder: {
                            viewModel.openRunArtifactsFolder()
                        },
                        onOpenRunLog: {
                            viewModel.openRunLog()
                        }
                    )
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            detailActionBar
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
        }
    }

    private var detailActionBar: some View {
        HStack {
            Spacer()
            Button {
                viewModel.generateCutPlan()
            } label: {
                if viewModel.selectedProject?.isRunning == true {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.trailing, 4)
                }
                Text(viewModel.selectedProject?.isRunning == true ? "生成中…" : "生成剪映草稿")
            }
            .keyboardShortcut(.return, modifiers: [.command])
            .disabled(viewModel.selectedProject?.isRunning == true)
        }
    }

    private var videoPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("视频素材")
                .font(.headline)
            Text("拖入口播视频，FunASR Paraformer 转写后由大模型去掉重拍、重复与无效旁白。")
                .font(.caption)
                .foregroundStyle(.secondary)

            VideoDropZone { urls in
                viewModel.addVideos(from: urls)
            }
            .frame(height: 120)

            if viewModel.selectedProject?.videos.isEmpty != false {
                Text("拖入 .mov / .mp4 文件，或使用下方按钮添加")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            } else {
                List {
                    ForEach(viewModel.selectedProject?.videos.sorted { $0.sortOrder < $1.sortOrder } ?? []) { video in
                        HStack {
                            Text("\(video.sortOrder + 1).")
                                .foregroundStyle(.secondary)
                            Text(video.fileName)
                                .lineLimit(1)
                            Spacer()
                            Button(role: .destructive) {
                                viewModel.removeVideo(video)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    .onMove(perform: viewModel.moveVideo)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .frame(height: videoListHeight)
            }

            HStack {
                Button("添加视频…") {
                    pickVideos()
                }
                if (viewModel.selectedProject?.videos.count ?? 0) > 1 {
                    Text("可拖拽排序")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var videoListHeight: CGFloat {
        let count = viewModel.selectedProject?.videos.count ?? 0
        let rowHeight: CGFloat = 32
        let chrome: CGFloat = 12
        return min(max(160, CGFloat(count) * rowHeight + chrome), 320)
    }

    private var statusBar: some View {
        HStack {
            if let message = viewModel.selectedProject?.progressMessage, !message.isEmpty {
                Text(message)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(viewModel.selectedProject?.statusLabel ?? "就绪")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
    }

    private var errorAlertPresented: Binding<Bool> {
        Binding(
            get: { viewModel.selectedProject?.errorMessage != nil },
            set: { newValue in
                if !newValue {
                    viewModel.dismissError()
                }
            }
        )
    }

    private func pickVideos() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie, .avi]
        if panel.runModal() == .OK {
            viewModel.addVideos(from: panel.urls)
        }
    }
}

private struct DraftProjectRow: View {
    let project: DraftProject

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(project.draftName.isEmpty ? "未命名草稿" : project.draftName)
                    .lineLimit(1)
                    .font(.body)
                Text(project.statusLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if project.isRunning {
                ProgressView()
                    .controlSize(.small)
            } else if project.stage == .completed, project.lastDraftFolder != nil {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else if project.stage == .failed {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
            }
        }
        .padding(.vertical, 2)
    }
}

struct VideoDropZone: View {
    let onDrop: ([URL]) -> Void

    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6]))
            .foregroundStyle(.secondary.opacity(0.5))
            .overlay {
                VStack(spacing: 8) {
                    Image(systemName: "film.stack")
                        .font(.title2)
                    Text("拖入视频文件")
                        .font(.subheadline)
                }
                .foregroundStyle(.secondary)
            }
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                handleDrop(providers)
                return true
            }
    }

    private func handleDrop(_ providers: [NSItemProvider]) {
        var urls: [URL] = []
        let group = DispatchGroup()
        for provider in providers {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    urls.append(url)
                } else if let url = item as? URL {
                    urls.append(url)
                }
            }
        }
        group.notify(queue: .main) {
            onDrop(urls)
        }
    }
}

#if DEBUG
struct MainView_Previews: PreviewProvider {
    static var previews: some View {
        let store = SettingsStore()
        return MainView(settingsStore: store)
            .environmentObject(store)
    }
}
#endif
