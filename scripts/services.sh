#!/usr/bin/env bash
# AutoCut sidecar services: Paraformer ASR (9849) + fa-zh align (9848)
#
# Usage:
#   ./scripts/services.sh            # setup (if needed) + start both
#   ./scripts/services.sh setup      # install Python venv + dependencies
#   ./scripts/services.sh start      # start both services in background
#   ./scripts/services.sh stop       # stop both services
#   ./scripts/services.sh restart    # stop then start
#   ./scripts/services.sh status     # show port + health

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ASR_VENV="$ROOT/services/asr_server/.venv"
ALIGN_VENV="$ROOT/services/align_server/.venv"
ASR_DIR="$ROOT/services/asr_server"
ALIGN_DIR="$ROOT/services/align_server"
ASR_REQ="$ASR_DIR/requirements.txt"
ALIGN_REQ="$ALIGN_DIR/requirements.txt"
ASR_CACHE="$ASR_DIR/.cache"
ALIGN_CACHE="$ALIGN_DIR/.cache"
LOG_DIR="$ROOT/services/.logs"
ASR_PORT="${AUTOCUT_ASR_PORT:-9849}"
ALIGN_PORT="${AUTOCUT_ALIGN_PORT:-9848}"

resolve_python() {
  local preferred=""
  local fallback=""
  for cmd in python3.12 python3.11 python3.10 python3; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      continue
    fi
    if "$cmd" - <<'PY'
import sys
raise SystemExit(0 if sys.version_info >= (3, 10) else 1)
PY
    then
      preferred="$cmd"
      break
    fi
    if [[ -z "$fallback" ]]; then
      fallback="$cmd"
    fi
  done

  if [[ -n "$preferred" ]]; then
    echo "$preferred"
    return 0
  fi
  if [[ -n "$fallback" ]]; then
    echo "$fallback"
    return 0
  fi
  return 1
}

require_ffmpeg() {
  if ! command -v ffmpeg >/dev/null 2>&1; then
    echo "需要 ffmpeg（brew install ffmpeg）" >&2
    exit 1
  fi
}

port_pid() {
  local port="$1"
  if command -v lsof >/dev/null 2>&1; then
    lsof -t -iTCP:"$port" -sTCP:LISTEN 2>/dev/null || true
  fi
}

port_in_use() {
  [[ -n "$(port_pid "$1")" ]]
}

venv_ready() {
  [[ -f "$1/bin/activate" && -x "$1/bin/python" ]]
}

venv_deps_ready() {
  "$1/bin/python" -c "import fastapi" >/dev/null 2>&1
}

setup_venv() {
  local name="$1"
  local venv="$2"
  local req="$3"

  if [[ -d "$venv" ]] && venv_ready "$venv" && venv_deps_ready "$venv"; then
    echo "[$name] venv 已存在：$venv"
    return 0
  fi
  if [[ -d "$venv" ]] && venv_ready "$venv"; then
    echo "[$name] venv 存在但依赖未装全，补装 pip 依赖..."
    set +u
    # shellcheck source=/dev/null
    source "$venv/bin/activate"
    set -u
    python -m pip install --upgrade pip
    python -m pip install -r "$req"
    set +u
    deactivate
    set -u
    echo "[$name] 依赖已安装：$venv"
    return 0
  fi
  if [[ -d "$venv" ]]; then
    echo "[$name] venv 不完整，重新创建：$venv"
    rm -rf "$venv"
  fi

  local python
  if ! python="$(resolve_python)"; then
    echo "未找到 python3" >&2
    exit 1
  fi

  local py_version
  py_version="$("$python" -c 'import sys; print("%d.%d" % sys.version_info[:2])')"
  echo "[$name] 使用 $("$python" --version) 创建 venv..."
  if [[ "${py_version%%.*}" -lt 3 || "${py_version#*.}" -lt 10 ]]; then
    echo "[$name] 警告：Python $py_version 低于推荐版本 3.10，建议 brew install python@3.12" >&2
  fi

  "$python" -m venv "$venv"
  set +u
  # shellcheck source=/dev/null
  source "$venv/bin/activate"
  set -u
  python -m pip install --upgrade pip
  python -m pip install -r "$req"
  set +u
  deactivate
  set -u
  echo "[$name] 依赖已安装：$venv"
}

cmd_setup() {
  require_ffmpeg
  setup_venv "ASR" "$ASR_VENV" "$ASR_REQ"
  setup_venv "Align" "$ALIGN_VENV" "$ALIGN_REQ"
  echo
  echo "安装完成。启动服务：./scripts/services.sh start"
}

start_asr() {
  if ! venv_ready "$ASR_VENV" || ! venv_deps_ready "$ASR_VENV"; then
    echo "[ASR] 未找到有效 venv，请先运行：./scripts/services.sh setup" >&2
    exit 1
  fi
  if port_in_use "$ASR_PORT"; then
    echo "[ASR] 端口 $ASR_PORT 已在运行 (pid $(port_pid "$ASR_PORT"))"
    return 0
  fi

  mkdir -p "$ASR_CACHE/modelscope" "$LOG_DIR"
  set +u
  # shellcheck source=/dev/null
  source "$ASR_VENV/bin/activate"
  set -u
  cd "$ASR_DIR"
  export AUTOCUT_ASR_CACHE="$ASR_CACHE"
  export MODELSCOPE_CACHE="$ASR_CACHE/modelscope"
  export MODELSCOPE_HOME="$ASR_CACHE/modelscope"
  export AUTOCUT_ASR_PORT="$ASR_PORT"
  export AUTOCUT_ASR_PRELOAD="${AUTOCUT_ASR_PRELOAD:-1}"

  echo "[ASR] 启动 ASR 服务（${AUTOCUT_ASR_ENGINE:-paraformer}），端口 ${ASR_PORT}..."
  nohup python main.py >"$LOG_DIR/asr.log" 2>&1 &
  echo $! >"$LOG_DIR/asr.pid"
  set +u
  deactivate
  set -u
}

start_align() {
  if ! venv_ready "$ALIGN_VENV" || ! venv_deps_ready "$ALIGN_VENV"; then
    echo "[Align] 未找到有效 venv，请先运行：./scripts/services.sh setup" >&2
    exit 1
  fi
  if port_in_use "$ALIGN_PORT"; then
    echo "[Align] 端口 $ALIGN_PORT 已在运行 (pid $(port_pid "$ALIGN_PORT"))"
    return 0
  fi

  mkdir -p "$ALIGN_CACHE/modelscope" "$ALIGN_CACHE/huggingface/hub" "$LOG_DIR"
  set +u
  # shellcheck source=/dev/null
  source "$ALIGN_VENV/bin/activate"
  set -u
  cd "$ALIGN_DIR"
  export AUTOCUT_ALIGN_CACHE="$ALIGN_CACHE"
  export MODELSCOPE_CACHE="$ALIGN_CACHE/modelscope"
  export MODELSCOPE_HOME="$ALIGN_CACHE/modelscope"
  export HF_HOME="$ALIGN_CACHE/huggingface"
  export HUGGINGFACE_HUB_CACHE="$ALIGN_CACHE/huggingface/hub"
  export TRANSFORMERS_CACHE="$ALIGN_CACHE/huggingface/hub"
  export HF_HUB_DISABLE_TELEMETRY=1
  export HF_HUB_HTTP_MAX_RETRIES="${HF_HUB_HTTP_MAX_RETRIES:-2}"
  export HF_HUB_DOWNLOAD_TIMEOUT="${HF_HUB_DOWNLOAD_TIMEOUT:-30}"
  export HF_ENDPOINT="${AUTOCUT_HF_ENDPOINT:-${HF_ENDPOINT:-https://hf-mirror.com}}"
  export AUTOCUT_ALIGN_PRELOAD_BACKENDS="${AUTOCUT_ALIGN_PRELOAD_BACKENDS:-fa-zh,whisperx}"
  export AUTOCUT_ALIGN_PORT="$ALIGN_PORT"

  echo "[Align] 启动 fa-zh 对齐服务，端口 ${ALIGN_PORT}..."
  nohup python main.py >"$LOG_DIR/align.log" 2>&1 &
  echo $! >"$LOG_DIR/align.pid"
  set +u
  deactivate
  set -u
}

wait_for_health() {
  local url="$1"
  local label="$2"
  local attempts="${3:-60}"

  for ((i = 1; i <= attempts; i++)); do
    if curl -sf "$url" >/dev/null 2>&1; then
      echo "[$label] 健康检查通过"
      return 0
    fi
    sleep 1
  done
  echo "[$label] 健康检查超时：$url" >&2
  echo "[$label] 查看日志：$LOG_DIR" >&2
  return 1
}

cmd_start() {
  start_asr
  start_align
  echo
  wait_for_health "http://127.0.0.1:$ASR_PORT/health" "ASR" 120 || true
  wait_for_health "http://127.0.0.1:$ALIGN_PORT/health" "Align" 120 || true
  cmd_status
}

stop_port() {
  local port="$1"
  local label="$2"
  local pid
  pid="$(port_pid "$port")"
  if [[ -z "$pid" ]]; then
    echo "[$label] 端口 $port 未运行"
    return 0
  fi
  echo "[$label] 停止 pid $pid (端口 ${port})..."
  kill "$pid" 2>/dev/null || true
  sleep 1
  if port_in_use "$port"; then
    kill -9 "$(port_pid "$port")" 2>/dev/null || true
  fi
}

cmd_stop() {
  stop_port "$ASR_PORT" "ASR"
  stop_port "$ALIGN_PORT" "Align"
  rm -f "$LOG_DIR/asr.pid" "$LOG_DIR/align.pid"
}

cmd_restart() {
  cmd_stop
  cmd_start
}

cmd_status() {
  echo "ASR   http://127.0.0.1:$ASR_PORT/health"
  if port_in_use "$ASR_PORT"; then
    curl -sf "http://127.0.0.1:$ASR_PORT/health" 2>/dev/null || echo "  (端口占用但 health 未响应)"
  else
    echo "  未运行"
  fi
  echo
  echo "Align http://127.0.0.1:$ALIGN_PORT/health"
  if port_in_use "$ALIGN_PORT"; then
    curl -sf "http://127.0.0.1:$ALIGN_PORT/health" 2>/dev/null || echo "  (端口占用但 health 未响应)"
  else
    echo "  未运行"
  fi
  echo
  echo "日志：$LOG_DIR/asr.log, $LOG_DIR/align.log"
}

cmd_up() {
  if ! venv_ready "$ASR_VENV" || ! venv_deps_ready "$ASR_VENV" \
    || ! venv_ready "$ALIGN_VENV" || ! venv_deps_ready "$ALIGN_VENV"; then
    cmd_setup
    echo
  fi
  cmd_start
}

usage() {
  cat <<EOF
用法：./scripts/services.sh [command]

  (default)   setup（若缺失）+ start
  setup       安装 ASR / Align 两个 venv
  start       后台启动 9849 + 9848
  stop        停止两个服务
  restart     重启（改代码后用这个）
  status      查看端口与健康状态

环境变量：AUTOCUT_ASR_PORT, AUTOCUT_ALIGN_PORT, AUTOCUT_HF_ENDPOINT
EOF
}

main() {
  local cmd="${1:-up}"
  case "$cmd" in
    setup) cmd_setup ;;
    start) cmd_start ;;
    stop) cmd_stop ;;
    restart) cmd_restart ;;
    status) cmd_status ;;
    up) cmd_up ;;
    -h|--help|help) usage ;;
    *)
      echo "未知命令：$cmd" >&2
      usage >&2
      exit 1
      ;;
  esac
}

main "${1:-up}"
