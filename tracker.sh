#!/bin/bash
# ============================================
# tracker.sh - 用户活动追踪器
# 看谁在登录、有没有人爆破、sudo都干了啥
# ============================================

source "$(dirname "$0")/common.sh"

BRUTE_THRESHOLD=$(read_config "BRUTE_FORCE_THRESHOLD" "5")

# Ubuntu和CentOS的auth日志路径不一样
if [[ -f /var/log/auth.log ]]; then
    AUTHLOG="/var/log/auth.log"
elif [[ -f /var/log/secure ]]; then
    AUTHLOG="/var/log/secure"
else
    AUTHLOG=""
fi

# ============================================
# 当前登录
# ============================================

trk_show_logged_users() {
    print_subtitle "当前登录用户会话"

    echo "USER     TTY      LOGIN_TIME          FROM"
    print_separator "-" 55
    # 直接用who，它读的是utmp
    who 2>/dev/null | while read -r user tty date time _ from; do
        printf "%-8s %-8s %s %s  %s\n" "$user" "$tty" "$date" "$time" "${from:-(本地)}"
    done

    local n=$(who 2>/dev/null | awk '{print $1}' | sort -u | wc -l)
    echo ""
    echo "当前 ${n} 个用户在线"
}

# ============================================
# 登录历史
# ============================================

trk_show_login_history() {
    print_subtitle "最近登录记录 (20条)"
    # last读wtmp
    last -20 2>/dev/null || echo "读不到wtmp"
}

# ============================================
# 失败登录审计
# ============================================

trk_audit_failures() {
    print_subtitle "登录失败记录分析"

    if [[ -z "$AUTHLOG" ]] || [[ ! -f "$AUTHLOG" ]]; then
        echo -e "${YELLOW}找不到auth日志文件，跳过${NC}"
        return
    fi

    # 统计失败总数
    local total
    total=$(grep -ciE "(Failed password|authentication failure|FAILED)" "$AUTHLOG" 2>/dev/null || echo 0)
    echo "失败总次数: ${total}"

    echo ""
    echo "今天的失败记录:"
    local today
    today=$(date '+%b %e' 2>/dev/null || date '+%m月 %d')
    grep -iE "(Failed password|authentication failure)" "$AUTHLOG" 2>/dev/null | grep "$today" | tail -10
}

# ============================================
# 爆破检测
# ============================================

trk_detect_brute_force() {
    print_subtitle "暴力破解检测"

    if [[ -z "$AUTHLOG" ]] || [[ ! -f "$AUTHLOG" ]]; then
        echo -e "${YELLOW}没有auth日志${NC}"
        return
    fi

    echo "阈值: 失败 >= ${BRUTE_THRESHOLD} 次"
    echo ""
    printf "%-18s %-8s %s\n" "IP" "失败次数" "最近时间"
    print_separator "-" 45

    # 按IP聚合统计Failed password
    grep "Failed password" "$AUTHLOG" 2>/dev/null \
        | grep -oP 'from \K[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' \
        | sort | uniq -c | sort -rn \
        | while read -r cnt ip; do
            if [[ $cnt -ge $BRUTE_THRESHOLD ]]; then
                local lt
                lt=$(grep "Failed password.*from $ip" "$AUTHLOG" 2>/dev/null | tail -1 | awk '{print $1,$2,$3}')
                printf "${RED}%-18s %-8s %s${NC}\n" "$ip" "$cnt" "$lt"
            fi
        done
    echo ""
    echo "可以考虑用fail2ban或者iptables封这些IP"
}

# ============================================
# sudo审计
# ============================================

trk_check_sudo_usage() {
    print_subtitle "sudo使用记录"

    if [[ -z "$AUTHLOG" ]] || [[ ! -f "$AUTHLOG" ]]; then
        echo "没有auth日志"
        return
    fi

    local today
    today=$(date '+%b %e' 2>/dev/null || date '+%m月 %d')
    echo "今天的sudo:"
    grep "sudo" "$AUTHLOG" 2>/dev/null | grep "$today" | tail -15
    echo ""

    # 按用户统计
    echo "各用户sudo次数:"
    grep "sudo" "$AUTHLOG" 2>/dev/null | grep -oP 'USER=\K\w+' | sort | uniq -c | sort -rn | while read -r c u; do
        printf "  %s: %d次\n" "$u" "$c"
    done
}

# ============================================
# sudoers检查
# ============================================

trk_check_sudoers() {
    print_subtitle "sudoers配置"
    if [[ ! -f /etc/sudoers ]]; then
        echo "没有/etc/sudoers"
        return
    fi
    # 只看非注释行
    echo "有效配置行:"
    grep -v '^#' /etc/sudoers 2>/dev/null | grep -v '^$' | grep -v '^Defaults' | while read -r l; do
        echo "  $l"
    done

    # sudoers.d目录
    if [[ -d /etc/sudoers.d ]] && ls /etc/sudoers.d/* &>/dev/null 2>&1; then
        echo ""
        echo "sudoers.d/:"
        for f in /etc/sudoers.d/*; do
            [[ -f "$f" ]] && echo "  [$f]" && grep -v '^#' "$f" 2>/dev/null | grep -v '^$' | while read -r l; do echo "    $l"; done
        done
    fi
}

# ============================================
# 全报告
# ============================================

trk_run_full_report() {
    print_title "用户活动追踪报告"
    echo "时间: $(get_timestamp)    主机: $(hostname)"
    echo ""

    trk_show_logged_users
    echo ""
    trk_show_login_history
    echo ""
    trk_audit_failures
    echo ""
    trk_detect_brute_force
    echo ""
    trk_check_sudo_usage
    echo ""
    trk_check_sudoers
    echo ""
    print_separator "="
    log_msg "INFO" "用户追踪报告完成"
}

# 入口
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    case "${1:-full}" in
        full)     trk_run_full_report ;;
        users)    trk_show_logged_users ;;
        history)  trk_show_login_history ;;
        fail)     trk_audit_failures ;;
        brute)    trk_detect_brute_force ;;
        sudo)     trk_check_sudo_usage ;;
        sudoers)  trk_check_sudoers ;;
        *) echo "用法: $0 {full|users|history|fail|brute|sudo|sudoers}" ;;
    esac
fi
