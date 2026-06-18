#!/bin/bash
# main.sh - 运维工具箱主入口
# 菜单、调度、报告生成都在这

set -o pipefail

MAIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$MAIN_DIR" || exit 1

# 加载公共库
source "${MAIN_DIR}/common.sh"

# 模块脚本路径
MOD_MONITOR="${MAIN_DIR}/monitor.sh"
MOD_TRACKER="${MAIN_DIR}/tracker.sh"
MOD_SCANNER="${MAIN_DIR}/scanner.sh"
MOD_ANALYZER="${MAIN_DIR}/analyzer.sh"

# ============================================
# 环境检查
# ============================================

check_environment() {
    print_subtitle "运行环境检查"

    local all_ok=true

    # 检查操作系统
    echo -n "操作系统: "
    if [[ -f /etc/os-release ]]; then
        . /etc/os-release 2>/dev/null
        echo "$PRETTY_NAME"
    else
        uname -a
    fi

    # 检查Bash版本
    echo "Bash版本: ${BASH_VERSION}"

    # 检查必要命令
    local required_cmds=("awk" "sed" "grep" "ps" "df" "find" "tar" "stat" "who")
    local missing_cmds=()

    for cmd in "${required_cmds[@]}"; do
        if ! command -v "$cmd" &>/dev/null; then
            missing_cmds+=("$cmd")
            all_ok=false
        fi
    done

    # 检查可选的UI工具
    local has_dialog=false
    local has_whiptail=false

    if command -v dialog &>/dev/null; then
        has_dialog=true
        echo "dialog: ✓ (图形菜单可用)"
    elif command -v whiptail &>/dev/null; then
        has_whiptail=true
        echo "whiptail: ✓ (图形菜单可用)"
    else
        echo "dialog/whiptail: ✗ (将使用纯文本菜单)"
    fi

    # 检查必要目录
    echo -n "关键目录(/proc, /var/log): "
    if [[ -d /proc ]] && [[ -d /var/log ]]; then
        echo "✓"
    else
        echo "✗"
        all_ok=false
    fi

    if [[ ${#missing_cmds[@]} -gt 0 ]]; then
        echo ""
        echo -e "${RED}缺少必要命令: ${missing_cmds[*]}${NC}"
    fi

    if $all_ok; then
        echo -e "${GREEN}环境检查通过${NC}"
    else
        echo -e "${YELLOW}存在环境问题，部分功能可能受限${NC}"
    fi

    # 导出dialog可用性供后续使用
    export HAS_DIALOG="$has_dialog"
    export HAS_WHIPTAIL="$has_whiptail"

    return 0
}

# ============================================
# 菜单界面 (dialog优先，降级为文本菜单)
# ============================================

# 文本模式主菜单
show_text_menu() {
    local choice=""
    while true; do
        clear
        print_title "Linux系统运维工具箱"
        echo "  主机: $(hostname)"
        echo "  时间: $(get_timestamp)"
        echo ""
        print_separator "-"

        echo ""
        echo "  【监控类】"
        echo "  1) 系统性能监控    - CPU/内存/进程实时监控"
        echo "  2) 用户活动追踪    - 登录会话/安全审计/暴力破解检测"
        echo ""
        echo "  【分析类】"
        echo "  3) 文件系统扫描    - 磁盘空间/大文件/安全权限检查"
        echo "  4) 日志分析引擎    - 实时追踪/分类统计/日志归档"
        echo ""
        echo "  【系统类】"
        echo "  5) 一键综合巡检    - 执行全部检测并生成报告"
        echo "  6) HTML报告生成    - 生成日报/周报"
        echo "  7) 调度设置        - 定时任务/守护进程模式"
        echo ""
        echo "  【其他】"
        echo "  8) 运行环境检查"
        echo "  9) 查看运行日志"
        echo "  0) 退出工具箱"
        echo ""
        read -r -p "请选择操作 [0-9]: " choice

        case "$choice" in
            1) run_module "monitor" ;;
            2) run_module "tracker" ;;
            3) run_module "scanner" ;;
            4) run_module "analyzer" ;;
            5) run_full_inspection ;;
            6) report_menu ;;
            7) scheduler_menu ;;
            8) check_environment; echo ""; read -r -p "按回车继续..." ;;
            9) view_logs; echo ""; read -r -p "按回车继续..." ;;
            0) exit_toolkit ;;
            *) ;;
        esac
    done
}

# dialog模式主菜单
show_dialog_menu() {
    local dialog_cmd
    if command -v dialog &>/dev/null; then
        dialog_cmd="dialog"
    else
        dialog_cmd="whiptail"
    fi

    while true; do
        local choice
        choice=$("$dialog_cmd" --clear --title "Linux系统运维工具箱" \
            --menu "主机: $(hostname)  |  $(get_timestamp)\n请选择功能模块:" \
            20 65 10 \
            "1" "系统性能监控 - CPU/内存/进程" \
            "2" "用户活动追踪 - 登录/审计/安全" \
            "3" "文件系统扫描 - 磁盘/大文件/权限" \
            "4" "日志分析引擎 - 追踪/统计/归档" \
            "5" "一键综合巡检 - 全部检测+报告" \
            "6" "HTML报告生成 - 日报/周报" \
            "7" "调度设置 - 定时任务/守护进程" \
            "8" "运行环境检查" \
            "9" "查看运行日志" \
            "0" "退出工具箱" \
            3>&1 1>&2 2>&3)

        # 用户取消
        if [[ $? -ne 0 ]]; then
            exit_toolkit
        fi

        case "$choice" in
            1) run_module "monitor" ;;
            2) run_module "tracker" ;;
            3) run_module "scanner" ;;
            4) run_module "analyzer" ;;
            5) run_full_inspection ;;
            6) report_menu ;;
            7) scheduler_menu ;;
            8) check_environment; show_msg_box "环境检查" "环境检查完成，详见上方输出" ;;
            9) view_logs ;;
            0) exit_toolkit ;;
            *) ;;
        esac
    done
}

# dialog消息框
show_msg_box() {
    local title="$1"
    local msg="$2"
    if command -v dialog &>/dev/null; then
        dialog --title "$title" --msgbox "$msg" 10 50
    elif command -v whiptail &>/dev/null; then
        whiptail --title "$title" --msgbox "$msg" 10 50
    fi
}

# ============================================
# 模块调度
# ============================================

run_module() {
    local module="$1"

    case "$module" in
        monitor)
            clear
            print_title "模块一：系统性能监控仪"
            echo ""

            local mon_choice
            if [[ "${HAS_DIALOG}" == "true" ]] || [[ "${HAS_WHIPTAIL}" == "true" ]]; then
                local dcmd
                dcmd=$(command -v dialog 2>/dev/null || command -v whiptail)
                mon_choice=$("$dcmd" --clear --title "系统性能监控" \
                    --menu "选择监控模式:" 15 55 5 \
                    "1" "显示完整监控面板 (单次)" \
                    "2" "持续监控模式 (自动刷新)" \
                    "3" "仅CPU使用率" \
                    "4" "仅内存信息" \
                    "5" "进程Top排行" \
                    "0" "返回" \
                    3>&1 1>&2 2>&3)
                [[ $? -ne 0 ]] && return
            else
                echo "  1) 完整监控面板"
                echo "  2) 持续监控模式"
                echo "  3) 仅CPU使用率"
                echo "  4) 仅内存信息"
                echo "  5) 进程Top排行"
                echo "  0) 返回"
                echo ""
                read -r -p "请选择: " mon_choice
            fi

            case "$mon_choice" in
                1) bash "$MOD_MONITOR" summary; echo ""; read -r -p "按回车继续..." ;;
                2)
                    local interval
                    read -r -p "刷新间隔(秒)[3]: " interval
                    interval="${interval:-3}"
                    bash "$MOD_MONITOR" loop "$interval"
                    ;;
                3) bash "$MOD_MONITOR" cpu; echo ""; read -r -p "按回车继续..." ;;
                4) bash "$MOD_MONITOR" mem; echo ""; read -r -p "按回车继续..." ;;
                5)
                    local sort_by
                    read -r -p "排序方式 cpu/mem [cpu]: " sort_by
                    sort_by="${sort_by:-cpu}"
                    bash "$MOD_MONITOR" proc "$sort_by"
                    echo ""; read -r -p "按回车继续..."
                    ;;
                0) return ;;
            esac
            ;;

        tracker)
            bash "$MOD_TRACKER" full
            echo ""
            read -r -p "按回车继续..."
            ;;

        scanner)
            clear
            print_title "模块三：文件系统扫描仪"
            echo ""

            local scn_choice
            if [[ "${HAS_DIALOG}" == "true" ]] || [[ "${HAS_WHIPTAIL}" == "true" ]]; then
                local dcmd
                dcmd=$(command -v dialog 2>/dev/null || command -v whiptail)
                scn_choice=$("$dcmd" --clear --title "文件系统扫描" \
                    --menu "选择扫描模式:" 18 55 8 \
                    "1" "一键全面扫描" \
                    "2" "磁盘空间检查" \
                    "3" "大文件查找" \
                    "4" "旧文件查找" \
                    "5" "交互式文件清理" \
                    "6" "安全权限检查 (World Writable)" \
                    "7" "SUID/SGID检查" \
                    "0" "返回" \
                    3>&1 1>&2 2>&3)
                [[ $? -ne 0 ]] && return
            else
                echo "  1) 一键全面扫描"
                echo "  2) 磁盘空间检查"
                echo "  3) 大文件查找"
                echo "  4) 旧文件查找"
                echo "  5) 交互式文件清理"
                echo "  6) 安全权限检查"
                echo "  7) SUID/SGID检查"
                echo "  0) 返回"
                echo ""
                read -r -p "请选择: " scn_choice
            fi

            case "$scn_choice" in
                1) bash "$MOD_SCANNER" full ;;
                2) bash "$MOD_SCANNER" disk ;;
                3)
                    read -r -p "搜索路径 [/]: " spath
                    spath="${spath:-/}"
                    read -r -p "文件大小阈值 [100M]: " ssize
                    ssize="${ssize:-100M}"
                    bash "$MOD_SCANNER" large "$spath" "$ssize"
                    ;;
                4)
                    read -r -p "搜索路径 [/var/log]: " spath
                    spath="${spath:-/var/log}"
                    read -r -p "天数阈值 [30]: " sdays
                    sdays="${sdays:-30}"
                    bash "$MOD_SCANNER" old "$spath" "$sdays"
                    ;;
                5) bash "$MOD_SCANNER" cleanup ;;
                6) bash "$MOD_SCANNER" writable ;;
                7) bash "$MOD_SCANNER" suid ;;
                0) return ;;
            esac
            echo ""; read -r -p "按回车继续..."
            ;;

        analyzer)
            bash "$MOD_ANALYZER" menu
            ;;
    esac
}

# ============================================
# 一键综合巡检
# ============================================

run_full_inspection() {
    clear
    print_title "一键综合巡检"
    echo "开始时间: $(get_timestamp)"
    echo ""

    # 创建巡检日志
    local inspection_log="${LOG_DIR}/inspection_$(get_date_str).log"

    {
        echo "========================================"
        echo "  综合巡检报告"
        echo "  时间: $(get_timestamp)"
        echo "  主机: $(hostname)"
        echo "========================================"
        echo ""

        # 1. 系统概览
        echo ">>> 系统概览"
        echo "操作系统: $(cat /etc/os-release 2>/dev/null | grep PRETTY_NAME | cut -d'"' -f2 || uname -a)"
        echo "内核版本: $(uname -r)"
        echo "运行时间: $(uptime)"
        echo ""

        # 2. CPU和负载 (调用monitor模块函数)
        echo ">>> CPU与负载"
        source "$MOD_MONITOR"
        mon_get_cpu_model
        echo "CPU使用率: $(mon_get_cpu_usage)%"
        local load_data
        load_data=$(mon_get_loadavg)
        echo "系统负载 (1/5/15分钟): $load_data"
        echo ""

        # 3. 内存
        echo ">>> 内存"
        mon_get_mem_info
        echo ""

        # 4. 磁盘
        echo ">>> 磁盘空间"
        df -h 2>/dev/null | grep -vE '^(tmpfs|devtmpfs|overlay|none)'
        echo ""

        # 5. 当前用户
        echo ">>> 当前登录用户"
        who 2>/dev/null || echo "无法获取"
        echo ""

        # 6. 安全检查
        echo ">>> 安全检查概要"
        local fail_count
        fail_count=$(grep -c "Failed password" /var/log/auth.log 2>/dev/null || echo 0)
        echo "今日登录失败次数: $fail_count"
        echo ""

    } | tee "$inspection_log"

    # 计算健康评分
    system_health_score

    echo ""
    print_separator "="
    echo "巡检日志已保存: $inspection_log"
    echo ""

    # 询问是否生成HTML报告
    if confirm_action "是否生成HTML综合报告?" "n"; then
        generate_html_report "daily"
    fi

    echo ""
    read -r -p "按回车继续..."
}

# ============================================
# 系统健康评分
# ============================================

system_health_score() {
    print_subtitle "系统健康评分"

    local score=100
    local issues=""

    # CPU
    local cu
    cu=$(source "$MOD_MONITOR" 2>/dev/null && mon_get_cpu_usage 2>/dev/null || echo 50)
    if [[ $cu -ge 90 ]]; then score=$((score - 25)); issues+="  - CPU爆了(${cu}%)\n"
    elif [[ $cu -ge 70 ]]; then score=$((score - 15)); issues+="  - CPU偏高(${cu}%)\n"
    elif [[ $cu -ge 50 ]]; then score=$((score - 5)); issues+="  - CPU略高(${cu}%)\n"
    fi

    # 内存
    local mt ma mp
    mt=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 1)
    ma=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
    mp=$((100 * (mt - ma) / mt))
    if [[ $mp -ge 95 ]]; then score=$((score - 25)); issues+="  - 内存快满了(${mp}%)\n"
    elif [[ $mp -ge 80 ]]; then score=$((score - 15)); issues+="  - 内存偏高(${mp}%)\n"
    elif [[ $mp -ge 60 ]]; then score=$((score - 5)); issues+="  - 内存略高(${mp}%)\n"
    fi

    # 磁盘
    local da
    da=$(df -h 2>/dev/null | grep -vE '^(tmpfs|devtmpfs|overlay|none|Filesystem)' | awk -v t=90 '{gsub(/%/,"",$5); if($5>=t) c++} END {print c+0}')
    if [[ $da -ge 3 ]]; then score=$((score - 25)); issues+="  - 好几个盘满了(${da}个)\n"
    elif [[ $da -ge 1 ]]; then score=$((score - 15)); issues+="  - 有盘快满了\n"
    fi

    # 安全
    local bi
    bi=$(grep "Failed password" /var/log/auth.log 2>/dev/null | grep -oP 'from \K\S+' | sort | uniq -c | sort -rn | awk -v t=5 '$1>=t' | wc -l)
    if [[ $bi -ge 5 ]]; then score=$((score - 25)); issues+="  - 好多可疑IP在爆破(${bi}个)\n"
    elif [[ $bi -ge 1 ]]; then score=$((score - 10)); issues+="  - 有人在试密码\n"
    fi

    [[ $score -lt 0 ]] && score=0
    [[ $score -gt 100 ]] && score=100

    echo ""
    echo -n "健康评分: "; draw_bar "$score" 50
    echo ""

    local grade
    if [[ $score -ge 90 ]]; then grade="${GREEN}优秀${NC}"
    elif [[ $score -ge 70 ]]; then grade="${GREEN}还行${NC}"
    elif [[ $score -ge 50 ]]; then grade="${YELLOW}一般${NC}"
    else grade="${RED}危险${NC}"
    fi
    echo -e "系统评级: ${grade}"

    if [[ -n "$issues" ]]; then
        echo ""
        echo "问题:"
        echo -e "$issues"
    fi
}

# ============================================
# HTML报告生成
# ============================================






generate_html_report() {
    local report_type="${1:-daily}"
    local ts ds report_file report_title
    ts="$(get_timestamp)"
    ds="$(get_date_str)"

    if [[ "$report_type" == "weekly" ]]; then
        report_file="${REPORT_DIR}/weekly_report_${ds}.html"
        report_title="系统运维周报"
    else
        report_file="${REPORT_DIR}/daily_report_${ds}.html"
        report_title="系统运维日报"
    fi

    print_subtitle "生成可视化报告"

    # ========================================
    # 数据采集（和之前一样）
    # ========================================
    local hostname_str kernel_ver os_name uptime_str
    hostname_str=$(hostname)
    kernel_ver=$(uname -r)
    os_name=$(grep PRETTY_NAME /etc/os-release 2>/dev/null | cut -d'"' -f2 || echo "Linux")
    uptime_str=$(uptime -p 2>/dev/null | sed 's/^up //' || echo "?")

    # CPU
    local cpu_usage cpu_model cpu_cores
    local t1 id1 t2 id2
    read -r t1 id1 < <(awk '/^cpu / {print $2+$3+$4+$5+$6+$7+$8+$9, $5+$6}' /proc/stat 2>/dev/null || echo "0 0")
    sleep 0.3
    read -r t2 id2 < <(awk '/^cpu / {print $2+$3+$4+$5+$6+$7+$8+$9, $5+$6}' /proc/stat 2>/dev/null || echo "0 0")
    local td=$((t2 - t1)) idd=$((id2 - id1))
    [[ $td -gt 0 ]] && cpu_usage=$((100 * (td - idd) / td)) || cpu_usage=0
    cpu_model=$(grep 'model name' /proc/cpuinfo 2>/dev/null | head -1 | cut -d':' -f2 | sed 's/^[[:space:]]*//')
    [[ -z "$cpu_model" ]] && cpu_model="未知"
    cpu_cores=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 0)

    # 各核心
    local core_js="" core_labels=""
    local s1
    s1=$(awk '/^cpu[0-9]+/ {printf "%s %s %s %s %s %s %s %s %s\n", $1,$2,$3,$4,$5,$6,$7,$8,$9}' /proc/stat)
    sleep 0.15
    while read -r cn u n s id io irq si st; do
        [[ -n "$cn" ]] || continue
        local s2=$(awk "/^${cn} / {print \$2,\$3,\$4,\$5,\$6,\$7,\$8,\$9}" /proc/stat)
        local u2 n2 s2_id id2 io2 irq2 si2 st2
        read -r u2 n2 s2_id id2 io2 irq2 si2 st2 <<< "$s2"
        local ct1=$((u+n+s+id+io+irq+si+st)) ct2=$((u2+n2+s2_id+id2+io2+irq2+si2+st2))
        local cid1=$((id+io)) cid2=$((id2+io2))
        local cu=0
        [[ $((ct2-ct1)) -gt 0 ]] && cu=$((100*((ct2-ct1)-(cid2-cid1))/(ct2-ct1)))
        core_js+="${cu},"
        core_labels+="'${cn}',"
    done <<< "$s1"
    core_js="${core_js%,}"
    core_labels="${core_labels%,}"

    # 负载
    local load1 load5 load15
    read -r load1 load5 load15 _ <<< "$(cat /proc/loadavg 2>/dev/null || echo '0 0 0')"

    # 负载历史
    local load_hist_labels="" load_hist_data=""
    if [[ -f "${LOG_DIR}/load_history.tmp" ]]; then
        while read -r t v; do
            [[ -n "$t" ]] && { load_hist_labels+="'${t}',"; load_hist_data+="${v},"; }
        done < "${LOG_DIR}/load_history.tmp"
    fi
    if [[ -z "$load_hist_data" ]]; then
        load_hist_labels="'$(date +%H:%M:%S)'"
        load_hist_data="${load1}"
    else
        load_hist_labels="${load_hist_labels%,}"
        load_hist_data="${load_hist_data%,}"
    fi

    # 内存
    local mem_total mem_avail mem_used mem_percent mem_total_mb mem_used_mb mem_cached
    mem_total=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 1)
    mem_avail=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
    mem_cached=$(awk '/^Cached:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
    local mem_buf=$(awk '/^Buffers:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
    mem_used=$((mem_total - mem_avail))
    mem_percent=$((100 * mem_used / mem_total))
    mem_total_mb=$((mem_total / 1024))
    mem_used_mb=$((mem_used / 1024))
    local mem_cache_mb=$(((mem_cached + mem_buf) / 1024))
    local mem_app_mb=$((mem_used_mb - mem_cache_mb))
    [[ $mem_app_mb -lt 0 ]] && mem_app_mb=0

    # Swap
    local swap_total swap_free swap_used swap_percent swap_total_gb swap_used_gb
    swap_total=$(awk '/^SwapTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
    swap_free=$(awk '/^SwapFree:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
    if [[ $swap_total -gt 0 ]]; then
        swap_used=$((swap_total - swap_free)); swap_percent=$((100 * swap_used / swap_total))
    else swap_used=0; swap_percent=0; fi
    swap_total_gb=$(awk "BEGIN {printf \"%.1f\", ${swap_total}/1048576}")
    swap_used_gb=$(awk "BEGIN {printf \"%.1f\", ${swap_used}/1048576}")

    # 磁盘
    local disk_threshold=$(read_config "DISK_ALERT_THRESHOLD" "90")
    local disk_labels="" disk_data="" disk_colors="" disk_rows=""
    while read -r fs total used avail pct mount; do
        [[ -z "$fs" || "$fs" == "Filesystem" ]] && continue
        local pn="${pct//%/}"
        disk_labels+="'${mount}',"
        disk_data+="${pn},"
        local bg="" dc="'#27ae60'"
        if [[ $pn -ge $disk_threshold ]]; then dc="'#e74c3c'"; bg=' style="background:#fff5f5;"'
        elif [[ $pn -ge $((disk_threshold - 10)) ]]; then dc="'#f39c12'"; bg=' style="background:#fffdf5;"'; fi
        disk_colors+="${dc},"
        disk_rows+="<tr${bg}><td>${fs}</td><td>${total}</td><td>${used}</td><td>${avail}</td><td><b>${pct}</b></td></tr>"$'\n'
    done < <(df -h 2>/dev/null | grep -vE '^(tmpfs|devtmpfs|overlay|none)')
    disk_labels="${disk_labels%,}"
    disk_data="${disk_data%,}"
    disk_colors="${disk_colors%,}"

    # 进程 Top 10
    local proc_cpu_rows="" proc_mem_rows="" proc_cpu_labels="" proc_cpu_data="" proc_mem_labels="" proc_mem_data=""
    while read -r pid cpu mem cmd; do
        [[ -z "$pid" ]] && continue
        local sc="${cmd:0:40}"
        proc_cpu_rows+="<tr><td>${pid}</td><td title=\"${cmd}\">${sc}</td><td>${cpu}%</td><td>${mem}%</td></tr>"$'\n'
        proc_cpu_labels+="'${sc//\'/}',"
        proc_cpu_data+="${cpu},"
    done < <(ps aux --sort=-%cpu 2>/dev/null | head -11 | tail -10 | awk '{print $2, $3, $4, substr($0, index($0,$11))}')
    proc_cpu_labels="${proc_cpu_labels%,}"
    proc_cpu_data="${proc_cpu_data%,}"

    while read -r pid cpu mem cmd; do
        [[ -z "$pid" ]] && continue
        local sc="${cmd:0:40}"
        proc_mem_rows+="<tr><td>${pid}</td><td title=\"${cmd}\">${sc}</td><td>${cpu}%</td><td>${mem}%</td></tr>"$'\n'
        proc_mem_labels+="'${sc//\'/}',"
        proc_mem_data+="${mem},"
    done < <(ps aux --sort=-%mem 2>/dev/null | head -11 | tail -10 | awk '{print $2, $3, $4, substr($0, index($0,$11))}')
    proc_mem_labels="${proc_mem_labels%,}"
    proc_mem_data="${proc_mem_data%,}"

    # ========================================
    # 健康评分
    # ========================================
    local health_score=100 health_issues=""
    if [[ $cpu_usage -ge 90 ]]; then health_score=$((health_score-25)); health_issues+="<li>CPU 爆了（${cpu_usage}%）</li>"
    elif [[ $cpu_usage -ge 70 ]]; then health_score=$((health_score-15)); health_issues+="<li>CPU 偏高（${cpu_usage}%）</li>"
    elif [[ $cpu_usage -ge 50 ]]; then health_score=$((health_score-5)); health_issues+="<li>CPU 略高（${cpu_usage}%）</li>"; fi
    if [[ $mem_percent -ge 95 ]]; then health_score=$((health_score-25)); health_issues+="<li>内存快满了（${mem_percent}%）</li>"
    elif [[ $mem_percent -ge 80 ]]; then health_score=$((health_score-15)); health_issues+="<li>内存偏高（${mem_percent}%）</li>"
    elif [[ $mem_percent -ge 60 ]]; then health_score=$((health_score-5)); health_issues+="<li>内存略高（${mem_percent}%）</li>"; fi
    local da
    da=$(df -h 2>/dev/null | grep -vE '^(tmpfs|devtmpfs|overlay|none|Filesystem)' | awk -v t="$disk_threshold" '{gsub(/%/,"",$5); if($5>=t) c++} END {print c+0}')
    if [[ $da -ge 3 ]]; then health_score=$((health_score-25)); health_issues+="<li>好几块盘满了</li>"
    elif [[ $da -ge 1 ]]; then health_score=$((health_score-15)); health_issues+="<li>有盘快满了</li>"; fi
    if [[ $swap_total -gt 0 && $swap_percent -ge 60 ]]; then health_score=$((health_score-15)); health_issues+="<li>Swap 用了不少</li>"; fi
    if awk "BEGIN {exit !(${load1:-0} > ${LOAD_THRESHOLD:-4.0})}"; then health_score=$((health_score-10)); health_issues+="<li>负载很高</li>"
    elif awk "BEGIN {exit !(${load1:-0} > ${LOAD_THRESHOLD:-4.0} * 0.7)}"; then health_score=$((health_score-5)); health_issues+="<li>负载偏高</li>"; fi
    [[ $health_score -lt 0 ]] && health_score=0
    [[ $health_score -gt 100 ]] && health_score=100

    local grade_text grade_color
    if [[ $health_score -ge 90 ]]; then grade_text="优秀"; grade_color="#27ae60"
    elif [[ $health_score -ge 70 ]]; then grade_text="还行"; grade_color="#2ecc71"
    elif [[ $health_score -ge 50 ]]; then grade_text="一般"; grade_color="#f39c12"
    else grade_text="危险"; grade_color="#e74c3c"; fi

    local hi
    if [[ -n "$health_issues" ]]; then hi="<ul>${health_issues}</ul>"
    else hi='<span style="color:#999;font-size:13px;">一切正常</span>'; fi

    # 仪表盘颜色
    local cpu_gauge mem_gauge
    if [[ $cpu_usage -ge 90 ]]; then cpu_gauge="#e74c3c"
    elif [[ $cpu_usage -ge 70 ]]; then cpu_gauge="#f39c12"
    else cpu_gauge="#27ae60"; fi
    if [[ $mem_percent -ge 90 ]]; then mem_gauge="#e74c3c"
    elif [[ $mem_percent -ge 70 ]]; then mem_gauge="#f39c12"
    else mem_gauge="#27ae60"; fi

    # 颜色class
    local cc mc sc
    [[ $cpu_usage -ge 90 ]] && cc="red" || { [[ $cpu_usage -ge 70 ]] && cc="orange" || cc="green"; }
    [[ $mem_percent -ge 90 ]] && mc="red" || { [[ $mem_percent -ge 70 ]] && mc="orange" || mc="green"; }
    [[ $swap_percent -ge 60 ]] && sc="red" || sc="green"

    local disk_badge_class="ok"
    [[ ${da:-0} -ge 3 ]] && disk_badge_class="bad" || { [[ ${da:-0} -ge 1 ]] && disk_badge_class="warn"; }

    # ========================================
    # 输出 HTML — 亮色主题
    # ========================================
    cat > "$report_file" << EOF
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>${report_title} - ${hostname_str}</title>
<script src="https://cdn.jsdelivr.net/npm/chart.js@4.4.0/dist/chart.umd.min.js">
</script>
<style>
*{margin:0;padding:0;box-sizing:border-box}
body{
    font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","Microsoft YaHei","PingFang SC",sans-serif;
    background:#f0f2f5;color:#2c3e50;line-height:1.5;min-height:100vh;
}

/* 顶栏 */
.topbar{
    background:#fff;border-bottom:1px solid #e0e3e8;
    padding:0 24px;height:54px;display:flex;align-items:center;
    justify-content:space-between;position:sticky;top:0;z-index:100;
    box-shadow:0 1px 4px rgba(0,0,0,.06);
}
.topbar .logo{font-size:18px;font-weight:700;color:#1a73e8;}
.topbar .logo span{color:#999;font-weight:400;font-size:12px;margin-left:8px;}
.topbar .info{display:flex;gap:18px;align-items:center;font-size:12px;color:#888;}
.dot{width:7px;height:7px;border-radius:50%;display:inline-block;margin-right:5px;background:#27ae60;}
.btn{
    background:#f0f2f5;color:#555;border:1px solid #ddd;
    padding:5px 14px;border-radius:5px;cursor:pointer;font-size:12px;
}
.btn:hover{background:#e0e3e8}
.btn.active{background:#1a73e8;color:#fff;border-color:#1a73e8}

/* 健康评分行 */
.health-row{
    display:grid;grid-template-columns:160px 1fr;
    gap:14px;padding:18px 24px;max-width:1300px;margin:0 auto;
}
.health-card{
    background:#fff;border:1px solid #e8eaed;border-radius:10px;
    padding:20px;text-align:center;box-shadow:0 1px 3px rgba(0,0,0,.06);
}
.health-ring{
    width:90px;height:90px;border-radius:50%;
    display:flex;flex-direction:column;align-items:center;justify-content:center;
    color:#fff;margin:0 auto 10px;font-weight:700;
}
.health-ring .score{font-size:28px;line-height:1}
.health-ring .label{font-size:10px;opacity:.85}
.health-grade{font-size:15px;font-weight:600;margin-bottom:6px}
.health-issues{font-size:11px;color:#999;text-align:left}
.health-issues ul{padding-left:14px}

/* 统计卡片 */
.stats-row{
    display:grid;grid-template-columns:repeat(4,1fr);
    gap:10px;padding:0 24px 16px;max-width:1300px;margin:0 auto;
}
.stat-card{
    background:#fff;border:1px solid #e8eaed;border-radius:10px;
    padding:14px 16px;box-shadow:0 1px 3px rgba(0,0,0,.06);
}
.stat-card .icon{font-size:18px;margin-bottom:4px}
.stat-card .label{font-size:10px;color:#999;letter-spacing:.5px}
.stat-card .value{font-size:22px;font-weight:700;margin:3px 0}
.stat-card .sub{font-size:10px;color:#aaa}
.mini-bar{height:3px;background:#eee;border-radius:3px;margin-top:7px;overflow:hidden}
.mini-bar-fill{height:100%;border-radius:3px}

/* 颜色 */
.c-green{color:#27ae60}.c-orange{color:#f39c12}.c-red{color:#e74c3c}
.bg-green{background:#27ae60}.bg-orange{background:#f39c12}.bg-red{background:#e74c3c}

/* 主网格 */
.main-grid{
    display:grid;grid-template-columns:1fr 1fr;
    gap:14px;padding:0 24px 20px;max-width:1300px;margin:0 auto;
}
.card{
    background:#fff;border:1px solid #e8eaed;border-radius:10px;
    overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.06);
}
.card.wide{grid-column:1/-1}
.card-head{
    padding:12px 16px;border-bottom:1px solid #f0f0f0;
    display:flex;align-items:center;justify-content:space-between;
    font-size:13px;font-weight:600;
}
.card-body{padding:14px 16px}
.card-body canvas{max-height:260px}

/* 标签 */
.tabs{display:flex;gap:0;margin-bottom:12px}
.tab{
    background:#fff;color:#888;border:1px solid #ddd;
    padding:5px 14px;cursor:pointer;font-size:11px;
}
.tab:first-child{border-radius:5px 0 0 5px}
.tab:last-child{border-radius:0 5px 5px 0}
.tab.on{background:#1a73e8;color:#fff;border-color:#1a73e8}

/* 表格 */
.tbl-wrap{max-height:300px;overflow-y:auto}
table{width:100%;border-collapse:collapse;font-size:12px}
th{text-align:left;padding:7px 10px;background:#fafbfc;color:#888;font-weight:600;font-size:10px;letter-spacing:.5px;border-bottom:2px solid #eee;position:sticky;top:0}
td{padding:6px 10px;border-bottom:1px solid #f5f5f5}
tr:hover td{background:#fafcfd}

/* 页脚 */
.ft{text-align:center;padding:18px;color:#bbb;font-size:11px;max-width:1300px;margin:0 auto}

@media(max-width:850px){
    .main-grid{grid-template-columns:1fr}
    .health-row{grid-template-columns:1fr}
    .stats-row{grid-template-columns:repeat(2,1fr)}
    .topbar{flex-wrap:wrap;height:auto;padding:8px 12px;gap:6px}
}
</style>
</head>
<body>

<!-- 顶栏 -->
<div class="topbar">
    <div class="logo">&#x26A1; OpsDashboard <span>${hostname_str}</span></div>
    <div class="info">
        <span><span class="dot"></span>在线</span>
        <span id="clock">${ts}</span>
        <button class="btn active" id="btnLive" onclick="toggleLive()">实时监控</button>
        <button class="btn" onclick="location.reload()">手动刷新</button>
    </div>
</div>

<!-- 健康分 + 环形仪表盘 -->
<div class="health-row">
    <div class="health-card">
        <div class="health-ring" style="background:${grade_color};">
            <span class="score">${health_score}</span>
            <span class="label">健康分</span>
        </div>
        <div class="health-grade" style="color:${grade_color};">${grade_text}</div>
        <div class="health-issues">${hi}</div>
    </div>
    <div class="card" style="display:flex;">
        <div class="card-body" style="flex:1;"><canvas id="cpuRing"></canvas></div>
        <div class="card-body" style="flex:1;"><canvas id="memRing"></canvas></div>
    </div>
</div>

<!-- 四统计卡片 -->
<div class="stats-row">
    <div class="stat-card">
        <div class="icon">&#x1F5A5;</div>
        <div class="label">CPU 使用率</div>
        <div class="value c-${cc}">${cpu_usage}%</div>
        <div class="sub">${cpu_cores} 核 &middot; ${cpu_model:0:30}</div>
        <div class="mini-bar"><div class="mini-bar-fill bg-${cc}" style="width:${cpu_usage}%;"></div></div>
    </div>
    <div class="stat-card">
        <div class="icon">&#x1F4BE;</div>
        <div class="label">内存</div>
        <div class="value c-${mc}">${mem_percent}%</div>
        <div class="sub">${mem_used_mb}MB / ${mem_total_mb}MB</div>
        <div class="mini-bar"><div class="mini-bar-fill bg-${mc}" style="width:${mem_percent}%;"></div></div>
    </div>
    <div class="stat-card">
        <div class="icon">&#x1F4C8;</div>
        <div class="label">系统负载</div>
        <div class="value">${load1}</div>
        <div class="sub">5m: ${load5} &middot; 15m: ${load15}</div>
    </div>
    <div class="stat-card">
        <div class="icon">&#x1F504;</div>
        <div class="label">Swap</div>
        <div class="value c-${sc}">${swap_percent}%</div>
        <div class="sub">${swap_total_gb} GB / 已用 ${swap_used_gb} GB</div>
        <div class="mini-bar"><div class="mini-bar-fill bg-${sc}" style="width:${swap_percent}%;"></div></div>
    </div>
</div>

<!-- 图表区 -->
<div class="main-grid">
    <!-- 负载趋势线 -->
    <div class="card wide">
        <div class="card-head">&#x1F4C8; 负载趋势</div>
        <div class="card-body"><canvas id="loadLine" height="80"></canvas></div>
    </div>

    <!-- CPU各核心 -->
    <div class="card">
        <div class="card-head">&#x1F5A5; CPU 各核心</div>
        <div class="card-body"><canvas id="coreBar" height="200"></canvas></div>
    </div>

    <!-- 磁盘 -->
    <div class="card">
        <div class="card-head">&#x1F4BF; 磁盘使用率</div>
        <div class="card-body"><canvas id="diskBar" height="200"></canvas></div>
    </div>

    <!-- 进程TOP -->
    <div class="card">
        <div class="card-head">&#x26A1; 进程 CPU Top 10</div>
        <div class="card-body"><canvas id="procCpuBar" height="220"></canvas></div>
    </div>

    <!-- 详情（标签切换） -->
    <div class="card">
        <div class="card-head">&#x1F4CB; 详细信息</div>
        <div class="card-body">
            <div class="tabs">
                <button class="tab on" onclick="switchTab(0)">磁盘详情</button>
                <button class="tab" onclick="switchTab(1)">系统信息</button>
                <button class="tab" onclick="switchTab(2)">进程详情</button>
            </div>
            <div class="tab-panel" id="tab0">
                <div class="tbl-wrap">
                <table>
                    <tr><th>文件系统</th><th>总容量</th><th>已用</th><th>可用</th><th>使用率</th></tr>
                    ${disk_rows}
                </table>
                </div>
            </div>
            <div class="tab-panel" id="tab1" style="display:none;">
                <table>
                    <tr><td style="color:#999;width:100px;">操作系统</td><td><b>${os_name}</b></td></tr>
                    <tr><td style="color:#999;">内核</td><td>${kernel_ver}</td></tr>
                    <tr><td style="color:#999;">CPU</td><td>${cpu_model}</td></tr>
                    <tr><td style="color:#999;">核心数</td><td>${cpu_cores} 核</td></tr>
                    <tr><td style="color:#999;">运行时间</td><td>${uptime_str}</td></tr>
                    <tr><td style="color:#999;">内存分布</td><td>${mem_total_mb} MB (应用 ${mem_app_mb}MB + 缓存 ${mem_cache_mb}MB)</td></tr>
                    <tr><td style="color:#999;">Swap</td><td>${swap_total_gb} GB (已用 ${swap_used_gb} GB)</td></tr>
                </table>
            </div>
            <div class="tab-panel" id="tab2" style="display:none;">
                <div style="margin-bottom:12px;font-size:12px;color:#888;">按内存排序</div>
                <div class="tbl-wrap">
                <table>
                    <tr><th>PID</th><th>进程名</th><th>CPU</th><th>内存</th></tr>
                    ${proc_mem_rows}
                </table>
                </div>
            </div>
        </div>
    </div>
</div>

<div class="ft">
    OpsDashboard &middot; ${report_title} &middot; 生成于 ${ts}
    &middot; 软件工程 2024 级 操作系统课程设计
</div>

<script>
// Chart.js 加载检查
if (typeof Chart === 'undefined') {
    document.body.innerHTML = '<div style="text-align:center;padding:60px;font-size:18px;">'
        + '<p>&#x26A0; Chart.js 加载失败</p>'
        + '<p style="font-size:14px;color:#999;margin-top:10px;">请检查网络连接后刷新页面</p>'
        + '<button onclick="location.reload()" style="margin-top:16px;padding:8px 20px;">重试</button>'
        + '</div>';
}

// 通用图表配置
Chart.defaults.color = '#666';
Chart.defaults.borderColor = '#e8e8e8';
Chart.defaults.font.family = '"-apple-system","BlinkMacSystemFont","Microsoft YaHei",sans-serif';
Chart.defaults.font.size = 11;

// ===== CPU 环形图 =====
(function(){
    var d = ${cpu_usage};
    new Chart(document.getElementById('cpuRing'), {
        type: 'doughnut',
        data: {
            datasets: [{
                data: [d, $((100 - cpu_usage))],
                backgroundColor: ['${cpu_gauge}', '#eee'],
                borderWidth: 0,
                circumference: 270,
                rotation: 225
            }]
        },
        options: {
            cutout: '72%',
            responsive: true,
            maintainAspectRatio: false,
            plugins: { legend:{display:false}, tooltip:{enabled:false} }
        },
        plugins: [{
            id: 'txt',
            afterDraw: function(c) {
                var w=c.width/2, h=c.height/2;
                c.ctx.textAlign='center'; c.ctx.textBaseline='middle';
                c.ctx.font='bold 26px -apple-system,sans-serif';
                c.ctx.fillStyle='${cpu_gauge}';
                c.ctx.fillText(d+'%', w, h-4);
                c.ctx.font='11px -apple-system,sans-serif';
                c.ctx.fillStyle='#999';
                c.ctx.fillText('CPU', w, h+18);
            }
        }]
    });
})();

// ===== 内存环形图 =====
(function(){
    var d = ${mem_percent};
    new Chart(document.getElementById('memRing'), {
        type: 'doughnut',
        data: {
            datasets: [{
                data: [d, $((100 - mem_percent))],
                backgroundColor: ['${mem_gauge}', '#eee'],
                borderWidth: 0,
                circumference: 270,
                rotation: 225
            }]
        },
        options: {
            cutout: '72%',
            responsive: true,
            maintainAspectRatio: false,
            plugins: { legend:{display:false}, tooltip:{enabled:false} }
        },
        plugins: [{
            id: 'txt2',
            afterDraw: function(c) {
                var w=c.width/2, h=c.height/2;
                c.ctx.textAlign='center'; c.ctx.textBaseline='middle';
                c.ctx.font='bold 26px -apple-system,sans-serif';
                c.ctx.fillStyle='${mem_gauge}';
                c.ctx.fillText(d+'%', w, h-4);
                c.ctx.font='11px -apple-system,sans-serif';
                c.ctx.fillStyle='#999';
                c.ctx.fillText('内存', w, h+18);
            }
        }]
    });
})();

// ===== 负载趋势线 =====
(function(){
    new Chart(document.getElementById('loadLine'), {
        type: 'line',
        data: {
            labels: [${load_hist_labels}],
            datasets: [{
                label: '1min 负载',
                data: [${load_hist_data}],
                borderColor: '#3498db',
                backgroundColor: 'rgba(52,152,219,.08)',
                fill: true, tension: .4,
                pointRadius: 2, pointHoverRadius: 5,
                borderWidth: 2
            }]
        },
        options: {
            responsive: true,
            scales: {
                x: { grid:{display:false}, ticks:{maxTicksLimit:10,font:{size:10}} },
                y: { beginAtZero:true, grid:{color:'#eee'}, ticks:{font:{size:10}} }
            },
            interaction: { intersect:false, mode:'index' },
            plugins: { legend:{display:false} }
        }
    });
})();

// ===== CPU 各核心 =====
(function(){
    var labels=[${core_labels}], data=[${core_js}];
    var colors = data.map(function(v){ return v>=90?'#e74c3c':v>=70?'#f39c12':'#27ae60'; });
    new Chart(document.getElementById('coreBar'), {
        type: 'bar',
        data: { labels:labels, datasets:[{ data:data, backgroundColor:colors, borderRadius:3 }] },
        options: {
            responsive: true, indexAxis: 'y',
            scales: {
                x: { beginAtZero:true, max:100, grid:{color:'#eee'}, ticks:{callback:function(v){return v+'%'},font:{size:10}} },
                y: { grid:{display:false}, ticks:{font:{size:10}} }
            },
            plugins: { legend:{display:false} }
        }
    });
})();

// ===== 磁盘 =====
(function(){
    var labels=[${disk_labels}], data=[${disk_data}], colors=[${disk_colors}];
    new Chart(document.getElementById('diskBar'), {
        type: 'bar',
        data: { labels:labels, datasets:[{ data:data, backgroundColor:colors, borderRadius:3 }] },
        options: {
            responsive: true, indexAxis: 'y',
            scales: {
                x: { beginAtZero:true, max:100, grid:{color:'#eee'}, ticks:{callback:function(v){return v+'%'},font:{size:10}} },
                y: { grid:{display:false}, ticks:{font:{size:10}} }
            },
            plugins: { legend:{display:false} }
        }
    });
})();

// ===== 进程 CPU TOP =====
(function(){
    var labels=[${proc_cpu_labels}], data=[${proc_cpu_data}];
    new Chart(document.getElementById('procCpuBar'), {
        type: 'bar',
        data: { labels:labels, datasets:[{ data:data, backgroundColor:'#5b9bd5', borderRadius:3 }] },
        options: {
            responsive: true, indexAxis: 'y',
            scales: {
                x: { beginAtZero:true, grid:{color:'#eee'}, ticks:{callback:function(v){return v+'%'},font:{size:10}} },
                y: { grid:{display:false}, ticks:{font:{size:10}} }
            },
            plugins: { legend:{display:false} }
        }
    });
})();

// ===== 标签切换 =====
function switchTab(n) {
    var panels = document.querySelectorAll('.tab-panel');
    var tabs = document.querySelectorAll('.tab');
    for (var i=0; i<panels.length; i++) {
        panels[i].style.display = (i===n) ? '' : 'none';
        if (tabs[i]) tabs[i].className = (i===n) ? 'tab on' : 'tab';
    }
}

// ===== 实时时钟 =====
(function tick(){
    var d = new Date();
    document.getElementById('clock').textContent =
        d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0')+'-'+
        String(d.getDate()).padStart(2,'0')+' '+
        String(d.getHours()).padStart(2,'0')+':'+
        String(d.getMinutes()).padStart(2,'0')+':'+
        String(d.getSeconds()).padStart(2,'0');
    setTimeout(tick, 1000);
})();

// ===== 实时刷新 =====
var liveTimer = null;
function toggleLive(){
    var btn = document.getElementById('btnLive');
    if (liveTimer) {
        clearInterval(liveTimer); liveTimer = null;
        btn.className = 'btn'; btn.textContent = '实时监控';
    } else {
        liveTimer = setInterval(function(){ location.reload(); }, 30000);
        btn.className = 'btn active'; btn.textContent = '实时(30s)';
    }
}
</script>
</body>
</html>
EOF

    echo -e "${GREEN}可视化报告已生成: ${report_file}${NC}"
    log_msg "INFO" "可视化报告生成: $report_file"

    if confirm_action "是否在浏览器中打开报告?" "n"; then
        if command -v xdg-open &>/dev/null; then
            xdg-open "$report_file" 2>/dev/null &
        elif command -v open &>/dev/null; then
            open "$report_file" 2>/dev/null &
        fi
    fi
}




# ============================================
# 报告菜单
# ============================================

report_menu() {
    clear
    print_title "报告生成"
    echo "  1) 生成可视化日报"
    echo "  2) 生成可视化周报"
    echo "  3) 查看历史报告"
    echo "  0) 返回"
    echo ""
    read -r -p "请选择: " choice
    case "$choice" in
        1) generate_html_report "daily"; echo ""; read -r -p "按回车继续..." ;;
        2) generate_html_report "weekly"; echo ""; read -r -p "按回车继续..." ;;
        3) echo ""; echo "历史报告:"; ls -lh "${REPORT_DIR}/"*.html 2>/dev/null || echo "  暂无"; echo ""; read -r -p "按回车继续..." ;;
        0) return ;;
    esac
}

# ============================================
# 调度设置
# ============================================

scheduler_menu() {
    clear
    print_title "调度设置"
    echo "  1) 配置定时任务 (crontab)"
    echo "  2) 查看当前定时任务"
    echo "  3) 启动守护进程模式"
    echo "  0) 返回"
    echo ""
    read -r -p "请选择: " choice
    case "$choice" in
        1) setup_cron_job ;;
        2) show_cron_jobs; echo ""; read -r -p "按回车继续..." ;;
        3) run_daemon_mode ;;
        0) return ;;
    esac
}

setup_cron_job() {
    clear
    print_subtitle "配置定时任务"
    echo "预设方案:"
    echo "  1) 每小时执行一次综合巡检"
    echo "  2) 每天凌晨2点生成可视化日报"
    echo "  3) 每30分钟检查磁盘空间"
    echo "  4) 自定义"
    echo "  0) 返回"
    echo ""
    read -r -p "请选择: " choice
    local cron_line=""
    case "$choice" in
        1) cron_line="0 * * * * ${MAIN_DIR}/main.sh --auto-inspect" ;;
        2) cron_line="0 2 * * * ${MAIN_DIR}/main.sh --auto-report" ;;
        3) cron_line="*/30 * * * * ${MAIN_DIR}/main.sh --disk-check" ;;
        4)
            echo ""
            read -r -p "crontab时间部分 (如: 0 2 * * *): " cron_time
            read -r -p "命令参数 (如: --auto-report): " cron_args
            cron_line="${cron_time} ${MAIN_DIR}/main.sh ${cron_args}"
            ;;
        0) return ;;
    esac
    if [[ -n "$cron_line" ]]; then
        echo ""; echo "将添加: $cron_line"; echo ""
        confirm_action "确认?" "n" && { (crontab -l 2>/dev/null; echo "$cron_line") | crontab -; echo -e "${GREEN}已添加${NC}"; log_msg "INFO" "crontab: $cron_line"; }
    fi
    echo ""; read -r -p "按回车继续..."
}

show_cron_jobs() {
    print_subtitle "当前定时任务"
    crontab -l 2>/dev/null || echo "  暂无"
}

run_daemon_mode() {
    local interval=$(read_config "DAEMON_INTERVAL" "60")
    clear
    print_subtitle "守护进程模式"
    echo "间隔: ${interval}s | 日志: ${LOG_DIR}/daemon_$(get_date_str).log"
    echo -e "${YELLOW}Ctrl+C 停止${NC}"; echo ""
    trap 'echo ""; echo "已停止"; log_msg "INFO" "守护进程停止"; exit 0' SIGINT SIGTERM
    local cycle=0
    while true; do
        cycle=$((cycle + 1))
        local ts=$(get_timestamp)
        echo "[${ts}] #${cycle} ===="
        echo -n "CPU: "; source "$MOD_MONITOR" 2>/dev/null && mon_get_cpu_usage 2>/dev/null || echo "?"
        echo -n "内存: "; awk '/^MemAvailable:/{a=$2}/^MemTotal:/{t=$2}END{printf "%.1f%%\n",100*(t-a)/t}' /proc/meminfo 2>/dev/null
        echo -n "磁盘 /: "; df -h / 2>/dev/null | tail -1 | awk '{print $5}'
        echo ""; sleep "$interval"
    done
}

# ============================================
# 命令行自动化
# ============================================

auto_inspect() {
    log_msg "INFO" "自动巡检开始"
    source "$MOD_MONITOR" 2>/dev/null
    source "$MOD_TRACKER" 2>/dev/null
    source "$MOD_SCANNER" 2>/dev/null
    mon_get_cpu_usage >/dev/null 2>&1
    mon_get_mem_info >/dev/null 2>&1
    scn_check_disk_usage >/dev/null 2>&1
    local mp=$(awk '/^MemAvailable:/{a=$2}/^MemTotal:/{t=$2}END{printf "%d",100*(t-a)/t}' /proc/meminfo)
    [[ $mp -ge $MEM_THRESHOLD ]] && log_msg "WARN" "内存告警: ${mp}%"
    log_msg "INFO" "自动巡检完成"
}

auto_report() {
    log_msg "INFO" "自动日报开始"
    generate_html_report "daily"
    log_msg "INFO" "自动日报完成"
}

disk_check() {
    local dt=$(read_config "DISK_ALERT_THRESHOLD" "90")
    local alerts=$(df -h 2>/dev/null | grep -vE '^(tmpfs|devtmpfs|overlay|none|Filesystem)' | awk -v t="$dt" '{gsub(/%/,"",$5); if($5>=t) print $1,$5}')
    [[ -n "$alerts" ]] && log_msg "WARN" "磁盘告警: $alerts"
}

# ============================================
# 查看日志
# ============================================

view_logs() {
    clear
    print_subtitle "运行日志"
    if [[ -f "$LOG_FILE" ]]; then
        echo "当前: $LOG_FILE"; echo ""; tail -30 "$LOG_FILE"
    else echo "暂无日志"; fi
    echo ""; echo "历史:"; ls -lh "${LOG_DIR}/"*.log 2>/dev/null | head -10
}

# ============================================
# 退出
# ============================================

exit_toolkit() {
    echo ""; echo -e "${GREEN}感谢使用 Linux系统运维工具箱${NC}"
    log_msg "INFO" "工具箱退出"; exit 0
}

# ============================================
# 主入口
# ============================================

main() {
    case "${1:-}" in
        --auto-inspect) auto_inspect; exit $? ;;
        --auto-report)  auto_report; exit $? ;;
        --disk-check)   disk_check; exit $? ;;
        --daemon)       run_daemon_mode; exit $? ;;
        --help|-h)
            echo "Linux系统运维工具箱"
            echo "用法: $0 [选项]"
            echo "  --auto-inspect  综合巡检"
            echo "  --auto-report   生成可视化日报"
            echo "  --disk-check    磁盘检查"
            echo "  --daemon        守护进程"
            echo "  --help          帮助"
            exit 0 ;;
    esac

    check_environment
    echo ""

    if [[ "${HAS_DIALOG}" == "true" ]] || [[ "${HAS_WHIPTAIL}" == "true" ]]; then
        show_dialog_menu
    else
        show_text_menu
    fi
}

main "$@"
