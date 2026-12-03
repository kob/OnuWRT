#!/bin/sh


#get usb port num and process the copy of led.conf
# [移植 2026-09-18] USBNUM 由 rcS:38 `hcfgtool get Usb.Num` 取得并以 $1 传入
USBNUM=$1
echo "there is $USBNUM usb port on board"

#insmod usb drivers
if [ $USBNUM = "0" ] ;then
    echo "No USB port on board"
else
    echo "There is $USBNUM USB port no board, insmod USB drivers"

    # [移植 2026-09-18] xHCI host controller 是 **tf 内核 builtin**
    #   （解压内核后命中 xhci_plat_probe / econet,ecnt-xhci / airoha,arht-xhci2），
    #   不需要也不存在 xhci-hcd.ko；usbcore 同样是 builtin。别再取消下面两行注释。
    #insmod /lib/modules/usbhost/usbcore.ko
    #insmod /lib/modules/usbhost/xhci-hcd.ko

    insmod /lib/modules/usbhost/scsi_mod.ko
    #insmod /lib/modules/usbhost/scsi_wait_scan.ko        # 无此文件
    insmod /lib/modules/usbhost/sd_mod.ko
    #insmod /lib/modules/usbhost/nls_base.ko              # 无此文件
    insmod /lib/modules/usbhost/nls_cp936.ko
    insmod /lib/modules/usbhost/nls_utf8.ko
    # [2026-09-30 更正] FAT32/exFAT 早就 **builtin**，不再需要 fat.ko/vfat.ko：
    #   /proc/config.gz 实测 CONFIG_VFAT_FS=y / CONFIG_FAT_FS=y / CONFIG_EXFAT_FS=y，
    #   /proc/filesystems 里有 vfat / exfat / ntfs3。下面两行保持注释即可。
    #insmod /lib/modules/usbhost/fat.ko                   # builtin, 不需要
    #insmod /lib/modules/usbhost/vfat.ko                  # builtin, 不需要
    insmod /lib/modules/usbhost/fuse.ko
    insmod /lib/modules/usbhost/usb-storage.ko
    insmod /lib/driver/usb_protect.ko
    insmod /lib/modules/5.4.55/kernel/drivers/usb/class/usblp.ko
    #insmod lib/modules/3.18.21/usblp.ko

    # [novoice 2026-09-30] USB 网卡驱动（去语音版才提供 net/usb/*.ko；语音版无此目录 -> 整段跳过）
    #   本内核 CONFIG_USB_USBNET is not set（根本没编 usbnet 框架），这些件全部是
    #   厂商预编译件（kos 树取件，★178），vermagic 5.4.55 SMP mod_unload aarch64 与设备一致。
    #   ⛔ 不含 r8152 —— 缺 __kmalloc_node / kmem_cache_alloc_node / alloc_pages_current /
    #      acpi_evaluate_object 符号（本内核无 NUMA/ACPI），insmod 必失败。
    #   ⛔ 不含 pegasus —— 会让内核直接崩溃重启（.196 实测复现 2 次），严禁加回。
    #   ⛔ 不含 lan78xx —— 缺 of_node_put 符号，busybox insmod 静默返回 255 无输出，
    #      批量"输出为空=成功"判据会误判，勿加回。
    #   usbnet 是核心必须最先加载；zaurus 另依赖 cdc_ether。
    _UND=/lib/modules/5.4.55/kernel/drivers/net/usb
    if [ -d "$_UND" ]; then
        for _m in usbnet cdc_ether cdc_ncm cdc_subset ax88179_178a asix \
                  smsc95xx smsc75xx dm9601 mcs7830 sr9800 rtl8150 \
                  plusb net1080 zaurus; do
            insmod "$_UND/$_m.ko" 2>/dev/null
        done
    fi
fi
