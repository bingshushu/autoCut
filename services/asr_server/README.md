# AutoCut ASR Sidecar

本地 FastAPI 服务（默认 `127.0.0.1:9849`），为 AutoCut 提供带时间戳的语音转写。

## 引擎

通过环境变量 `AUTOCUT_ASR_ENGINE` 选择：

| 值 | 说明 |
|---|---|
| `paraformer`（默认） | 本地 FunASR Paraformer-zh |
| `ifasr_standard` | 讯飞[录音文件转写标准版](https://www.xfyun.cn/doc/asr/ifasr_new/API.html) |
| `ifasr_llm` | 讯飞[录音文件转写大模型](https://www.xfyun.cn/doc/spark/asr_llm/Ifasr_llm.html) |

别名：`xfyun_standard`、`xfyun_llm`、`ifasr_new`。

## 启动

```bash
./scripts/services.sh setup
./scripts/services.sh start
```

## 讯飞标准版凭证

```bash
export AUTOCUT_ASR_ENGINE=ifasr_standard
export XFYUN_APP_ID=你的appId
export XFYUN_SECRET_KEY=你的secretKey
./scripts/services.sh restart
```

可选：

- `XFYUN_IFASR_STANDARD_BASE_URL`（默认 `https://raasr.xfyun.cn`）
- `XFYUN_IFASR_POLL_INTERVAL`（秒，默认 3）
- `XFYUN_IFASR_POLL_TIMEOUT`（秒，默认 3600）

## 讯飞大模型版凭证

```bash
export AUTOCUT_ASR_ENGINE=ifasr_llm
export XFYUN_APP_ID=你的appId
export XFYUN_ACCESS_KEY_ID=你的accessKeyId
export XFYUN_ACCESS_KEY_SECRET=你的accessKeySecret
./scripts/services.sh restart
```

可选：

- `XFYUN_IFASR_LLM_BASE_URL`（默认 `https://office-api-ist-dx.iflyaisol.com`）
- `XFYUN_IFASR_LLM_LANGUAGE`（默认按请求语言映射为 `autodialect`；可设为 `autominor` 等）

## API

- `GET /health` — 返回 `engine`、`model`、`ready`
- `POST /transcribe` — `{ "audioPath", "videoFile", "language" }`

响应字段与 Paraformer 一致：`segments`、`fullText`、`engine`；云端模式额外含 `xfyunRaw`（订单信息）。

## 测试

```bash
cd services/asr_server
.venv/bin/python -m unittest discover -s tests -v
```
