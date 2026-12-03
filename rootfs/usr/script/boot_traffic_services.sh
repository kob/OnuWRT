#!/bin/sh

op_id=$1
echo $op_id

insmod /lib/driver/asb_parentctl.ko
mknod /dev/parentctl c 110 0

#add by yjia001
# [移植 2026-09-17] 原厂此处是 bash 专有语法；immortal 的 /bin/sh 是 busybox ash v1.33.2，
#   未编入 ASH_BASH_COMPAT（实测：immortal busybox 无 "not in a function or sourced script"
#   特征串，原厂 busybox v1.16.0 有）：
#     sub_op=${op_id:2}   -> ash 报 "bad substitution" 并【终止整个脚本】，
#                            导致本文件后面 3 个 ko（app_filter_mgr / app_route_mgr /
#                            app_vpn_mgr）全部不加载。
#     [[ a = b -o c = d ]] -> ash 无 [[，会被当命令执行后失败。
#   改为 POSIX 的 case 模式：?? 精确匹配两个字符，与 "${op_id:2}" 取"第 3 字符起恰好
#   2 字符"等价（长度 != 4 的 op_id 在原写法下同样不匹配）。
case "$op_id" in
??cx|??XC)
    insmod /lib/driver/asb_tm.ko
    mknod /dev/traffic_mirror c 145 0
    ;;
esac

mknod /dev/app_filter c 246 0
# [removed 2026-11-20] insmod /lib/driver/app_filter_mgr.ko

mknod /dev/app_route c 133 0
# [removed 2026-11-20] insmod /lib/driver/app_route_mgr.ko

mknod /dev/app_vpn c 139 0
# [removed 2026-11-20] insmod /lib/driver/app_vpn_mgr.ko
