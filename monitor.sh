#!/bin/bash
# monitor.sh - 系统性能监控仪
# 从 /proc 文件系统读取CPU、内存、负载等数据
# 用法: bash monitor.sh [summary|loop|cpu|mem|proc|load]

source "$(dirname "$0")/common.sh"

# 读配置里的阈值
CPU_THRESHOLD=$(read_config "CPU_ALERT_THRESHOLD" "80")
MEM_THRESHOLD=$(read_config "MEM_ALERT_THRESHOLD" "80")
SWAP_THRESHOLD=$(read_config "SWAP_ALERT_THRESHOLD" "50")
LOAD_THRESHOLD=$(read_config "LOAD_ALERT_THRESHOLD" "4.0")

# 负载历史记录文件
LOAD_HISTORY="${LOG_DIR}/load_history.tmp"
MAX_HISTORY=30

# ============================================
# CPU 相关
# ============================================

# 获取CPU整体使用率
mon_get_cpu_usage() {
    # awk一次把total和idle都读出来，避免两次grep
    local t1 id1 t2 id2
    read -r t1 id1 < <(awk '/^cpu / {print $2+$3+$4+$5+$6+$7+$8+$9, $5+$6}' /proc/stat)
    sleep 0.3
    read -r t2 id2 < <(awk '/^cpu / {print $2+$3+$4+$5+$6+$7+$8+$9, $5+$6}' /proc/stat)

    local td=$((t2 - t1))
    local idd=$((id2 - id1))
    if [[ $td -gt 0 ]]; then
        echo $(( 100 * (td - idd) / td ))
    else
        echo 0
    fi
    # 调试用：echo "t1=$t1 id1=$id1 t2=$t2 id2=$id2" >> /tmp/cpu_debug.log
}

# 各核心使用率
mon_get_per_core_usage() {
    local cores
    cores=$(grep -c '^cpu[0-9]' /proc/stat)
    echo "CPU核心数: $cores"
    echo "各核心使用率:"

    # 一次awk出所有核心的第一次采样
    local sample1
    sample1=$(awk '/^cpu[0-9]+/ {printf "%s %s %s %s %s %s %s %s %s\n", $1,$2,$3,$4,$5,$6,$7,$8,$9}' /proc/stat)
    sleep 0.2

    while read -r cpu_name u n s id io irq si st; do
        [[ -n "$cpu_name" ]] || continue
        # 第二次采样
        local s2
        s2=$(awk "/^${cpu_name} / {print \$2,\$3,\$4,\$5,\$6,\$7,\$8,\$9}" /proc/stat)
        local u2 n2 s2_id id2 io2 irq2 si2 st2
        read -r u2 n2 s2_id id2 io2 irq2 si2 st2 <<< "$s2"

        local t1=$((u + n + s + id + io + irq + si + st))
        local t2=$((u2 + n2 + s2_id + id2 + io2 + irq2 + si2 + st2))
        local id_t1=$((id + io))
        local id_t2=$((id2 + io2))
        local td=$((t2 - t1))
        local idd=$((id_t2 - id_t1))

        if [[ $td -gt 0 ]]; then
            local usage=$((100 * (td - idd) / td))
            echo "  ${cpu_name}: $(draw_bar "$usage" 30)"
        fi
    done <<< "$sample1"
}

mon_get_cpu_model() {
    local m
    m=$(grep 'model name' /proc/cpuinfo | head -1 | cut -d':' -f2 | sed 's/^[[:space:]]*//')
    echo "CPU型号: ${m:-未知}"
}

# ============================================
# 负载
# ============================================

mon_get_loadavg() {
    if [[ -f /proc/loadavg ]]; then
        awk '{print $1, $2, $3}' /proc/loadavg
    else
        echo "0 0 0"
    fi
}

# 记录负载到历史文件，后面画图用
mon_record_load() {
    echo "$(date +%H:%M:%S) $1" >> "$LOAD_HISTORY"
    # 只保留最近N条
    tail -n $MAX_HISTORY "$LOAD_HISTORY" > "${LOAD_HISTORY}.tmp" 2>/dev/null
    mv "${LOAD_HISTORY}.tmp" "$LOAD_HISTORY" 2>/dev/null
}

# ============================================
# ASCII 负载趋势图
# ============================================

mon_draw_load_chart() {
    if [[ ! -f "$LOAD_HISTORY" ]] || [[ ! -s "$LOAD_HISTORY" ]]; then
        echo "暂无历史数据，等下次采样就有了"
        return
    fi

    echo ""
    print_subtitle "负载趋势图 (最近${MAX_HISTORY}次)"

    # 找最大值用于归一化
    local max_load=0
    while read -r _ v; do
        awk "BEGIN {if ($v > $max_load) exit 0; exit 1}" && max_load="$v"
    done < "$LOAD_HISTORY"
    [[ "$max_load" == "0" ]] && max_load="1.0"

    while read -r ts v; do
        local len
        len=$(awk "BEGIN {printf \"%d\", ($v / $max_load) * 50}")
        [[ $len -lt 0 ]] && len=0
        local bar=""
        for ((i=0; i<len; i++)); do bar+="█"; done

        local color="$GREEN"
        awk "BEGIN {if ($v > $LOAD_THRESHOLD) exit 0; exit 1}" && color="$RED"
        awk "BEGIN {if ($v > $LOAD_THRESHOLD * 0.7 && $v <= $LOAD_THRESHOLD) exit 0; exit 1}" && color="$YELLOW"

        printf "${color}%-8s │ %s %.2f${NC}\n" "$ts" "$bar" "$v"
    done < "$LOAD_HISTORY"

    echo ""
    printf "告警线: %.1f\n" "$LOAD_THRESHOLD"
}

# ============================================
# 内存
# ============================================

mon_get_mem_info() {
    print_subtitle "内存使用情况"

    local mt mf ma mb mc st sf
    mt=$(awk '/^MemTotal:/     {print $2}' /proc/meminfo)
    mf=$(awk '/^MemFree:/      {print $2}' /proc/meminfo)
    ma=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
    mb=$(awk '/^Buffers:/      {print $2}' /proc/meminfo)
    mc=$(awk '/^Cached:/       {print $2}' /proc/meminfo)
    st=$(awk '/^SwapTotal:/    {print $2}' /proc/meminfo)
    sf=$(awk '/^SwapFree:/     {print $2}' /proc/meminfo)

    local mem_used=$((mt - ma))
    local mem_pct=$((100 * mem_used / mt))

    echo "物理内存: 总计 $((mt / 1024))MB"
    echo "已用: $((mem_used / 1024))MB / 可用: $((ma / 1024))MB"
    echo -n "使用率: "; draw_bar "$mem_pct" 50
    [[ $mem_pct -ge $MEM_THRESHOLD ]] && echo -e "${RED}⚠ 内存超阈值(${MEM_THRESHOLD}%)${NC}"

    echo ""
    echo "buffer/cache: $(( (mb + mc) / 1024 ))MB"

    # swap
    if [[ $st -gt 0 ]]; then
        local su=$((st - sf))
        local sp=$((100 * su / st))
        echo ""
        echo "Swap: 总计 $((st / 1024))MB / 已用 $((su / 1024))MB"
        echo -n "Swap使用率: "; draw_bar "$sp" 40
        [[ $sp -ge $SWAP_THRESHOLD ]] && echo -e "${YELLOW}⚠ Swap偏高${NC}"
    else
        echo "Swap: 未配置"
    fi
}

# ============================================
# 进程排行
# ============================================

mon_get_top_processes() {
    local sort_by="${1:-cpu}"
    local count=5

    print_subtitle "资源消耗 Top ${count} 进程"

    if [[ "$sort_by" == "mem" ]]; then
        echo "按内存排序:"
        printf "%-8s %-6s %-6s %s\n" "PID" "CPU%" "MEM%" "COMMAND"
        print_separator "-" 50
        # --sort=-%mem 按内存降序
        ps aux --sort=-%mem 2>/dev/null | head -$((count + 1)) | tail -$count | awk '{printf "%-8s %-6s %-6s ", $2, $3, $4; for(i=11;i<=NF;i++) printf "%s ", $i; print ""}' | cut -c1-65
    else
        echo "按CPU排序:"
        printf "%-8s %-6s %-6s %s\n" "PID" "CPU%" "MEM%" "COMMAND"
        print_separator "-" 50
        ps aux --sort=-%cpu 2>/dev/null | head -$((count + 1)) | tail -$count | awk '{printf "%-8s %-6s %-6s ", $2, $3, $4; for(i=11;i<=NF;i++) printf "%s ", $i; print ""}' | cut -c1-65
    fi
}

# ============================================
# 综合面板
# ============================================

mon_show_summary() {
    print_title "系统性能监控面板"

    mon_get_cpu_model
    echo ""

    # CPU
    print_subtitle "CPU使用率"
    local cu
    cu=$(mon_get_cpu_usage)
    echo -n "整体CPU使用率: "; draw_bar "$cu" 50
    [[ $cu -ge $CPU_THRESHOLD ]] && echo -e "${RED}⚠ CPU超阈值(${CPU_THRESHOLD}%)${NC}"
    echo ""
    mon_get_per_core_usage
    echo ""

    # 负载
    print_subtitle "系统负载"
    local ld l1 l5 l15
    ld=$(mon_get_loadavg)
    read -r l1 l5 l15 <<< "$ld"
    echo "1min: ${l1}  |  5min: ${l5}  |  15min: ${l15}"
    mon_record_load "$l1"
    # 超阈值才提醒
    awk "BEGIN {if ($l1 > $LOAD_THRESHOLD) exit 0; exit 1}" && echo -e "${RED}⚠ 负载超阈值${NC}"
    mon_draw_load_chart
    echo ""

    # 内存
    mon_get_mem_info
    echo ""

    # top5
    mon_get_top_processes "cpu"
    echo ""
    mon_get_top_processes "mem"

    # uptime
    echo ""
    print_subtitle "系统运行时间"
    uptime
    echo ""
}

# ============================================
# 持续监控模式
# ============================================

mon_run_loop() {
    local interval="${1:-3}"
    local max_rounds="${2:-0}"

    echo -e "${GREEN}持续监控模式 (${interval}s刷新, Ctrl+C退出)${NC}"
    local cnt=0
    while true; do
        clear
        mon_show_summary
        cnt=$((cnt + 1))
        [[ $max_rounds -gt 0 && $cnt -ge $max_rounds ]] && break
        sleep "$interval"
    done
}

# 入口
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    case "${1:-summary}" in
        summary) mon_show_summary ;;
        loop)    mon_run_loop "${2:-3}" "${3:-0}" ;;
        cpu)     mon_get_cpu_usage ;;
        mem)     mon_get_mem_info ;;
        proc)    mon_get_top_processes "${2:-cpu}" ;;
        load)    mon_get_loadavg ;;
        *)
            echo "用法: $0 {summary|loop [秒] [次]|proc [cpu|mem]|cpu|mem|load}"
            ;;
    esac
fi
