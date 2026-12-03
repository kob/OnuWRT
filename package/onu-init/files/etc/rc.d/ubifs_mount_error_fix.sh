#! /bin/sh


MOUNT_UBI0_0=0
MOUNT_UBI0_1=0
MOUNT_UBI0_2=0
mount -t ubifs -o sync ubi0_0 /opt/upt/apps
mount -t ubifs -o sync ubi0_1 /fhconf

LINUX_VERSION=`uname -r`
if [ "x$LINUX_VERSION" == "x6.6.23" ]
then
	mount -t ubifs -o sync ubi0_2 /fhbak
	mount -t ubifs -o ro,sync ubi1_0 /fhdata
fi

UBI0_0_INFO=`cat /proc/mounts | grep ubi0_0 | awk '{print $4}'`
UBI0_1_INFO=`cat /proc/mounts | grep ubi0_1 | awk '{print $4}'`
UBI0_2_INFO=`cat /proc/mounts | grep ubi0_2 | awk '{print $4}'`

if [ x"$UBI0_0_INFO" == x"" ] || [ "$UBI0_0_INFO" == "ro,sync,relatime,assert=read-only,ubi=0,vol=0" ];then
	READONLY=`touch /opt/upt/apps/test.txt >/dev/null 2>&1; echo $?`
	if [ "$READONLY" != "0" ];then
		MOUNT_UBI0_0=1
	fi
fi

if [ x"$UBI0_1_INFO" == x"" ] || [ "$UBI0_1_INFO" == "ro,sync,relatime,assert=read-only,ubi=0,vol=1" ];then
	READONLY=`touch /fhconf/test.txt >/dev/null 2>&1; echo $?`
	if [ "$READONLY" != "0" ];then
		MOUNT_UBI0_1=1
	fi
fi

if [ x"$UBI0_2_INFO" == x"" ] || [ "$UBI0_2_INFO" == "ro,sync,relatime,assert=read-only,ubi=0,vol=2" ];then
	READONLY=`touch /fhbak/test.txt >/dev/null 2>&1; echo $?`
	if [ "$READONLY" != "0" ];then
		MOUNT_UBI0_2=1
	fi
fi

if [ "$MOUNT_UBI0_1" != "0" ] && [ "$MOUNT_UBI0_2" != "0" ];then
	if [ ! -f /dev/ubi0 ];then
		mknod /dev/ubi0 c 250 0
	fi
	echo "ubi0_1 and ubi0_2  mount fail---"
	echo "ubi0_1 and ubi0_2  mount fail---" > /opt/upt/apps/ubifs_selffix.log
	echo "ubi0_1 and ubi0_2  mount fail---" >> /var/log/ubifs_selffix.log
	ubirmvol /dev/ubi0 -n 1
	ubirmvol /dev/ubi0 -n 2
	
	ubimkvol /dev/ubi0 -s 6448KiB -N userdata -n 1
	mount -t ubifs -o sync ubi0_1 /fhconf
	
	ubimkvol /dev/ubi0 -s 3348KiB -N fhbak -n 2
	mount -t ubifs -o sync ubi0_2 /fhbak

elif [ "$MOUNT_UBI0_2"  != "0" ];then
	UBI0_2_INFO=`cat /proc/mounts | grep ubi0_2 | awk '{print $4}'`
	if [ x"$UBI0_2_INFO" == x"" ] || [ "$UBI0_2_INFO" == "ro,sync,relatime,assert=read-only,ubi=0,vol=2" ];then
		if [ ! -f /dev/ubi0 ];then
            mknod /dev/ubi0 c 250 0
		fi
		echo "ubi0_2 mount fail---"
		echo "ubi0_2 mount fail---" > /fhconf/ubifs_selffix.log
		echo "ubi0_2 mount fail---" >> /var/log/ubifs_selffix.log
		ubirmvol /dev/ubi0 -n 2
		ubimkvol /dev/ubi0 -s 3348KiB -N fhbak -n 2
		mount -t ubifs -o sync ubi0_2 /fhbak
		cp -f /fhconf/usrconfig_conf /fhbak/usrconfig_conf_bak
		sync
	fi
elif [ "$MOUNT_UBI0_1" != "0" ];then
	UBI0_1_INFO=`cat /proc/mounts | grep ubi0_1 | awk '{print $4}'`
	if [ x"$UBI0_1_INFO" == x"" ] || [ "$UBI0_1_INFO" == "ro,sync,relatime,assert=read-only,ubi=0,vol=1" ];then
		if [ ! -f /dev/ubi0 ];then
			mknod /dev/ubi0 c 250 0
		fi
		echo "ubi0_1 mount fail---"
		echo "ubi0_1 mount fail---" > /fhbak/ubifs_selffix.log
		echo "ubi0_1 mount fail---" >> /var/log/ubifs_selffix.log
		ubirmvol /dev/ubi0 -n 1
		ubimkvol /dev/ubi0 -s 6448KiB -N userdata -n 1
		mount -t ubifs -o sync ubi0_1 /fhconf
		cp -f /fhbak/usrconfig_conf_bak /fhconf/usrconfig_conf
		sync
	fi
fi

#apps
if [ "$MOUNT_UBI0_0" != "0" ];then
	UBI0_0_INFO=`cat /proc/mounts | grep ubi0_0 | awk '{print $4}'`
	if [ x"$UBI0_0_INFO" == x"" ] || [ "$UBI0_0_INFO" == "ro,sync,relatime,assert=read-only,ubi=0,vol=0" ];then
		if [ ! -f /dev/ubi0 ];then
			mknod /dev/ubi0 c 250 0
		fi
		echo "ubi0_0 mount fail---"
		echo "ubi0_0 mount fail---" > /fhconf/ubifs_selffix.log
		echo "ubi0_0 mount fail---" >> /var/log/ubifs_selffix.log
		ubirmvol /dev/ubi0 -n 0
		ubimkvol /dev/ubi0 -s 91512KiB -N apps -n 0
		mount -t ubifs -o sync ubi0_0 /opt/upt/apps
		sync
	fi
fi
