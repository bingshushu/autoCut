import AutoCutCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @State private var paraformerStatusMessage: String?
    @State private var alignStatusMessage: String?

    var body: some View {
        Form {
            Section("DeepSeek") {
                SecureField("API Key", text: $settingsStore.apiKey)
                TextField("Base URL", text: $settingsStore.settings.deepSeekBaseURL)
                Picker("模型", selection: $settingsStore.settings.deepSeekModel) {
                    ForEach(AppSettings.deepSeekModels, id: \.self) { model in
                        Text(deepSeekModelLabel(model)).tag(model)
                    }
                }
                Text("官方文档：https://api-docs.deepseek.com/zh-cn/")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("base_url 填 https://api.deepseek.com，实际请求 POST /chat/completions（非 /v1）。JSON 编排默认 deepseek-v4-flash 非思考模式。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("实际请求：\(settingsStore.settings.deepSeekChatCompletionsURL()?.absoluteString ?? "无效地址")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Section("剪映") {
                TextField("草稿输出目录", text: $settingsStore.settings.jianyingDraftPath)
                Button("打开草稿根目录") {
                    let url = URL(fileURLWithPath: settingsStore.settings.jianyingDraftPath, isDirectory: true)
                    NSWorkspace.shared.open(url)
                }
                Text("生成的新草稿会写入此目录。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("ASR 转写") {
                TextField("Paraformer 服务地址", text: $settingsStore.settings.paraformerServiceURL)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Button("检测 Paraformer") {
                        Task { await checkParaformerService() }
                    }
                    if let paraformerStatusMessage {
                        Text(paraformerStatusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Text("FunASR Paraformer-zh（9849）。首次使用：./scripts/services.sh")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("时间戳对齐") {
                Picker("对齐模式", selection: $settingsStore.settings.forcedAlignMode) {
                    ForEach(ForcedAlignMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                TextField("对齐服务地址", text: $settingsStore.settings.forcedAlignServiceURL)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Button("检测对齐服务") {
                        Task { await checkAlignService() }
                    }
                    if let alignStatusMessage {
                        Text(alignStatusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Text("Paraformer 转写后，9848 对齐服务用 fa-zh 精修时间戳。首次使用请运行 ./scripts/services.sh")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .frame(width: 560)
    }

    private func checkParaformerService() async {
        do {
            let client = try AsrServiceClient(baseURLString: settingsStore.settings.paraformerServiceURL)
            let health = try await client.health()
            if health.ready {
                paraformerStatusMessage = "已连接 · \(health.model)"
            } else {
                paraformerStatusMessage = "已连接但未就绪 · \(health.status)"
            }
        } catch {
            paraformerStatusMessage = "不可用：\(error.localizedDescription)"
        }
    }

    private func checkAlignService() async {
        do {
            let client = try ForcedAlignClient(baseURLString: settingsStore.settings.forcedAlignServiceURL)
            let health = try await client.health()
            if health.ready {
                alignStatusMessage = "已连接 · \(health.backends.joined(separator: ", "))"
            } else {
                alignStatusMessage = "未就绪 · \(health.status)"
            }
        } catch {
            alignStatusMessage = "不可用：\(error.localizedDescription)"
        }
    }

    private func deepSeekModelLabel(_ model: String) -> String {
        switch model {
        case "deepseek-v4-flash": return "deepseek-v4-flash（推荐）"
        case "deepseek-v4-pro": return "deepseek-v4-pro"
        case "deepseek-chat": return "deepseek-chat（2026/07 弃用）"
        case "deepseek-reasoner": return "deepseek-reasoner（思考模式，2026/07 弃用）"
        default: return model
        }
    }
}

#if DEBUG
struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
            .environmentObject(SettingsStore())
    }
}
#endif
