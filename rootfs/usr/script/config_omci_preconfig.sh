#!/bin/sh
#
# OMCI 预配置（开机把 ONT Capability 模板落到 /configs/omci/）
#
# [z71 2026-10-21] 补 /etc/omci 软链
#   原厂: buildcheck.sh 做 `mount --bind /configs/etc /etc` ⇒ /etc/omci = /configs/etc/omci
#   我方移植跳过 buildcheck.sh（它会盖掉 immortal 的真实 /etc）⇒ /etc/omci 不存在
#   ⇒ operator_data 的 copy_files() 里 `cp -f /etc/omci/... /configs/omci/...` 静默失败
#   ⇒ /configs/omci/ 空 ⇒ omciMgr 读不到 ALUONTCapability.cfg（ONT Capability 不上报）
#   这里补一条指向 /usr/etc/omci（原厂 5 个模板文件所在）的软链，把链路接回去。
#   ⚠ 幂等：/etc/omci 已存在（真实目录或有效软链）就不动。

echo "====================@load omci pre-config@================="

if [ ! -e /etc/omci ]; then
	if [ -d /usr/etc/omci ]; then
		ln -sfn /usr/etc/omci /etc/omci 2>/dev/null
		if [ -e /etc/omci ]; then
			echo "config_omci_preconfig: /etc/omci -> /usr/etc/omci (补链)"
		else
			echo "config_omci_preconfig: !! /etc/omci 建链失败 (/configs/omci 将为空)"
		fi
	else
		echo "config_omci_preconfig: !! /usr/etc/omci 不存在 (能力模板缺失)"
	fi
fi

. /usr/script/operator_data
copy_omci_cfg_files

# 落盘校验：/configs/omci 必须有能力模板，否则 omciMgr 拿不到 ONT Capability，
# OLT 会按最小模板放行（XGPON 上行受限）。
if [ -s /configs/omci/ALUONTCapability.cfg ]; then
	echo "config_omci_preconfig: OK /configs/omci/ALUONTCapability.cfg ($(wc -c < /configs/omci/ALUONTCapability.cfg) B)"
else
	echo "config_omci_preconfig: !! /configs/omci/ALUONTCapability.cfg 缺失或为空"
fi
