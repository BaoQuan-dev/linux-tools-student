#!/bin/bash
# common.sh - 运维工具箱公共函数库
# 各模块通过 source common.sh 引入

# 防重复加载（被多个脚本source时避免重复初始化）
if [[ -n "${COMMON_LOADED:-}" ]]; then
    return 0
fi
COMMON_LOADED=1

# ---------- 终端颜色 ----------
# ANSI转义序列，试了几个终端都能用
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
WHITE='\033[1;37m'
NC='\033[0m'
BOLD='\033[1m'
BG_RED='\033[41m'
BG_YELLOW='\033[43m'
BG_GREEN='\033[42m'

# ---------- 全局路径 ----------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_DIR="${SCRIPT_DIR}/logs"
ARCHIVE_DIR="${SCRIPT_DIR}/archive"
CONFIG_FILE="${SCRIPT_DIR}/toolkit.conf"

# 报告目录：配置文件里可以改 REPORT_OUTPUT_DIR
_read_report_dir() {
    local cfg_val
    cfg_val=$(grep -E '^REPORT_OUTPUT_DIR=' "$CONFIG_FILE" 2>/dev/null | tail -1 | cut -d'=' -f2- | sed 's/^[[:space:]]*//;s/[[:space:]]*$//;s/^"//;s/"$//')
    if [[ -n "$cfg_val" ]]; then
        # 绝对路径直接用，相对路径拼到脚本目录
        [[ "$cfg_val" == /* ]] && echo "$cfg_val" || echo "${SCRIPT_DIR}/${cfg_val#./}"
    else
        echo "${SCRIPT_DIR}/reports"
    fi
}
REPORT_DIR="$(_read_report_dir)"

mkdir -p "$LOG_DIR" "$REPORT_DIR" "$ARCHIVE_DIR"
LOG_FILE="${LOG_DIR}/toolkit_$(date +%Y%m%d).log"

# ---------- 日志 ----------
# level: INFO / WARN / ERROR / DEBUG
log_msg() {
    local level="$1"
    local msg="$2"
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S')"
    echo "[${ts}] [${level}] ${msg}" >> "$LOG_FILE"

    case "$level" in
        ERROR) echo -e "${RED}[${level}] ${msg}${NC}" >&2 ;;
        WARN)  echo -e "${YELLOW}[${level}] ${msg}${NC}" ;;
        INFO)  echo -e "${GREEN}[${level}] ${msg}${NC}" ;;
        DEBUG) [[ "${DEBUG_MODE}" == "1" ]] && echo -e "${CYAN}[${level}] ${msg}${NC}" ;;
        *)     echo "[${level}] ${msg}" ;;
    esac
}

# ---------- 辅助输出 ----------
print_separator() {
    local char="${1:-=}"
    local len="${2:-60}"
    printf "%${len}s\n" | tr ' ' "$char"
}

print_title() {
    local title="$1"
    echo ""
    print_separator "="
    echo -e "${BOLD}${CYAN}  $title${NC}"
    print_separator "="
    echo ""
}

print_subtitle() {
    local subtitle="$1"
    echo -e "${BOLD}${BLUE}>>> $subtitle${NC}"
    print_separator "-" 40
}

# ---------- 配置读取 ----------
read_config() {
    local key="$1"
    local default="$2"
    if [[ ! -f "$CONFIG_FILE" ]]; then
        echo "$default"
        return
    fi
    local value
    value=$(grep -E "^${key}=" "$CONFIG_FILE" 2>/dev/null | tail -1 | cut -d'=' -f2-)
    if [[ -z "$value" ]]; then
        echo "$default"
    else
        # 去空格、去引号
        value=$(echo "$value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//;s/^"//;s/"$//;s/^'"'"'//;s/'"'"'$//')
        echo "$value"
    fi
}

# ---------- ASCII进度条 ----------
draw_bar() {
    local percent=$1
    local width=${2:-40}
    local filled=$(( percent * width / 100 ))
    local empty=$(( width - filled ))
    [[ $filled -lt 0 ]] && filled=0
    [[ $filled -gt $width ]] && filled=$width

    local bar=""
    [[ $percent -ge 90 ]] && bar+="${RED}"
    [[ $percent -ge 75 && $percent -lt 90 ]] && bar+="${YELLOW}"
    [[ $percent -lt 75 ]] && bar+="${GREEN}"

    bar+="["
    local i
    for ((i=0; i<filled; i++)); do bar+="#"; done
    for ((i=0; i<empty; i++)); do bar+="."; done
    bar+="${NC}] ${percent}%"
    echo -e "$bar"
}

# ---------- 确认提示 ----------
confirm_action() {
    local prompt="${1:-确定要执行此操作吗?}"
    local default="${2:-n}"
    local hint="[y/N]"
    [[ "$default" == "y" ]] && hint="[Y/n]"

    echo -ne "${YELLOW}${prompt} ${hint} ${NC}"
    read -r answer
    [[ -z "$answer" ]] && answer="$default"

    case "$answer" in
        [Yy]|[Yy][Ee][Ss]|是|对) return 0 ;;
        *) return 1 ;;
    esac
}

# ---------- 权限检查 ----------
check_root() {
    if [[ $EUID -ne 0 ]]; then
        log_msg "WARN" "当前非root用户，部分功能可能受限"
        return 1
    fi
    return 0
}

# ---------- 命令检查 ----------
check_cmd() {
    local cmd="$1"
    if ! command -v "$cmd" &>/dev/null; then
        log_msg "ERROR" "缺少必要命令: $cmd"
        return 1
    fi
    return 0
}

# ---------- 字节转可读大小 ----------
human_readable_size() {
    local size=$1
    if [[ $size -ge 1073741824 ]]; then
        awk "BEGIN {printf \"%.2f GB\", $size/1073741824}"
    elif [[ $size -ge 1048576 ]]; then
        awk "BEGIN {printf \"%.2f MB\", $size/1048576}"
    elif [[ $size -ge 1024 ]]; then
        awk "BEGIN {printf \"%.2f KB\", $size/1024}"
    else
        echo "${size} B"
    fi
}

# ---------- 时间戳 ----------
get_timestamp() { date '+%Y-%m-%d %H:%M:%S'; }
get_date_str()  { date '+%Y%m%d'; }

# 启动日志
log_msg "INFO" "===== 运维工具箱启动 ====="
log_msg "INFO" "日志文件: $LOG_FILE"
