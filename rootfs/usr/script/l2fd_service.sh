#!/bin/sh

L2FD_CONF="/configs/spc/dbg/l2fd.conf"
if [ -f $L2FD_CONF ]; then
	l2fd_conf=`cat $L2FD_CONF`
	if [ $l2fd_conf = "off" ]; then
		exit 255;
	fi
fi

if [ -f /lib/modules/asb_l2fdsrvm.ko ]; then
	insmod /lib/modules/asb_l2fdsrvm.ko
fi

exit 0
