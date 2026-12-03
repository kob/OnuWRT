#!/bin/sh

# [移植 2026-09-17] [[ ]] -> [ ]（immortal busybox ash 无 [[，会当命令执行后失败）
[ -f /configs/tr069_conf ] && rm -f /configs/tr069_conf
[ -d /configs/tr069_conf ] || mkdir -p /configs/tr069_conf
cp /usr/etc/tr069_conf/tr.conf /configs/tr069_conf/

