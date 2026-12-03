#!/bin/sh
#add by zhangkai for sdk modules
BID=$1
OPID=$2
export PATH=${PATH}:/userfs/bin
echo "===========tune parmeter==========="
if [ "${OPID}" == "0000" ]; then
echo 8 > /proc/sys/kernel/printk
else
echo 4 > /proc/sys/kernel/printk
fi

echo 1 > /proc/sys/net/ipv4/ip_forward
echo 1 > /proc/sys/net/ipv4/tcp_syncookies
echo 2048 > /proc/sys/net/ipv4/tcp_max_tw_buckets
echo 8192 > /proc/sys/net/nf_conntrack_max
echo 1 >/proc/sys/net/ipv6/conf/all/forwarding
echo 6000 > /proc/sys/net/ipv6/neigh/default/gc_stale_time
#fix for continuous ping to WAN when change the routing mode
echo 3 > /proc/sys/net/netfilter/nf_conntrack_icmp_timeout 
echo 1 > /proc/sys/net/ipv4/conf/default/arp_filter 
echo 1 > /proc/sys/net/ipv4/conf/all/arp_filter 
#set ip Fragment cache limits to be 512K against kernel default 256K
echo 524288 > /proc/sys/net/ipv4/ipfrag_high_thresh

echo 0 > /proc/sys/net/ipv4/conf/all/accept_source_route
echo 0 > /proc/sys/net/ipv4/conf/default/accept_source_route
echo 0 > /proc/sys/net/ipv4/conf/all/accept_redirects
echo 0 > /proc/sys/net/ipv4/conf/default/accept_redirects
echo 0 > /proc/sys/net/ipv4/conf/all/secure_redirects
echo 0 > /proc/sys/net/ipv4/conf/default/secure_redirects


echo 0 > /proc/net/auto_clear_cache 
echo 0 > /proc/net/auto_kill_process
echo 30 > /proc/sys/kernel/panic
echo 4096 > /proc/net/skbmgr_hot_list_len
echo 16384 > /proc/net/skbmgr_4k_limit
echo 36384 > /proc/net/skbmgr_driver_max_skb
echo 20000 > /proc/net/skbmgr_limit
echo 500 > /proc/sys/net/core/netdev_max_backlog
echo 3 > /proc/sys/net/netfilter/nf_conntrack_esp_timeout 
 
echo "insmod eth driver" 
insmod /lib/modules/fe_core.ko
insmod /lib/modules/ifc.ko
insmod /lib/modules/qdma_lan.ko
insmod /lib/modules/dataspeed_limit.ko
insmod /lib/modules/eth.ko lan_itf=eth sep_itf=eth itf_start_idx=0 itf_num=4
insmod /lib/modules/eth_ephy.ko

echo "insmod hsgmii_lan"
insmod /lib/modules/hsgmii_lan.ko

ifconfig eth up
echo 1 > /proc/tc3162/vport_enable


if [ "${BID}" == "G140WTD" -o "${BID}" == "E140WTD" ]; then
echo active 21 0 >/proc/tc3162/gpio_output
fi


insmod /lib/modules/phy_10g.ko
insmod /lib/modules/qdma_wan.ko
insmod /lib/modules/xpon_10g.ko
insmod /lib/modules/ponvlan.ko
insmod /lib/modules/xpon_int.ko

ifconfig pon up
ifconfig omci up
echo "insmod hw_nat.ko"
# [★556 2026-11-04] 裸载（无参数）—— 用户拍板去掉 FOE_NUM=16。
#   依据：真机开机裸载 A/B 与带参同为 150M（★539，参数非带宽因素）；TF 原厂
#   z81 满速态即裸载（`insmod /lib/modules/hw_nat.ko` 无参数）；带宽杠杆是
#   routed WAN VOPI（★553，vlanctl --routed --wan-index N），不是表布局参数。
#   历史：2026-10-25 曾带 FOE_NUM=16 对齐 V120 preinit（EN7581 非 SHRINK 分支），
#   当时"裸载=>28M 天花板"的归因混杂了 bridge 型 WAN VOPI 根因，已更正（★553）。
#   时机注记仍有效：本脚本由 S19 xg040-vendor-boot 调起，早于 S20 network，
#   加载时硬件表干净。
insmod /lib/modules/hw_nat.ko
hw_nat -V 1
#set hw_nat life time
hw_nat -U 60 60 5 15

# FTP ALG nok[BBDPROD-47171] under SDK default setting hw_nat -N 3 
hw_nat -N 30
if [ $OPID == XXSA ]; then
    hw_nat -U 600 600 5 600
fi


echo "insmod bandwidth"
insmod /lib/modules/bandwidth.ko
echo 1 > /proc/tc3162/hwnat_bandwidth

# [移植 2026-09-17] br0 禁用（用户 2026-09-17 定）：LAN 桥改由 netifd 按
#   /etc/config/network 的 `config device 'br-lan'` 建（口 = eth0 eth1.0 eth2.0 eth3.0）。
#   原厂这一句会另建一个空 br0 —— 无端口无 IP，与 br-lan 不冲突，但原厂进程
#   （cfgmgr / xpon-app）可能往里加口，留下竞态面；而全树往 br0 加口的只有 lan.sh，
#   它已被 rcS L152 注释停用，故这里一并去掉，br0 不再出现。
#brctl addbr br0

# set GDMA1 long frame len as 1814(0x716) bytes for ALU02337613
#sys memwl bfb50514 0x0716003c
# set GDMA2 long frame len as 1810(0x712) bytes for ALU02337613
#sys memwl bfb51514 0x0712003c

#insmod /lib/modules/lro_wan.ko

#7581 - icmp ring11
qdmamgr_wan set rxratelimit value 11 1000
qdmamgr_lan set rxratelimit value 11 1000
#7581 - arp/dhcpv6 ring7
qdmamgr_wan set rxratelimit value 7 1000
qdmamgr_lan set rxratelimit value 7 1000
#7581 - icmpv6/igmp ring6
qdmamgr_wan set rxratelimit value 6 1000
qdmamgr_lan set rxratelimit value 6 1000
#7581 - broadcast ring8
qdmamgr_wan set rxratelimit value 8 1000
qdmamgr_lan set rxratelimit value 8 1000
#7581 - downstream TCP syn flood ring12
qdmamgr_wan set rxratelimit value 12 1000



# [z82 2026-11-03] 恢复数据环限速放开（★475/478：原厂只放开控制环 6/7/8/11/12=1000，
#   数据环保持默认下限，CPU punt 态下行大流被环限速掐死，实测放开 50M -> 150M+）。
#   仅写 qdmamgr rxratelimit，不碰 GDMA 寄存器/目的队列（★452 雷区不涉及）。
# [★553 2026-11-04 补注] ring 系列在 CPU 加速（punt）场景仍然必要，正式保留：
#   - offload 未绑定/绑定率低的形态（如 WAN 骑 bridge 型 VOPI），数据环限速直接
#     决定 punt 吞吐水位（50M -> 150M+ 的实测杠杆）；
#   - routed VOPI 满速态（硬件快路径扛流量，RXHWF:RXCPU ≈ 1040:1）此限速不构成
#     瓶颈 —— 但"不构成瓶颈"不等于"可以删"，固件要兼容两类场景。
#   回归判据：测速窗口内 CDMA1+2 RXHWF:RXCPU 应远大于 100:1（满速标准像 ★554）。
i=0
while [ $i -le 31 ]; do
	case $i in 6|7|8|11|12) ;; *)
		qdmamgr_wan set rxratelimit value $i 1000000
		qdmamgr_lan set rxratelimit value $i 1000000
	;; esac
	i=$((i + 1))
done
