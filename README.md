# autoCut

macOS 原生应用：输入口播脚本 + 拖入视频，自动转写、对齐并生成剪映 Pro 草稿。

## 功能

- 粘贴口播脚本，或从 `短视频带货脚本.md` 按日期/产品导入
- 拖入视频素材（支持单条长视频含重拍 / 多条独立片段）
- WhisperKit 本地语音转写（带时间戳）
- DeepSeek API 智能对齐脚本与口播，识别口误/重拍
- 预览剪辑方案，确认后写入剪映草稿目录
- 在剪映 Pro 中打开继续微调与导出

## 环境要求

- macOS 14+
- Apple Silicon（推荐）
- Xcode 16+ 或 Swift 6.2 工具链
- 剪映 Pro（用于打开/导出草稿）
- DeepSeek API Key

## 快速开始

### 1. 构建并运行（开发）

**Xcode（推荐）**

```bash
open AutoCut.xcodeproj    # Scheme: AutoCut → Run
```

`AutoCut.xcodeproj` 使用 Xcode 16 的**文件夹同步**（`PBXFileSystemSynchronizedRootGroup`），直接跟踪 `AutoCut/Sources/AutoCut/` 目录——**新增/移动 Swift 文件会自动参与编译**，无需改工程配置。核心库 `AutoCutCore` 仍由同目录下的 `Package.swift` 自动扫源。

> 请打开 **`AutoCut.xcodeproj`**，不要对 `Package.swift` 点 Run（SPM 可执行目标是裸二进制，缺 App Bundle，SwiftUI 会报 bundle identifier 错误）。

**命令行**

```bash
cd /Users/sen/Documents/project/autoCut
swift build
swift run AutoCut
```

### 2. 打包可安装 .app

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open dist/AutoCut.app
```

### 3. 使用流程

1. 首次启动 → **AutoCut → Settings** 填入 DeepSeek API Key
2. 确认剪映草稿目录（默认 `~/Movies/JianyingPro/User Data/Projects/com.lveditor.draft`）
3. 粘贴**参考脚本**（提供顺序/主题/卖点即可，不要求与口播字面一致），或从 Markdown 导入
4. 拖入视频文件
5. 点击 **生成剪辑方案** → 预览（口播内容来自 ASR）→ **确认并生成剪映草稿**
6. 点击 **打开草稿目录**，在剪映 Pro 中打开对应项目

## 项目结构

```
autoCut/
├── Package.swift              # SwiftPM：AutoCutCore 自动扫源 + 命令行 AutoCut
├── AutoCut.xcodeproj          # Xcode App 工程（文件夹同步，Swift 源文件自动纳入）
├── AutoCutCore/               # 核心逻辑（脚本解析、对齐、草稿写入）
├── AutoCut/                   # SwiftUI macOS 应用
│   ├── Info.plist             # App Bundle 标识
│   ├── Sources/AutoCut/
│   └── Resources/draft_template.json
├── scripts/build-app.sh       # 打包 dist/AutoCut.app
└── 短视频带货脚本.md           # 脚本文档库
```

## 配置说明

| 设置项 | 默认值 | 说明 |
|--------|--------|------|
| 剪映草稿路径 | `~/Movies/JianyingPro/.../com.lveditor.draft` | 生成草稿的位置 |
| Whisper 模型 | `openai_whisper-tiny` | 体积小、下载快；可在设置中换 `large-v3` |
| 句间间隙 | 250ms | 时间线中句子之间的留白 |

## 测试

```bash
swift test
```

## 技术栈

- SwiftUI + AppKit
- [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift) 本地 ASR
- DeepSeek Chat API 口播对齐
- 剪映 PC 版 `draft_info.json` 格式
