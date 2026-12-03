#!/bin/sh
# [移植 2026-09-17] G2 —— 原厂 usr/script/lan.sh 的替代（只建口，不建桥、不配 IP）
#
# 为什么会分家：
#   原厂 lan.sh = 建 br0 + 给 br0 配 192.168.1.1 + 建 eth*.0 + addif 进 br0。
#   用户定：LAN 走 immortal netifd（/etc/config/network 的 br-lan），禁原厂那套
#   -> 否则 br0 与 br-lan **同 IP 192.168.1.1**，且 S20 netifd 按 uci 抢 eth0，形成竞态。
#
# 但下面这部分不能一起禁掉：
#   eth1.0 / eth2.0 / eth3.0 是 **vlanctl.ko 硬件 VLAN 表** 的产物，不是 8021q，
#   netifd 建不出来（bridge vlan add 不更新硬件表）。没了它们 LAN 口不转发。
#   所以：桥 + IP + DHCP 归 netifd，建口归本脚本。
#
# 为什么不动 eth0：
#   eth0 是 2.5G 口（AN8811H），独立 MAC 直连 CPU、不走 GSW。
#   真机形态就是 eth0 **裸挂** 进 br-lan（UCI br-lan ports = eth0 eth1.0 eth2.0）。
#   若给 eth0 也建 eth0.0 并下 `--set-rxif eth0.0` 规则，untagged 包会被重定向到 eth0.0，
#   裸挂进 br-lan 的 eth0 反而收不到包 -> LAN 断。
#
# 板型差异（改这里）：XG-040G-MC = Lan.1(eth0,2.5G) + Lan.2/3/4(eth1/2/3,GE)。
#   其他板型若 LAN 口数量/编号不同，照 /usr/hwconfig 与 hcfgtool get Lan.N 调整。

[ -x /sbin/vlanctl ] || { echo "lan_vlanonly: vlanctl missing, skip" >&2; exit 0; }

# 建硬件 VLAN 口（untagged -> ethN.0）
for i in 1 2 3; do
	/sbin/vlanctl --if-create-name "eth$i" "eth$i.0"
	/sbin/vlanctl --if "eth$i" --rx --tags 0 --set-rxif "eth$i.0" --rule-append
done

# 接口模式：RG（家用网关）
# [移植 2026-09-18] eth0(2.5G, AN8811H) 裸挂进 netifd 的 br-lan，没有 vlanctl 硬件 VLAN 口，
#   对它 --set-if-mode-rg 必然失败（dmesg: Real Device eth0 has no VLAN Interfaces）。
#   用户定：eth0 全权交给 netifd -> 这里只对 eth1/2/3 设 RG。
for i in 1 2 3; do
	/sbin/vlanctl --if "eth$i" --set-if-mode-rg
done

# 拉起来（IP/桥由 netifd 负责，这里只保证口是 up 的）
# [移植 2026-09-18] eth0 保留在此只是提前 up，不建口不设 RG；
#   netifd 起来后会按 /etc/config/network 重新配置它（含 mtu/bridge）。
for i in 0 1 2 3; do
	ifconfig "eth$i" up 2>/dev/null
done
for i in 1 2 3; do
	ifconfig "eth$i.0" up 2>/dev/null
done

exit 0
