#!/bin/sh
# [onu] PON 进程启动 —— 决策逻辑逐字对齐 5855F 原版 start_pon_process.sh：
#   pon_mode 来自 uci -c /var get deviceinfo.pon_mode.value（onu-pon-mode 已覆盖实际值=2）
#   分支: 7=拔插 uplink / -1=LAN / 0|2|3=fhoam / 其余=fhomci
#   LOID: 仅 cp /fhconf/register_config_ok -> /var/loid_info，其余交 fhoam 自己读。
# 以下为 musl 底座兼容层（原版 glibc 原生环境不需要）：
#   2) ubus.sock 软链：厂商 libfhubus 硬编码 /var/run/ubus.sock
# [2026-11-24] PON 进程统一由 S22(onu-pon-chain, procd) 托管；
#   其它调用者(如 sysmgr 守护)一律拒绝, 防止绕开 procd 再拉一份 fhoam/fhomci。
if [ -z "$ONU_PON_ALLOW_LEGACY" ]; then
    logger -t onu-pon "start_pon_process.sh disabled (owned by S22/onu-pon-chain)"
    exit 0
fi
export PATH=/fhrom/fhshell:/userfs/bin:/fhrom/bin:/usr/bin:/bin:/sbin

mkdir -p /var/run/ubus
ln -sfn /var/run/ubus/ubus.sock /var/run/ubus.sock 2>/dev/null
_i=0
while [ ! -S /var/run/ubus/ubus.sock ] && [ $_i -lt 30 ]; do
    sleep 0.1
    _i=$((_i + 1))
done

ponmode=$(/sbin/uci -c /var get deviceinfo.pon_mode.value)

if [ -f /fhconf/register_config_ok ]; then
    cp /fhconf/register_config_ok /var/loid_info
fi

# ponmode=7 表示拔插式上联（FTTR 主网关），重启生效
if [ "$ponmode" = "7" ]; then
    uplinkmode=$(/sbin/uci -c /var get deviceinfo.uplink_mode.value)
    if [ "$uplinkmode" = "0" ] || [ "$uplinkmode" = "2" ] || [ "$uplinkmode" = "3" ]; then
        glibc-run /fhrom/bin/fhoam &
    elif [ "$uplinkmode" = "1" ] || [ "$uplinkmode" = "4" ] || [ "$uplinkmode" = "5" ]; then
        glibc-run /fhrom/bin/fhomci &
    else
        # uplinkmode 6-10 不启 fhomci/fhoam，用 gpio54 打开 txpower
        glibc-run kdrv_debug gpio write 54 0
    fi
elif [ "$ponmode" = "-1" ]; then
    echo "LAN not need fhomci and fhoam" > /var/process.log
    return 0
elif [ "$ponmode" = "0" ] || [ "$ponmode" = "2" ] || [ "$ponmode" = "3" ]; then
    glibc-run /fhrom/bin/fhoam &
else
    glibc-run /fhrom/bin/fhomci &
fi
