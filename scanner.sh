#!/bin/bash
# scanner.sh - 文件系统扫描仪
# 磁盘空间、大文件、旧文件、权限问题一把梭

source "$(dirname "$0")/common.sh"

# 阈值
DISK_THRESHOLD=$(read_config "DISK_ALERT_THRESHOLD" "90")
LARGE_SIZE=$(read_config "LARGE_FILE_SIZE" "100M")
OLD_DAYS=$(read_config "OLD_FILE_DAYS" "30")
CRITICAL_DIRS=$(read_config "CRITICAL_DIRS" "/etc /bin /sbin /usr/bin /usr/sbin")

SCAN_RESULT="${LOG_DIR}/scan_result_$(get_date_str).txt"

# ============================================
# 磁盘空间
# ============================================

scn_check_disk_usage() {
    print_subtitle "磁盘分区使用情况"
    echo "检查时间: $(get_timestamp)    告警线: ${DISK_THRESHOLD}%"
    echo ""

    printf "%-20s %10s %10s %10s %8s %s\n" "文件系统" "总容量" "已用" "可用" "使用率" "挂载点"
    print_separator "-" 80

    # 排除虚拟文件系统
    df -h 2>/dev/null | grep -vE '^(tmpfs|devtmpfs|overlay|none|Filesystem)' \
        | while read -r fs total used avail pct mount; do
            local pn="${pct//%/}"
            if [[ $pn -ge $DISK_THRESHOLD ]]; then
                printf "${RED}%-20s %10s %10s %10s %8s %s${NC}\n" "$fs" "$total" "$used" "$avail" "$pct" "$mount"
            elif [[ $pn -ge $((DISK_THRESHOLD - 10)) ]]; then
                printf "${YELLOW}%-20s %10s %10s %10s %8s %s${NC}\n" "$fs" "$total" "$used" "$avail" "$pct" "$mount"
            else
                printf "%-20s %10s %10s %10s %8s %s\n" "$fs" "$total" "$used" "$avail" "$pct" "$mount"
            fi
        done

    # 统计告警数
    local alerts
    alerts=$(df -h 2>/dev/null | grep -vE '^(tmpfs|devtmpfs|overlay|none|Filesystem)' \
        | awk -v t="$DISK_THRESHOLD" '{gsub(/%/,"",$5); if($5+0>=t) c++} END {print c+0}')
    if [[ $alerts -gt 0 ]]; then
        echo -e "${RED}⚠ ${alerts} 个分区超阈值${NC}"
    else
        echo -e "${GREEN}✓ 分区使用率正常${NC}"
    fi
}

# ============================================
# 目录大小估算
# ============================================

scn_estimate_dir() {
    local dir="${1:-.}"
    local depth="${2:-1}"
    [[ ! -d "$dir" ]] && { echo "目录不存在"; return 1; }
    print_subtitle "目录占用: $dir"
    du -h --max-depth="$depth" "$dir" 2>/dev/null | sort -rh | head -20
}

# ============================================
# 大文件
# ============================================

scn_find_large_files() {
    local path="${1:-/}"
    local limit="${2:-$LARGE_SIZE}"

    print_subtitle "大文件扫描 (>= ${limit})"
    echo "搜索: $path"
    echo ""
    printf "%-12s %s\n" "大小" "路径"
    print_separator "-" 60

    # 排除 /proc /sys /dev，不然一堆假的
    find "$path" -type f -size "+${limit}" \
        -not -path "/proc/*" -not -path "/sys/*" -not -path "/dev/*" \
        -exec ls -lh {} \; 2>/dev/null \
        | awk '{printf "%-12s ", $5; for(i=9;i<=NF;i++) printf "%s ", $i; print ""}' \
        | head -30

    local n
    n=$(find "$path" -type f -size "+${limit}" -not -path "/proc/*" -not -path "/sys/*" 2>/dev/null | wc -l)
    echo "共 ${n} 个大文件"

    # 记到结果文件
    echo "=== 大文件 (>=${limit}) ===" >> "$SCAN_RESULT"
    find "$path" -type f -size "+${limit}" -not -path "/proc/*" -not -path "/sys/*" -exec ls -lh {} \; 2>/dev/null | head -30 >> "$SCAN_RESULT"
}

# ============================================
# 旧文件
# ============================================

scn_find_old_files() {
    local path="${1:-/var/log}"
    local days="${2:-$OLD_DAYS}"

    print_subtitle "旧文件 (> ${days}天没动过)"
    echo "搜索: $path"
    echo ""

    printf "%-20s %-12s %s\n" "修改时间" "大小" "路径"
    print_separator "-" 65

    find "$path" -type f -mtime "+${days}" 2>/dev/null | while read -r f; do
        local mt sz
        mt=$(stat -c '%y' "$f" 2>/dev/null | cut -d'.' -f1)
        sz=$(stat -c '%s' "$f" 2>/dev/null || echo 0)
        printf "%-20s %-12s %s\n" "${mt:-?}" "$(human_readable_size "$sz")" "$f"
    done | head -50

    local n=$(find "$path" -type f -mtime "+${days}" 2>/dev/null | wc -l)
    echo "共 ${n} 个"
}

# ============================================
# 交互清理
# ============================================

scn_interactive_cleanup() {
    local path="${1:-/var/log}"
    local days="${2:-$OLD_DAYS}"

    print_subtitle "交互式清理"
    echo "条件: ${path} 下超过 ${days} 天的文件"
    echo ""

    mapfile -t flist < <(find "$path" -type f -mtime "+${days}" 2>/dev/null)
    if [[ ${#flist[@]} -eq 0 ]]; then
        echo "没有符合条件的文件"
        return
    fi

    echo "找到 ${#flist[@]} 个, 逐一确认:"
    echo ""

    for f in "${flist[@]}"; do
        local sz=$(stat -c '%s' "$f" 2>/dev/null || echo 0)
        echo "  $f ($(human_readable_size "$sz"))"
        if confirm_action "  删?" "n"; then
            rm -f "$f" && echo -e "    ${GREEN}已删${NC}" || echo -e "    ${RED}失败${NC}"
        else
            echo "    ${YELLOW}跳过${NC}"
        fi
    done
}

# ============================================
# 安全扫描
# ============================================

scn_check_world_writable() {
    print_subtitle "全局可写文件 (World Writable)"
    echo "检查: $CRITICAL_DIRS"
    echo ""

    local found=0
    for d in $CRITICAL_DIRS; do
        [[ ! -d "$d" ]] && continue
        while read -r f; do
            [[ -z "$f" ]] && continue
            local perm=$(stat -c '%a' "$f" 2>/dev/null)
            echo -e "${RED}[!]${NC} $f ($perm)"
            found=$((found + 1))
        done < <(find "$d" -type f -perm -o+w 2>/dev/null | head -20)
    done

    [[ $found -eq 0 ]] && echo -e "${GREEN}✓ 没发现${NC}" || echo -e "${RED}共 ${found} 个，要排查${NC}"
}

scn_check_suid_sgid() {
    print_subtitle "SUID/SGID文件"
    echo "检查: $CRITICAL_DIRS"
    echo ""

    local found=0
    for d in $CRITICAL_DIRS; do
        [[ ! -d "$d" ]] && continue
        while read -r f; do
            [[ -z "$f" ]] && continue
            local p o
            p=$(stat -c '%a' "$f" 2>/dev/null)
            o=$(stat -c '%U:%G' "$f" 2>/dev/null)
            printf "  %-8s %-50s %s\n" "$p" "$f" "$o"
            found=$((found + 1))
        done < <(find "$d" -type f \( -perm -4000 -o -perm -2000 \) 2>/dev/null | head -30)
    done

    [[ $found -eq 0 ]] && echo "没发现" || echo "共 ${found} 个，passwd/sudo之类是正常的，留心异常的"
}

# ============================================
# 一键扫描
# ============================================

scn_run_full_scan() {
    print_title "文件系统全面扫描"

    echo "扫描时间: $(get_timestamp)" > "$SCAN_RESULT"
    echo "主机: $(hostname)" >> "$SCAN_RESULT"

    scn_check_disk_usage
    echo ""
    scn_find_large_files "/" "$LARGE_SIZE"
    echo ""
    scn_find_old_files "/var/log" "$OLD_DAYS"
    echo ""
    scn_check_world_writable
    echo ""
    scn_check_suid_sgid
    echo ""

    print_separator "="
    echo "结果: $SCAN_RESULT"
    log_msg "INFO" "文件扫描完成"
}

# 入口
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    case "${1:-full}" in
        full)     scn_run_full_scan ;;
        disk)     scn_check_disk_usage ;;
        large)    scn_find_large_files "${2:-/}" "${3:-$LARGE_SIZE}" ;;
        old)      scn_find_old_files "${2:-/var/log}" "${3:-$OLD_DAYS}" ;;
        cleanup)  scn_interactive_cleanup "${2:-/var/log}" "${3:-$OLD_DAYS}" ;;
        writable) scn_check_world_writable ;;
        suid)     scn_check_suid_sgid ;;
        du)       scn_estimate_dir "${2:-.}" "${3:-1}" ;;
        *) echo "用法: $0 {full|disk|large [p] [s]|old [p] [d]|cleanup|writable|suid|du [dir]}" ;;
    esac
fi
