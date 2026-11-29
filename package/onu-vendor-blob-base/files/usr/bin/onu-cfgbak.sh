#!/bin/sh
# [reserve-v1] cfg_backup：配置备份到 reserve(mtd5):fhbak UBI 卷
# 落点 /fhbak：reserve(6MB) 上的两个 2400KiB 卷之一（userdata/fhbak），
#              cfgbak.tgz + cfgbak.prev 轮换。
# 与旧版差异：
#   - 不再写 factory 尾部裸块（无 od / onu-mtdrw / MEMERASE 依赖，设备无 od）
#   - tar 包排除 /etc/shadow /etc/gshadow /etc/dropbear（隐私），仅保留可安全回灌的配置
#   - 回灌由 /etc/init.d/onu-cfgrestore 在 S20vendor-apps 之前条件触发
# 手动：onu-cfgbak.sh backup | restore | restore-check

BAK=/fhbak
CUR=$BAK/cfgbak.tgz
PREV=$BAK/cfgbak.prev
NEW=/tmp/.cfgbak.new
FLAG=/fhbak/.restore-request

# [v31] 不能全量备份 etc/config：不同包版本安装的配置文件集合不同，整目录
# 回灌会把旧插件的配置灌进当前镜像，造成 UCI 段/选项不被识别或与服务冲突。
# 只备份这些"可安全回灌的核心配置"（都是本固件定制用户态固有文件）：
#   - network/system/firewall/dropbear/luci/uhttpd/rpcd/ucitrack：转发与
#     管理面的核心 UCI，镜像与备份同构，回灌安全；
#   - onu / onu-66 / onu-net / onu-rps / onu-tuning / onu_mac：ONU 业务配置；
#   - mcastfix：组播修复；不备份 igmpproxy/xpon（随 ONU 模式由脚本重建）。
#   - zerotier：用户加入的网络/secret 属用户配置，需保留；ddns：装 ddns-scripts
#     后生成 /etc/config/ddns（未装时 tar 自动跳过），账号/域名配置需保留。
#   - 不备份 dhcp：装 AdGuard Home / smartdns / mosdns / passwall 等 DNS 插件后，
#     插件会改写 /etc/config/dhcp 的 dnsmasq 段（53 接管、分流、domain/srvrecord）。
#     回灌旧 dhcp 会覆盖插件配置导致 DNS 异常；/rom 自带默认 dhcp 足够回出厂态。
TARLIST="etc/config/network
	etc/config/system
	etc/config/firewall
	etc/config/dropbear
	etc/config/luci
	etc/config/uhttpd
	etc/config/rpcd
	etc/config/ucitrack
	etc/config/onu
	etc/config/onu-66
	etc/config/onu-net
	etc/config/onu-rps
	etc/config/onu-tuning
	etc/config/onu_mac
	etc/config/mcastfix
	etc/config/ddns
	etc/config/zerotier
	etc/lddla/bob.conf
	etc/lddla/ri.conf
	etc/passwd
	etc/group
	etc/shells
	etc/crontabs
	etc/rc.local
	etc/hosts
	etc/dnsmasq.conf
	etc/profile"

[ -d "$BAK" ] || mkdir -p "$BAK" 2>/dev/null
# busybox 无 mountpoint，用 /proc/mounts 判定
grep -q " $BAK " /proc/mounts 2>/dev/null || {
    echo "cfgbak: /fhbak not mounted (reserve UBI unavailable)"
    exit 1
}

make_tgz() {
    rm -f "$NEW"
    tar czf "$NEW" -C / $TARLIST 2>/dev/null
    [ -s "$NEW" ]
}

backup() {
    if ! make_tgz; then
        echo "cfgbak: tar failed"; rm -f "$NEW"; exit 1
    fi
    # 轮换：当前 -> prev，新包 -> 当前
    if [ -f "$CUR" ]; then
        cp "$CUR" "$PREV" 2>/dev/null && sync
    fi
    mv "$NEW" "$CUR" 2>/dev/null || { echo "cfgbak: write $CUR failed"; rm -f "$NEW"; exit 1; }
    sync
    echo "cfgbak: backup ok -> $CUR ($(wc -c < "$CUR") bytes)"
}

restore() {
    [ -s "$CUR" ] || { echo "cfgbak: no backup at $CUR"; exit 1; }
    if tar xzf "$CUR" -C / 2>/dev/null; then
        sync
        echo "cfgbak: restored from $CUR"
    else
        echo "cfgbak: restore failed"; exit 1
    fi
}

restore_check() {
    [ -s "$CUR" ] && tar tzf "$CUR" >/dev/null 2>&1 && echo "cfgbak: valid" \
        || echo "cfgbak: invalid or missing"
}

case "$1" in
    backup|'') backup ;;
    restore) restore ;;
    check)    restore_check ;;
    request-restore) touch "$FLAG" && echo "cfgbak: restore requested" ;;
    *) echo "usage: $0 [backup|restore|check|request-restore]"; exit 1 ;;
esac
