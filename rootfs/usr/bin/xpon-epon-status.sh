#!/bin/sh
# [2026-09-19] EPON 注册状态刷新（借鉴 eponok etc/init.d/xpon-app 的 refresh_epon_status）
# 产出 /tmp/epon_reg_auth_status —— xg040-ctl status 的 "MPCP:" 一行就是读它；
# 没有本守护时该文件不存在，status 只会显示 "未读取到"。
#
# MPCP 真值来源: 写 /proc/tc3162/tcci_cmd <- "epon statistic"，驱动把
#   "llidN sw mpcp state: M" 打进内核日志，M=8 即 REGISTERED。
#   （ct_getPonStat / ponmgr epon get llid 在 EPON 下均不可信，勿用。）
#
# [2026-09-26→27] ★ LOID 未配置：/configs/xg040_loid 为空时**不读驱动 MPCP**。
#   驱动层 MAC 会对 OLT discovery GATE 自动应答并拿到 LLID（与 LOID 无关），
#   照实写成「已注册」会让出厂/未开户状态的状态页误报「已注册（MPCP）」
#   —— 用户反复反馈的老问题。
#   [2026-09-27 z47 用户定案] LOID 空 ⇒ 系统什么都不做（loid-gate 已整体删除）；
#     本刷新器只负责**如实呈现**：LOID 未配置时统一写「未注册 (LOID 未配置)」，
#     不给 MPCP 结论。
INTERVAL=${1:-60}
LOIDF=/configs/xg040_loid
tmp=/tmp/epon_reg_auth_status.$$

log() { logger -t xpon-epon-status "$1"; }

while true; do
    mode=$(cat /proc/tc3162/sys_xpon_mode 2>/dev/null)
    case "$mode" in
        2|3|4|5|12)
            # [2026-09-27 z47] LOID 未配置**优先**：出厂态驱动层 MPCP 仍可能自行注册
            #   （与 LOID 无关），照实写「已注册」会让状态页误报 ⇒ 直接判未配置，
            #   跳过 dmesg 解析。
            _loid=$(cat "$LOIDF" 2>/dev/null | tr -d '\r\n\t ')
            if [ -z "$_loid" ]; then
                printf '未注册 (LOID 未配置)\n' >"$tmp"
                mv -f "$tmp" /tmp/epon_reg_auth_status
            else
                # [2026-09-24] 链路实时性纠正: 断链/无光时驱动未必重打 mpcp state:0,
                #   dmesg 历史会滞留"已注册" -> 状态页/CLI 误报。pon 网口 carrier=0 即无光/链路down,
                #   物理上不可能已注册, 直接判未注册并刷新文件, 跳过 dmesg 解析。
                _carrier=$(cat /sys/class/net/pon/carrier 2>/dev/null)
                if [ "$_carrier" = "0" ]; then
                    printf '未注册 (PON 无载波/链路down)\n' >"$tmp"
                    mv -f "$tmp" /tmp/epon_reg_auth_status
                else
                    printf 'epon statistic\n' > /proc/tc3162/tcci_cmd 2>/dev/null
                    sleep 1
                    mst=$(dmesg 2>/dev/null | sed -n 's/.*llid\([0-9][0-9]*\) sw mpcp state: *\([0-9][0-9]*\).*/\1 \2/p' | tail -1)
                    if [ -z "$mst" ]; then
                        printf '未注册 (驱动未上报 MPCP state)\n' >"$tmp"
                    elif [ "${mst#* }" = "8" ]; then
                        printf 'LLID%s 已注册 (MPCP state=8 REGISTERED)\n' "${mst%% *}" >"$tmp"
                    else
                        printf 'LLID%s 未注册 (MPCP state=%s)\n' "${mst%% *}" "${mst#* }" >"$tmp"
                    fi
                    mv -f "$tmp" /tmp/epon_reg_auth_status
                fi
            fi
            ;;
        *)
            rm -f "$tmp" /tmp/epon_reg_auth_status
            ;;
    esac
    sleep "$INTERVAL"
done
