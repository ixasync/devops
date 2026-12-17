#!/bin/bash

# ================= 目录与基础配置 =================
BASE_DIR="$HOME/.vllmd"
VENV_DIR="$BASE_DIR/venv"
MODELS_DIR="$BASE_DIR/models"
LOG_DIR="$BASE_DIR/logs"
CONF_FILE="$BASE_DIR/models.conf"

# 首次运行自动初始化目录结构与默认配置文件
init_workspace() {
    mkdir -p "$MODELS_DIR" "$LOG_DIR"
    if [ ! -f "$CONF_FILE" ]; then
        cat << 'EOF' > "$CONF_FILE"
# 单模型独占模式下的默认参数
SINGLE_GPU_UTIL=0.82
SINGLE_MAX_LEN=12288

# 模型配置格式: 模型目录名 = 端口 | 显存比例 | 上下文长度 | 单提示词图片数 | 额外vllm参数
# 示例:
# Qwen2.5-7B-Instruct = 8005 | 0.45 | 8192 | 0 | --trust-remote-code
EOF
    fi
}

# 检查并自动创建虚拟环境、安装 vllm 与 modelscope
ensure_env() {
    if ! command -v uv >/dev/null 2>&1; then
        echo "❌ 未检测到 uv，请先执行安装: curl -LsSf https://astral.sh | sh"
        exit 1
    fi

    # 1. 创建独立虚拟环境
    if [ ! -f "$VENV_DIR/bin/python" ]; then
        echo "📦 正在 $VENV_DIR 创建 Python 虚拟环境..."
        uv venv "$VENV_DIR" --python 3.12 || { echo "❌ 创建虚拟环境失败"; exit 1; }
    fi

    # 2. 检查是否安装 vllm，未安装则自动安装
    if [ ! -f "$VENV_DIR/bin/vllm" ]; then
        echo "⬇️  未检测到 vllm，正在自动安装 vllm 与 modelscope（耗时较长，请耐心等待）..."
        uv pip install --python "$VENV_DIR/bin/python" -U vllm modelscope || {
            echo "❌ vllm 安装失败，请检查网络或 CUDA 驱动环境"
            exit 1
        }
        echo "✅ vllm 与 modelscope 安装完成！"
    fi
}

init_workspace

SINGLE_GPU_UTIL=$(grep -E "^SINGLE_GPU_UTIL=" "$CONF_FILE" 2>/dev/null | cut -d'=' -f2 | xargs)
SINGLE_MAX_LEN=$(grep -E "^SINGLE_MAX_LEN=" "$CONF_FILE" 2>/dev/null | cut -d'=' -f2 | xargs)
SINGLE_GPU_UTIL=${SINGLE_GPU_UTIL:-0.82}
SINGLE_MAX_LEN=${SINGLE_MAX_LEN:-12288}

# ================= 核心功能函数 =================

get_all_models() { find "$MODELS_DIR" -mindepth 1 -maxdepth 1 -type d -printf "%f\n" 2>/dev/null | sort; }

get_conf() {
    local line=$(grep -E "^[[:space:]]*$1[[:space:]]*=" "$CONF_FILE" 2>/dev/null | tail -n 1)
    [ -n "$line" ] && echo "${line#*=}" | cut -d'|' -f"$2" | xargs
}

get_port() {
    local p=$(get_conf "$1" 1)
    echo "${p:-8005}"
}

is_alive() { pgrep -f "$VENV_DIR/bin/vllm serve $MODELS_DIR/$1 " > /dev/null; }
is_ready() { [ "$(curl -s -o /dev/null -w "%{http_code}" --max-time 2 "http://localhost:$(get_port "$1")/health")" == "200" ]; }

running_count() {
    local c=0
    for m in $(get_all_models); do is_alive "$m" && ((c++)); done
    echo $c
}

# 使用 ModelScope 下载模型
download_model() {
    local repo_id=$1
    local local_name=$2
    if [ -z "$repo_id" ]; then
        echo "❌ 请指定 ModelScope 模型 ID，例如: $(basename "$0") pull Qwen/Qwen2.5-7B-Instruct"
        return 1
    fi

    ensure_env

    # 确保 modelscope cli 存在
    if [ ! -f "$VENV_DIR/bin/modelscope" ]; then
        echo "⬇️  正在安装 modelscope..."
        uv pip install --python "$VENV_DIR/bin/python" -U modelscope || return 1
    fi

    # 若未指定本地保存目录名，默认提取 repo_id 的最后一段
    local_name=${local_name:-${repo_id##*/}}
    local target_dir="$MODELS_DIR/$local_name"

    echo "📥 正在从 ModelScope 下载 [$repo_id] -> [$target_dir]..."
    "$VENV_DIR/bin/modelscope" download --model "$repo_id" --local_dir "$target_dir"

    if [ $? -eq 0 ]; then
        echo "✅ 模型 [$local_name] 下载完成！"
        # 若配置文件中尚无此模型，自动追加一条默认配置方便直接启动
        if ! grep -Eq "^[[:space:]]*$local_name[[:space:]]*=" "$CONF_FILE"; then
            echo "$local_name = 8005 | 0.45 | 8192 | 1 |" >> "$CONF_FILE"
            echo "📝 已在 $CONF_FILE 中自动生成默认配置，你可以随时修改端口与参数。"
        fi
    else
        echo "❌ 模型 [$repo_id] 下载失败，请检查模型 ID 或网络连接。"
        return 1
    fi
}

list_models() {
    printf "%-28s %-6s %-6s %-7s %-10s %s\n" "模型目录名" "端口" "显存" "上下文" "状态" "额外参数"
    echo "----------------------------------------------------------------------------"
    local models=$(get_all_models)
    if [ -z "$models" ]; then
        echo "（暂无本地模型，请使用 $(basename "$0") pull <ModelScope_ID> 下载）"
        return 0
    fi
    for m in $models; do
        local st="⚪ 未运行"
        is_ready "$m" && st="🟢 就绪" || { is_alive "$m" && st="🟡 加载中"; }
        printf "%-28s %-6s %-6s %-7s %-10s %s\n" \
            "$m" "$(get_port "$m")" "$(get_conf "$m" 2)" "$(get_conf "$m" 3)" "$st" "$(get_conf "$m" 5)"
    done
}

start_model() {
    ensure_env
    local m=$1 mode=${2:-single} port=$(get_port "$1") log="$LOG_DIR/$1.log"
    [ ! -d "$MODELS_DIR/$m" ] && echo "❌ 找不到模型目录: $MODELS_DIR/$m" && return 1
    is_ready "$m" && echo "⚠️  [$m] 已就绪 (:$port)" && return 0

    for other in $(get_all_models); do
        if [[ "$other" != "$m" && "$(get_port "$other")" == "$port" ]] && is_alive "$other"; then
            echo "❌ 启动中止：端口 $port 已被 [$other] 占用！"
            echo "👉 请先手动执行关闭命令：$(basename "$0") stop $other"
            echo "👉 然后再重新启动本模型：$(basename "$0") start $m"
            return 1
        fi
    done

    local gpu=$(get_conf "$m" 2); gpu=${gpu:-0.40}
    local len=$(get_conf "$m" 3); len=${len:-4096}
    local img=$(get_conf "$m" 4); img=${img:-1}
    local ext=$(get_conf "$m" 5)
    [ "$mode" == "single" ] && gpu=$SINGLE_GPU_UTIL && len=$SINGLE_MAX_LEN

    echo "🚀 启动 [$m] (端口:$port | 显存:$gpu | 上下文:$len)..."
    nohup "$VENV_DIR/bin/vllm" serve "$MODELS_DIR/$m" \
        --served-model-name "$m" --gpu-memory-utilization $gpu --max-model-len $len \
        --limit-mm-per-prompt "{\"image\": $img}" $ext --host 0.0.0.0 --port "$port" > "$log" 2>&1 &

    for i in {1..60}; do
        is_alive "$m" || { echo "❌ [$m] 启动失败，最后日志："; tail -n 10 "$log"; return 1; }
        is_ready "$m" && echo "✅ [$m] 就绪 -> http://localhost:$port/v1" && return 0
        sleep 3
    done
    echo "⚠️  [$m] 等待超时，查看日志: tail -f $log"
}

stop_model() {
    is_alive "$1" && pkill -f "$VENV_DIR/bin/vllm serve $MODELS_DIR/$1 " && echo "🛑 已停止 [$1]" || echo "ℹ️  [$1] 未运行"
}

# ================= 命令行入口 =================
ACTION=${1:-status}
TARGET=${2:-all}
EXTRA=$3

case "$ACTION" in
    -h|--help)
        echo "用法: $(basename "$0") <指令> [参数]"
        echo "指令列表:"
        echo "  init                 初始化 ~/.vllmd 目录并检查安装 vllm 与 modelscope"
        echo "  pull <repo_id> [名]  从 ModelScope 下载模型 (支持别名 download)"
        echo "  list                 查看所有已下载模型及配置"
        echo "  status               查看模型运行状态及显卡占用 (默认指令)"
        echo "  start [模型名|all]   启动指定模型或全部模型"
        echo "  stop [模型名|all]    停止指定模型或全部模型"
        echo "工作目录: $BASE_DIR"
        ;;
    init)
        ensure_env
        echo "✅ 环境初始化与依赖检查全部就绪 ($BASE_DIR)"
        ;;
    pull|download)
        download_model "$2" "$3"
        ;;
    list)
        list_models
        ;;
    status)
        list_models
        echo ""
        nvidia-smi --query-gpu=name,memory.used,memory.total --format=csv,noheader 2>/dev/null
        ;;
    start)
        if [ "$TARGET" == "all" ]; then
            for m in $(get_all_models); do start_model "$m" "dual"; done
        else
            [ "$(running_count)" -gt 0 ] && start_model "$TARGET" "dual" || start_model "$TARGET" "single"
        fi
        ;;
    stop)
        if [ "$TARGET" == "all" ]; then
            for m in $(get_all_models); do stop_model "$m"; done
        else
            stop_model "$TARGET"
        fi
        ;;
    *)
        echo "❌ 未知指令: $ACTION (输入 $(basename "$0") -h 查看帮助)"
        ;;
esac
