import AutoCutCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @State private var asrStatusMessage: String?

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

            Section("ASR 转写（讯飞）") {
                Picker("引擎", selection: $settingsStore.settings.asrEngine) {
                    ForEach(AsrEngine.allCases, id: \.self) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }

                switch settingsStore.settings.asrEngine {
                case .ifasrStandard:
                    xfyunCommonFields
                    SecureField("Secret Key", text: $settingsStore.xfyunSecretKey)
                    Text("录音文件转写标准版：https://www.xfyun.cn/doc/asr/ifasr_new/API.html")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                case .ifasrLLM:
                    xfyunCommonFields
                    TextField("APIKey", text: $settingsStore.settings.xfyunAccessKeyId)
                        .textFieldStyle(.roundedBorder)
                    SecureField("APISecret", text: $settingsStore.xfyunAccessKeySecret)
                    Picker("language", selection: $settingsStore.settings.xfyunLlmLanguage) {
                        Text("autodialect（自动方言）").tag("autodialect")
                        Text("autominor（自动小语种）").tag("autominor")
                    }
                    Text("与控制台「Websocket服务接口认证信息」一致：APPID、APIKey、APISecret（三项须来自同一应用）。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("文档：https://www.xfyun.cn/doc/spark/asr_llm/Ifasr_llm.html")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                HStack {
                    Button("检测 ASR 配置") {
                        Task { await checkAsrConfiguration() }
                    }
                    if let asrStatusMessage {
                        Text(asrStatusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .frame(width: 580)
    }

    @ViewBuilder
    private var xfyunCommonFields: some View {
        TextField("APPID", text: $settingsStore.settings.xfyunAppId)
            .textFieldStyle(.roundedBorder)
    }

    private func checkAsrConfiguration() async {
        let credentials = settingsStore.settings.xfyunCredentials(
            secretKey: settingsStore.xfyunSecretKey,
            accessKeySecret: settingsStore.xfyunAccessKeySecret
        )
        if let error = XfyunIfasrClient.credentialError(
            for: settingsStore.settings.asrEngine,
            credentials: credentials
        ) {
            asrStatusMessage = error
        } else if let hint = XfyunAuth.llmCredentialHint(
            appId: credentials.appId,
            accessKeyId: credentials.accessKeyId,
            accessKeySecret: credentials.accessKeySecret
        ) {
            asrStatusMessage = hint
        } else {
            asrStatusMessage = "凭证格式正常 · \(settingsStore.settings.asrEngine.displayName)"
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
