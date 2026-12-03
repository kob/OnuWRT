#!/bin/bash
# XG-040 SDK 主线更新 / 自研隔离工具
#
# 背景（用户挂起问题："源基于 ImmortalWrt 主线，怎么随主线更新但不破坏自研"）：
# SDK = 主线构建树 + 自研层。主线通过 5 个软链共享 /mnt/build2/immortalwrt24.10，
# 自研内容全部放在 SDK 自己的真实目录里，主线 git pull 冲不到。
#
# 三层结构：
#   [自研层] SDK 独立真实目录 —— 主线更新永久不动：
#     package/onu-*  package/luci-app-onu   （自研包 + vendor blob）
#     image/                                （打包脚本 + fixup + baseline + 版本戳源）
#     configs/xg040g.config                 （型号 seed）
#     target/linux/armsr/base-files/lib/upgrade/platform.sh  （web 升级自研）
#     package/network/config/netifd/patches/998/999-xg040*   （netifd 自研补丁）
#     include/kernel-6.6                    （内核锁 6.6.23 锚点）
#   [主线层] 软链 → /mnt/build2/immortalwrt24.10：
#     build_dir/ staging_dir/ toolchain/ tools/ dl/
#     主线 git pull 只更新这里；自研层不受影响。
#   [锚点层] 主线树内被工程改动的文件（内核锁/armsr config/内核补丁集）：
#     用 snapshot 记录 md5，主线 pull 后用 verify 确认未被冲掉；被冲掉则 restore。
#
# 用法：
#   sdk-mainline.sh verify     # 校验自研目录齐全 + 锚点 md5 一致
#   sdk-mainline.sh snapshot   # 重新记录锚点 md5（确认当前状态正确后执行）
#   sdk-mainline.sh status     # 打印主线树 HEAD / git status 摘要
#   sdk-mainline.sh pull       # 安全更新主线：先 verify 自研 → 显示待更新 → 需人工确认
#
set -e
SDK=$(cd "$(dirname "$0")/.." && pwd)
MAIN=/mnt/build2/immortalwrt24.10
ANCHOR=$SDK/image/mainline-anchors.md5

say() { echo "[sdk-mainline] $*"; }

# 自研目录/文件必须存在的清单
CUSTOM_PATHS="
package/onu-init
package/onu-mcast
package/onu-rpcd
package/onu-vendor-blob-base
package/onu-vendor-blob-common
package/onu-vendor-blob-xg040g
package/onu-vendor-blob-5585f
package/luci-app-onu
image/xg040-fixup
image/xg040-fixup/mount_root
image/xg040-fixup/firstboot
image/xg040-fixup/onu-config-restore
image/xg040-fixup/baseline
image/build-rootfs.sh
configs/xg040g.config
target/linux/armsr/base-files/lib/upgrade/platform.sh
package/network/config/netifd/patches/998-xg040-bridge-vlan-filtering-guard.patch
package/network/config/netifd/patches/999-xg040-vlan-adopt-and-parent-ifindex.patch
include/kernel-6.6
"

cmd_status() {
    say "MAIN tree: $MAIN"
    ( cd "$MAIN" && echo "  HEAD: $(git log -1 --oneline 2>/dev/null || echo 'not a git repo')" )
    say "MAIN git status summary:"
    ( cd "$MAIN" && git status --short 2>/dev/null | awk '{print $1}' | sort | uniq -c \
        | sed 's/^/  /' ) || say "  (none)"
    say "软链指向:"
    for l in build_dir staging_dir toolchain tools dl; do
        printf "  %-12s -> %s\n" "$l" "$(readlink "$SDK/$l" 2>/dev/null || echo 'NOT A SYMLINK')"
    done
}

cmd_verify() {
    say "=== verify 自研层 ==="
    local missing=0
    for p in $CUSTOM_PATHS; do
        if [ -e "$SDK/$p" ]; then
            printf "  OK   %s\n" "$p"
        else
            printf "  MISS %s\n" "$p"
            missing=$((missing+1))
        fi
    done
    [ "$missing" -eq 0 ] || { say "ERROR: $missing 自研路径缺失"; exit 1; }

    say "=== verify 锚点 md5 ==="
    if [ ! -f "$ANCHOR" ]; then
        say "WARN: 锚点文件不存在，先跑 snapshot"
        return 0
    fi
    local bad=0
    while read -r expect rel; do
        case "$expect" in \#*|'') continue ;; esac
        local f="$MAIN/$rel"
        if [ ! -e "$f" ]; then
            printf "  MISS %s\n" "$rel"; bad=$((bad+1)); continue
        fi
        local got
        if [ -d "$f" ]; then
            # 目录：与 snapshot 同算法（所有 .patch 拼接后算 md5）
            got=$(find "$f" -type f -name '*.patch' -print0 | sort -z | xargs -0 cat 2>/dev/null \
                  | md5sum | cut -d' ' -f1)
        else
            got=$(md5sum "$f" 2>/dev/null | cut -d' ' -f1)
        fi
        if [ "$got" = "$expect" ]; then
            printf "  OK   %s\n" "$rel"
        else
            printf "  DIFF %s (expect %s got %s)\n" "$rel" "$expect" "$got"
            bad=$((bad+1))
        fi
    done < "$ANCHOR"
    [ "$bad" -eq 0 ] || { say "ERROR: $bad 锚点与快照不符（主线更新可能冲掉了工程改动）"; exit 2; }
    say "VERIFY_OK: 自研层齐全 + 锚点一致"
}

cmd_snapshot() {
    say "记录主线树锚点 md5 -> $ANCHOR"
    {
        echo "# XG-040 主线锚点 md5（snapshot $(date +%Y-%m-%d)）"
        echo "# 主线 pull 后用 verify 比对；DIFF 表示工程改动被冲掉，需人工 restore"
        for rel in include/kernel-6.6 \
                   target/linux/armsr/Makefile \
                   target/linux/armsr/config-6.6 \
                   feeds.conf.default; do
            [ -f "$MAIN/$rel" ] && echo "$(md5sum "$MAIN/$rel" | cut -d' ' -f1)  $rel"
        done
        # patches-6.6 目录用文件清单 md5（目录内所有补丁内容拼起来算）
        if [ -d "$MAIN/target/linux/armsr/patches-6.6" ]; then
            local h
            h=$(find "$MAIN/target/linux/armsr/patches-6.6" -type f -name '*.patch' \
                -print0 | sort -z | xargs -0 cat 2>/dev/null | md5sum | cut -d' ' -f1)
            echo "$h  target/linux/armsr/patches-6.6"
        fi
    } > "$ANCHOR"
    say "snapshot 完成，共 $(grep -vc '^#' "$ANCHOR") 项"
    cat "$ANCHOR"
}

cmd_pull() {
    cmd_verify || { say "自研校验失败，拒绝 pull"; exit 1; }
    say "=== 主线更新（需人工确认，本脚本不自动 pull）==="
    say "当前主线 HEAD: $(cd "$MAIN" && git log -1 --oneline 2>/dev/null)"
    cmd_status
    say "请人工在 $MAIN 执行："
    say "  git fetch origin && git checkout openwrt-24.10 && git merge --ff-only origin/openwrt-24.10"
    say "更新后重新跑：sdk-mainline.sh verify"
    say "若锚点 DIFF：从 b04f245c39 恢复 kernel-6.6/generic/armsr（见 SDK_README 换源章节）"
    say "主线 pull 只动软链指向的目录；SDK 独立自研目录不受影响，无需重新 cp。"
}

case "${1:-verify}" in
    verify)   cmd_verify ;;
    snapshot) cmd_snapshot ;;
    status)   cmd_status ;;
    pull)     cmd_pull ;;
    *) echo "usage: $0 {verify|snapshot|status|pull}" >&2; exit 64 ;;
esac
