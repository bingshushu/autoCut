# AutoCut 时间戳对齐服务

Whisper 转写文本后，用 **fa-zh** 或 **WhisperX** 做 forced alignment，精修 `startMs` / `endMs`。

## 前置

- Python **3.10+**（Xcode 自带 3.9 不可用；`brew install python@3.12`）
- ffmpeg：`brew install ffmpeg`

## 安装与启动

```bash
./scripts/services.sh          # 首次：安装依赖 + 启动 ASR(9849) + Align(9848)
./scripts/services.sh restart  # 改代码后重启
./scripts/services.sh status   # 查看健康状态
```

默认监听 `http://127.0.0.1:9848`（环境变量 `AUTOCUT_ALIGN_PORT`）。

模型会下载到 `services/align_server/.cache/`（避免使用无权限的 `~/.cache/modelscope`）。

### 网络（国内）

- **fa-zh** 走 ModelScope，一般可直接下载
- **WhisperX** 走 Hugging Face；启动脚本默认使用镜像 `https://hf-mirror.com`

若镜像仍失败，可先只启用 fa-zh：

```bash
export AUTOCUT_ALIGN_PRELOAD_BACKENDS=fa-zh
./scripts/services.sh restart
```

海外或已有代理时可改回官方源：

```bash
export AUTOCUT_HF_ENDPOINT=https://huggingface.co
./scripts/services.sh restart
```

若端口被占用：

```bash
./scripts/services.sh stop
```

## API

- `GET /health` — 双引擎就绪状态
- `POST /align` — `{ audioPath, videoFile, backend: "fa-zh"|"whisperx", segments: [...] }`

## 测试

```bash
python3 services/align_server/tests/test_segment_mapper.py
```
