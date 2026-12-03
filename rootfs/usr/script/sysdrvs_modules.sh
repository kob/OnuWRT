#!/bin/sh
#add by zhangkai for sysdrivers modules

insmod lib/driver/vlanctl.ko
mknod /dev/vlanctl c 238 0

insmod /lib/driver/phy_driver.ko
insmod /lib/driver/kuser_monitor.ko

if [ "${1}x" != "00x" ];then
	insmod  /lib/modules/kigmp.ko
	mknod /dev/igmpdrv c 75 2
fi

#insmod /lib/driver/dpi_conntrackfc.ko
mknod /dev/dpi c 72 2

# [removed 2026-11-20] insmod /lib/driver/dpiplug.ko

# [removed 2026-11-20] echo "start insmod BDR_service" >/dev/null
# [removed 2026-11-20] insmod /lib/driver/BDR_service.ko

