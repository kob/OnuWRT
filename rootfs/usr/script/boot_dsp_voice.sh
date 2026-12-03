#!/bin/sh
#
# 语音 DSP / SLIC 驱动加载 + 核心绑核
# 调用方：/etc/init.d/xg040-voice  start_service（原厂由 rcS:169 调用）
#         参数顺序 <isFactoryResult> <SLICTYPE> <SOCTYPE> <POTS>
#
# [移植 2026-09-17] 在 immortal 上的三处适配（原厂写法在目标上会失效）：
#   1. 尾部 `source /usr/etc/scripts/voice.sh` → 改为 POSIX 的 `.`。
#      immortal 的 /bin/sh 是 busybox ash(0ac47fc2…)，未编入 bash 兼容的 source 关键字
#      （原厂 busybox 50602134… 有，所以原厂能跑）。`.` 两边都能跑。
#   2. `taskset -p 0x8 $(pidof X)` → 改为 `pin 0x8 $(pidof X)`。
#      immortal 的 busybox 没有 taskset applet，pon-min 也未提供替代实现：
#      唯一可用来源是 eponok 的 busybox，但它是 glibc 版、需要 /lib/libgcc_s.so.1，
#      而 immortal 有 195 个二进制依赖该路径 —— 覆盖它会砸掉整个用户态，故不带。
#      绑核是语音时延优化、不是功能前提，所以「有则绑、无则静默跳过」。
#   3. start_voice 加存在性判断，voice.sh 缺失时不再报 "not found"。
#
# 注意：本脚本自身按 POTS 自闸；xg040-voice 已在更外层按 hcfgtool Pots.Num 判过一次。

isFactoryResult=$1
SLICTYPE=$2
SOCTYPE=$3
echo "$SLICTYPE"
echo "$SOCTYPE"

POTS=$4
echo "$POTS"

# 绑核封装（见文件头说明 2）
pin() {
	command -v taskset >/dev/null 2>&1 || return 0
	taskset -p "$@"
}

if [ "$POTS" = "1" ] ;then

echo "MTK DSP support"
    insmod /lib/modules/sys_mod.ko
    insmod /lib/modules/DSPCore.ko	
    insmod /lib/modules/pcm1.ko
    insmod /lib/modules/lec.ko
    insmod /lib/modules/spi.ko 
if [ "$SLICTYPE" = "[PEF31001]" ] ;then
    echo "slic3_sep for PEF31001"
    insmod /lib/modules/fxs3.ko seperate=1 typeSep="CSI" fxsNum=1 fxoNum=0 devNumSep=1 pcm1ChNum=1 pcm2ChNum=0 useDspCid=1
else
    echo "slic3_sep for not PEF31001"
    insmod /lib/modules/fxs3.ko seperate=1 typeSep="CSI" fxsNum=1 fxoNum=0 devNumSep=1 pcm1ChNum=1 pcm2ChNum=0
fi
    insmod /lib/modules/ksocket.ko
    insmod /lib/modules/ortp.ko
    insmod /lib/modules/acodec_x.ko
    insmod /lib/modules/foip.ko
    insmod /lib/modules/ovdsp.ko
if [ $isFactoryResult = 1 ];then
    insmod /lib/modules/pcmDump.ko
fi
    usleep 50000

#if [ "$SLICTYPE" = "LANTIQ32001" ] ;then
if [ "$SLICTYPE" = "LANTIQ32001" -o "$SLICTYPE" = "[PEF31001]" -o "$SLICTYPE" = "LANTIQ32001IB12" -o "$SLICTYPE" = "[PEF31001IB12]" ] ;then
    insmod /lib/modules/lantiq/drv_ifxos.ko
    insmod /lib/modules/lantiq/drv_tapi.ko
	if [ "$SLICTYPE" = "LANTIQ32001IB12" -o "$SLICTYPE" = "[PEF31001IB12]" ] ;then
        insmod /lib/modules/lantiq/drv_dxs.ko major=93 dcdc_type="IB12"
	else
	    insmod /lib/modules/lantiq/drv_dxs.ko major=93
	fi
    if [ "$SOCTYPE" = "ONU_SOC_MTK_7526" ] ;then
		echo "31" > /proc/spi/csiResetGpio
	elif [ "$SOCTYPE" = "ONU_SOC_MTK_7521" ] ;then
		echo "30" > /proc/spi/csiResetGpio
  elif [ "$SOCTYPE" = "ONU_SOC_MTK_7526FCU" ] ;then
      echo "31" > /proc/spi/csiResetGpio
	fi
elif [ "$SLICTYPE" = "LE9641" ] ;then
    insmod /lib/modules/VP9641.ko devNum=1 lineNumPerDev=1
fi

    #sleep 1
    #bind PCM1 to CPU3
    echo 8 > /proc/irq/135/smp_affinity
    pin 0x8 `pidof fxs_task`
    pin 0x8 `pidof cid_task`
    pin 0x8 `pidof pcmreinit_task`
    
    usleep 1000
    pin 0x8 `pidof TAPItimers`
    pin 0x8 `pidof TAPIevents`
    pin 0x8 `pidof TAPIdxs_int`    
    
    #shut down the DSP autogain for megaco t38 fax
    #Fix T38 issue
    #/bin/echo "1 18 -12 0" > /proc/fxs/autogain
else
    echo "POTS number is 0, not start voice"
fi

# [移植 2026-09-17] source -> .（见文件头说明 1）
[ -f /usr/etc/scripts/voice.sh ] && . /usr/etc/scripts/voice.sh

echo "====================@Voice starting@================="
# [移植 2026-09-17] voice.sh 缺失时 start_voice 未定义，加存在性判断（见文件头说明 3）
command -v start_voice >/dev/null 2>&1 && start_voice
