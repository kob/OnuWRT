#!/bin/sh
#
# BOSA 光模块驱动加载分发器
#
# 调用链（pon-min 内的真实链路，2026-09-17 核实）：
#   usr/etc/init.d/rcS:82
#     -> /usr/script/boot_bosa.sh $BID
#          ├─ sh /usr/script/bosa_check_en7572_calibration_file.sh $BID
#          ├─ insmod /lib/modules/en7572.ko        <- SoC 侧 en7572 通用模块
#          └─ /usr/etc/scripts/bosa_load.sh        <- 本脚本
#
# ⚠ 本脚本**故意不带 init / rc.d 链接**：
#   上面这条链路已经调过一次，再挂一个 init 会造成第二次 insmod，
#   与原厂链路抢 /dev/bosa，激光驱动重复注册。
#   要重新加载请重跑 boot_bosa.sh，不要单独跑本脚本。
#
# ⚠ 早期注释里写的「vendor-xpon (S19) 调用」是 eponok 那套 rootfs 的情况，
#   pon-min 里没有 vendor-xpon，已更正为 rcS -> boot_bosa.sh。
#
# 机型适配：Bosa.Chip.Name 由 hcfgtool 提供，不写死机型。
#   支持的取值：en7572 / GN25L98 / GN28L95 / GN28L96 / ux3320 / Mtk
#   （这 5 个 ko 真机 /lib/driver 里确实存在，外加 Mtk 走 bob.mtk 不走 ko）
#   其余取值（含已移除的 en7571 / GN28L97 / Semtech / M2099）一律报错退出：
#   宁可不发光，也不能加载不匹配的驱动按错误曲线驱动激光。

SCRIPTS_DIR=/usr/etc/scripts
. "$SCRIPTS_DIR/bosa_common.sh"

BID=$(vrun /sbin/ritool get BoardID    | awk -F ':' '{print $2}')
PN=$( vrun /sbin/ritool get PartNumber | awk -F ':' '{print $2}')
BOSA_TYPE=$(vget Bosa.Chip.Name)

# hcfg 读不到时的兜底：MD 机型实测 hcfg 默认值就是 en7572。
# 注意 vget 已内联 LD_LIBRARY_PATH，正常情况下不会走到这里；
# 走到这里说明 hcfg.ko 没起来或 hcfgtool 缺失 —— 仍然按 en7572 兜底并告警。
if [ -z "$BOSA_TYPE" ]; then
	echo "bosa: WARN hcfg Bosa.Chip.Name empty, fallback to en7572"
	BOSA_TYPE=en7572
fi

echo "bosa: card $BID $PN use bosa $BOSA_TYPE"

# 保存 bosa 校准数据的目录（原厂 20120420 xufugo 加的）
if [ ! -d /configs/bosa ]; then
	rm -rf /configs/bosa
	mkdir -p /configs/bosa
	chmod g+w /configs/bosa 2>/dev/null
	chgrp wheel /configs/bosa 2>/dev/null
fi

# ⚠ 已移除的分支（用户 2026-09-17 决定）：en7571 / gn28l97 / semetech
#   这三个芯片的 ko 在 tf原版 / merged-root / 真机 /lib/driver 里**全部不存在**
#   （真机只有 6 个：en7572 gn25l98 gn28l95 gn28l96 m02180 ux3320），
#   留着只会让 hcfg 真读到这些值时给出误导性的"正在加载"输出。
#   现在这些值会落到下面的 *) 分支，明确报错退出。
case "$BOSA_TYPE" in
	Mtk)		chip_type=mtk;		command -v bob.mtk >/dev/null 2>&1 && bob.mtk init \
						|| echo "bosa: bob.mtk not available" ;;
	GN25L98)	chip_type=gn25l98;	. "$SCRIPTS_DIR/bosa_load.gn25l98.sh" ;;
	GN28L96)	chip_type=gn28l96;	. "$SCRIPTS_DIR/bosa_load.gn28l96.sh" ;;
	GN28L95)	chip_type=gn28l95;	. "$SCRIPTS_DIR/bosa_load.gn28l95.sh" ;;
	ux3320)		chip_type=ux3320;	. "$SCRIPTS_DIR/bosa_load.ux3320.sh" ;;
	en7572)		chip_type=en7572;	. "$SCRIPTS_DIR/bosa_load.en7572.sh" ;;
	M2099)
		# 原厂分支指向 bosa_load.M2099.sh，但该文件在 tf原版 / merged-root /
		# 真机 /lib/driver 里**全都不存在**（旧平台遗留）。
		# 保留分支只为留痕：明确报错退出，绝不回退到别的芯片驱动 ——
		# 加载不匹配的 BOSA 驱动会按错误曲线驱动激光，有打坏光模块的风险。
		echo "bosa: ERROR Bosa.Chip.Name=M2099 but bosa_load.M2099.sh does not exist"
		echo "bosa: ERROR refusing to load a substitute driver, abort"
		exit 1
		;;
	*)
		echo "bosa: ERROR unknown bosa type '$BOSA_TYPE', nothing loaded"
		exit 1
		;;
esac

exit 0
