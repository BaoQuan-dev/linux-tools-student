#!/bin/bash
# analyzer.sh - 日志分析引擎
# tail -f实时看、分类统计、打包归档

source "$(dirname "$0")/common.sh"

LOG_RETENTION_DAYS=$(read_config "LOG_RETENTION_DAYS" "30")
LOG_FILES=$(read_config "LOG_FILES_TO_SCAN" "/var/log/syslog /var/log/auth.log")

# 追踪用的临时文件
TRACK_OUT="${LOG_DIR}/track_output.log"

# ============================================
# 实时追踪
# ============================================

aly_tail_realtime() {
    local f="${1:-/var/log/syslog}"
    local kw="${2:-}"

    [[ ! -f "$f" ]] && { log_msg "ERROR" "文件不存在: $f"; return 1; }

    print_subtitle "实时追踪: $f"
    echo "Ctrl+C 停"
    [[ -n "$kw" ]] && echo "过滤: $kw"
    echo ""

    trap 'echo ""; echo "已停止"; trap - SIGINT SIGTERM' SIGINT SIGTERM

    if [[ -n "$kw" ]]; then
        tail -f "$f" 2>/dev/null | grep --color=auto -E "$kw" | tee -a "$TRACK_OUT"
    else
        tail -f "$f" 2>/dev/null | tee -a "$TRACK_OUT"
    fi
}

# ============================================
# 按级别分类
# ============================================

aly_classify_by_level() {
    local f="${1:-/var/log/syslog}"
    [[ ! -f "$f" ]] && { log_msg "ERROR" "找不到: $f"; return 1; }

    print_subtitle "日志分类: $f"

    # 用grep -ci统计各级别
    local e w i d total
    e=$(grep -ciE '(error|failed|failure|critical|fatal|emerg|alert|crit)' "$f" 2>/dev/null || echo 0)
    w=$(grep -ciE '(warn|warning)' "$f" 2>/dev/null || echo 0)
    i=$(grep -ciE '(info|notice|success|started|starting|stopped)' "$f" 2>/dev/null || echo 0)
    d=$(grep -ciE '(debug|trace)' "$f" 2>/dev/null || echo 0)
    total=$(wc -l < "$f" 2>/dev/null || echo 1)

    echo ""
    printf "%-10s %-8s %s\n" "级别" "数量" "占比"
    print_separator "-" 60

    local ep=$((e * 100 / total))
    printf "${RED}%-10s %-8s " "ERROR" "$e"; draw_bar "$ep" 30

    local wp=$((w * 100 / total))
    printf "${YELLOW}%-10s %-8s " "WARN" "$w"; draw_bar "$wp" 30

    local ip=$((i * 100 / total))
    printf "${GREEN}%-10s %-8s " "INFO" "$i"; draw_bar "$ip" 30

    local dp=$((d * 100 / total))
    printf "${CYAN}%-10s %-8s " "DEBUG" "$d"; draw_bar "$dp" 30

    echo ""
    echo "总行数: $total"
    echo ""

    # 最近10条ERROR
    echo "最近的ERROR:"
    grep -iE '(error|failed|failure|critical|fatal)' "$f" 2>/dev/null | tail -10 | while read -r l; do
        echo -e "  ${RED}$l${NC}"
    done
}

# ============================================
# 字段提取
# ============================================

aly_extract_fields() {
    local f="${1:-/var/log/syslog}"
    [[ ! -f "$f" ]] && { log_msg "ERROR" "找不到: $f"; return 1; }

    print_subtitle "字段分析: $f"

    echo "样本 (前10行):"
    echo ""
    head -10 "$f"
    echo ""

    # 时间范围
    local ft lt
    ft=$(head -1 "$f" | awk '{print $1,$2,$3}')
    lt=$(tail -1 "$f" | awk '{print $1,$2,$3}')
    echo "时间范围: $ft ~ $lt"
    echo ""

    # 服务分布
    echo "服务/进程 Top 10:"
    awk '{
        for(i=1;i<=NF;i++){
            if($i ~ /^[a-zA-Z][a-zA-Z0-9_-]*\[[0-9]+\]:$/){gsub(/\[.*\]:$/,"",$i); cnt[$i]++; break}
            else if($i ~ /^[a-zA-Z][a-zA-Z0-9_-]*:$/){gsub(/:$/,"",$i); cnt[$i]++; break}
        }
    } END {for(s in cnt) print cnt[s], s}' "$f" 2>/dev/null | sort -rn | head -10 \
        | while read -r c s; do printf "  %-30s %s\n" "$s" "$c"; done
}

# ============================================
# 归档
# ============================================

aly_rotate_and_archive() {
    local dir="${1:-/var/log}"
    local days="${2:-$LOG_RETENTION_DAYS}"

    print_subtitle "日志归档"
    echo "从 ${dir} 找超过 ${days} 天的 .log*"
    echo ""

    mapfile -t flist < <(find "$dir" -type f -name "*.log*" -mtime "+${days}" 2>/dev/null | head -30)
    if [[ ${#flist[@]} -eq 0 ]]; then
        echo "没有要归档的"
        return
    fi

    echo "找到 ${#flist[@]} 个"
    confirm_action "开始打包?" "n" || { echo "取消"; return; }

    local an="log_$(get_date_str).tar.gz"
    local ap="${ARCHIVE_DIR}/${an}"

    printf '%s\n' "${flist[@]}" > "${LOG_DIR}/archive_list.tmp"
    if tar -czf "$ap" -T "${LOG_DIR}/archive_list.tmp" 2>/dev/null; then
        local as=$(stat -c '%s' "$ap" 2>/dev/null || echo 0)
        echo -e "${GREEN}打包完成: $ap ($(human_readable_size "$as"))${NC}"
        confirm_action "删原文件?" "n" && { for f in "${flist[@]}"; do rm -f "$f" 2>/dev/null; done; echo "原文件已删"; }
        log_msg "INFO" "归档完成: $ap"
    else
        echo -e "${RED}打包失败${NC}"
    fi
    rm -f "${LOG_DIR}/archive_list.tmp"
}

# ============================================
# 综合分析
# ============================================

aly_run_full_analysis() {
    print_title "日志综合分析报告"
    echo "时间: $(get_timestamp)"
    echo ""

    for lf in $LOG_FILES; do
        if [[ -f "$lf" ]]; then
            aly_classify_by_level "$lf"
            echo ""
        else
            echo -e "${YELLOW}跳过不存在的: $lf${NC}"
        fi
    done

    # 7天趋势
    print_subtitle "近7天错误趋势"
    if [[ -f /var/log/syslog ]]; then
        for i in {6..0}; do
            local d
            d=$(date -d "$i days ago" '+%b %e' 2>/dev/null || date -d "$i days ago" '+%m月 %d')
            if [[ -n "$d" ]]; then
                local dc ec
                dc=$(grep -c "$d" /var/log/syslog 2>/dev/null | tr -d '\n' || echo 0)
                ec=$(grep "$d" /var/log/syslog 2>/dev/null | grep -ciE '(error|failed|failure)' 2>/dev/null | tr -d '\n' || echo 0)
                printf "  %s: 总%s  错误%s\n" "$d" "${dc:-0}" "${ec:-0}"
            fi
        done
    else
        echo "  syslog不可用"
    fi
    log_msg "INFO" "日志综合分析完成"
}

# ============================================
# 菜单
# ============================================

aly_run_menu() {
    while true; do
        clear
        print_title "日志分析引擎"
        echo "  1) 实时追踪"
        echo "  2) 分类统计"
        echo "  3) 字段提取"
        echo "  4) 打包归档"
        echo "  5) 一键分析"
        echo "  0) 返回"
        echo ""
        read -r -p "选 [0-5]: " c

        case "$c" in
            1) read -r -p "日志路径 [/var/log/syslog]: " p; p="${p:-/var/log/syslog}"; read -r -p "关键字: " k; aly_tail_realtime "$p" "$k" ;;
            2) read -r -p "日志路径 [/var/log/syslog]: " p; p="${p:-/var/log/syslog}"; aly_classify_by_level "$p"; read -r -p "回车继续..." _ ;;
            3) read -r -p "日志路径 [/var/log/syslog]: " p; p="${p:-/var/log/syslog}"; aly_extract_fields "$p"; read -r -p "回车继续..." _ ;;
            4) read -r -p "目录 [/var/log]: " d; d="${d:-/var/log}"; read -r -p "天数 [${LOG_RETENTION_DAYS}]: " dy; dy="${dy:-$LOG_RETENTION_DAYS}"; aly_rotate_and_archive "$d" "$dy"; read -r -p "回车继续..." _ ;;
            5) aly_run_full_analysis; read -r -p "回车继续..." _ ;;
            0) return ;;
        esac
    done
}

# 入口
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    case "${1:-menu}" in
        menu)     aly_run_menu ;;
        tail)     aly_tail_realtime "${2:-/var/log/syslog}" "${3:-}" ;;
        classify) aly_classify_by_level "${2:-/var/log/syslog}" ;;
        extract)  aly_extract_fields "${2:-/var/log/syslog}" ;;
        archive)  aly_rotate_and_archive "${2:-/var/log}" "${3:-$LOG_RETENTION_DAYS}" ;;
        full)     aly_run_full_analysis ;;
        *) echo "用法: $0 {menu|tail [f] [kw]|classify [f]|extract [f]|archive [d] [days]|full}" ;;
    esac
fi
