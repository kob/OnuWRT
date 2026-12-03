#! /bin/sh
#set -x .
if [ ! -d /logs/reboot ]; then
mkdir -p /logs/reboot
fi

#reboot_filename=`cat /usr/preconfig/rebootinfo.cfg  | awk '{printf "%s", $1}'`

#if [ x"$reboot_filename" == x"" ]; then
reboot_filename='/logs/reboot/reboot_info'
#if [ ! -e /logs/apps/info ] ; then
#mkdir -p /logs/apps/info/
#fi
#fi

if [ ! -d /data/info ] ; then
mkdir -p /data/info
fi

if [ -e /logs/reboot/reboot_info -a -d /data/info ]; then
	cp /logs/reboot/reboot_info /data/info/reboot_info
	mv /logs/reboot/reboot_info /logs/reboot/reboot_info_cur
fi
