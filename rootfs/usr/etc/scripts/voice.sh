#!/bin/sh
#
# 语音配置目录初始化 —— 被 /usr/script/boot_dsp_voice.sh 末尾 source 并调用 start_voice
#
# 相对原厂的改动：
#   1. [[ ]] -> [ ]：OpenWrt 的 /bin/sh 是 busybox ash，不保证开启 bash 的 [[ 扩展
#   2. 队列文件 / 默认 XML 的 cp 在原厂就已被注释掉（源不在 /usr/etc/alcatel），
#      这里照原样保留注释并标注原因，不擅自恢复 —— 恢复需要 cvp 侧确认文件清单
#
# ⚠ 本脚本**不启动** cvp_sip / cvp_megaco。
#   原厂就是把启动行注释掉的（tf原版与 merged-root 一致），
#   cvp 的实际拉起由 /etc/init.d/xg040-voice 按 Pots.Num 判断后交给 procd 托管。

init_voice_config()
{
	# 语音配置与运行时目录（/configs 是持久分区）
	[ -d /configs/alcatel ]        || mkdir -p /configs/alcatel
	[ -d /configs/alcatel/config ] || mkdir -p /configs/alcatel/config

	# 以下队列文件原厂已注释：/usr/etc/alcatel/config/ 在打包集中并不存在，
	# 取消注释只会得到一堆 cp 报错。需要时由 cvp 首次运行自行创建。
	#   cvp_ipc vd_cfg_ipc vd_vm_ipc vpp vpp_event vpp_omci_tmp
	#   omci omci_event trc_dbg DefaultVoIPConfig.xml
	:
}

start_voice()
{
	init_voice_config
	echo "====================@Voice inited@================="
}
