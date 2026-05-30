import AutoCutCore
import SwiftUI

struct PipelineStepsView: View {
    let steps: [PipelineStepReport]
    let runFolder: URL?
    @Binding var expandedStepID: PipelineStepID?
    let alignmentSource: AlignmentSource?
    let onRevealArtifact: (PipelineStepReport) -> Void
    let onOpenRunFolder: () -> Void
    let onOpenRunLog: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("生成过程")
                    .font(.headline)
                if let alignmentSource {
                    Text(alignmentSource.displayName)
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(alignmentSource == .deepSeek ? Color.green.opacity(0.15) : Color.orange.opacity(0.15))
                        .clipShape(Capsule())
                }
                Spacer()
                if runFolder != nil {
                    Button("打开 run.log") {
                        onOpenRunLog()
                    }
                    .controlSize(.small)
                    Button("打开产物目录") {
                        onOpenRunFolder()
                    }
                    .controlSize(.small)
                }
            }

            if steps.allSatisfy({ $0.status == .pending }) {
                Text("点击「生成剪辑方案」后，这里会逐步展示每个步骤、进度条和实时日志。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(steps) { step in
                        stepRow(step)
                        if step.id != steps.last?.id {
                            Divider()
                                .padding(.leading, 28)
                        }
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.secondary.opacity(0.2))
                )
            }
        }
        .onChange(of: steps.map(\.status)) { _, _ in
            if expandedStepID == nil, let running = steps.first(where: { $0.status == .running }) {
                expandedStepID = running.id
            }
        }
    }

    @ViewBuilder
    private func stepRow(_ step: PipelineStepReport) -> some View {
        let isExpanded = expandedStepID == step.id

        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    expandedStepID = isExpanded ? nil : step.id
                }
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    statusIcon(for: step)
                        .frame(width: 18, height: 18)
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(step.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        if !step.summary.isEmpty {
                            Text(step.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        if step.status == .running, let progress = step.progress {
                            ProgressView(value: progress)
                                .progressViewStyle(.linear)
                            Text("\(Int(progress * 100))%")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        } else if step.status == .running {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }

                    Spacer()

                    if step.artifactFileName != nil {
                        Image(systemName: "doc.text")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    if !step.substeps.isEmpty {
                        expandedSection(title: "实时日志") {
                            logScrollView(step.substeps)
                        }
                    } else if step.status == .running {
                        Text(step.summary.isEmpty ? "进行中…" : step.summary)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let detail = step.detail, !detail.isEmpty, shouldShowDetailBlock(step) {
                        expandedSection(title: step.substeps.isEmpty ? nil : "详情") {
                            detailScrollView(detail)
                        }
                    }

                    if let fileName = step.artifactFileName {
                        HStack {
                            Text(fileName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("在 Finder 中显示") {
                                onRevealArtifact(step)
                            }
                            .controlSize(.small)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
        }
    }

    @ViewBuilder
    private func statusIcon(for step: PipelineStepReport) -> some View {
        switch step.status {
        case .pending:
            Image(systemName: "circle")
                .foregroundStyle(.tertiary)
        case .running:
            EmptyView()
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .skipped:
            Image(systemName: "minus.circle.fill")
                .foregroundStyle(.orange)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
        }
    }

    private func formatLog(_ sub: PipelineSubstep) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return "[\(formatter.string(from: sub.timestamp))] \(sub.message)"
    }

    @ViewBuilder
    private func expandedSection(title: String?, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let title {
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            content()
        }
    }

    private func logScrollView(_ substeps: [PipelineSubstep]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(substeps) { sub in
                    Text(formatLog(sub))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxHeight: expandedContentMaxHeight(for: substeps.count, isLog: true))
        .padding(8)
        .background(Color.black.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func detailScrollView(_ detail: String) -> some View {
        ScrollView {
            Text(detail)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: expandedContentMaxHeight(for: detail.components(separatedBy: "\n").count, isLog: false))
        .padding(8)
        .background(Color.black.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func expandedContentMaxHeight(for lineCount: Int, isLog: Bool) -> CGFloat {
        let base: CGFloat = isLog ? 160 : 220
        let perLine: CGFloat = isLog ? 14 : 16
        let cap: CGFloat = isLog ? 360 : 480
        return min(cap, base + CGFloat(max(0, lineCount - 4)) * perLine)
    }

    /// 若 detail 与 substeps 末尾内容重复，则不再单独展示详情块。
    private func shouldShowDetailBlock(_ step: PipelineStepReport) -> Bool {
        guard let detail = step.detail, !detail.isEmpty else { return false }
        guard !step.substeps.isEmpty else { return true }
        let lastSubstepMessage = step.substeps.last?.message ?? ""
        if detail == lastSubstepMessage { return false }
        let joinedSubsteps = step.substeps.suffix(15).map { formatLog($0) }.joined(separator: "\n")
        return detail != joinedSubsteps
    }
}

#if DEBUG
struct PipelineStepsView_Previews: PreviewProvider {
    static var previews: some View {
        PipelineStepsView(
            steps: [
                PipelineStepReport(
                    id: .transcribe,
                    status: .running,
                    summary: "Paraformer 转写 42%",
                    progress: 0.42,
                    substeps: [
                        PipelineSubstep(message: "正在从 HuggingFace 下载"),
                        PipelineSubstep(message: "下载 42% (120/280)"),
                    ]
                ),
            ],
            runFolder: nil,
            expandedStepID: .constant(.transcribe),
            alignmentSource: nil,
            onRevealArtifact: { _ in },
            onOpenRunFolder: {},
            onOpenRunLog: {}
        )
        .padding()
        .frame(width: 520)
    }
}
#endif
