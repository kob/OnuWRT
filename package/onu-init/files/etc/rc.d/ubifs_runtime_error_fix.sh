#! /bin/sh

if [ -f /fhconf/ubi_repair_info ];then
	file="/fhconf/ubi_repair_info"
	log_content=`cat $file`

	if [ ! -f /dev/ubi0 ];then
		mknod /dev/ubi0 c 250 0
		ls -l /dev/ubi*
	fi
	if [ $log_content == "fhbak_ro_error" ];then
		#/fhbak and usrconfig_conf_bak fix
		umount /fhbak
		ubirmvol /dev/ubi0 -n 2
		ubimkvol /dev/ubi0 -s 3348KiB -N fhbak -n 2
		echo "ubi0_2 runtime error---"
		echo "ubi0_2 runtime error---" > /opt/upt/apps/ubifs_selffix.log
		echo "ubi0_2 runtime error---" >> /var/log/ubifs_selffix.log
		sleep 1
		mount -t ubifs -o sync ubi0_2 /fhbak
		cp -f /fhconf/usrconfig_conf /fhbak/usrconfig_conf_bak
		rm -f $file
		sync
	elif [ $log_content == "apps_ro_error" ];then
		#/opt/upt/apps fix, no usrconfig_conf fix
		umount /opt/upt/apps
		ubirmvol /dev/ubi0 -n 0
		ubimkvol /dev/ubi0 -s 91512KiB -N apps -n 0
		echo "ubi0_0 runtime error---"
		echo "ubi0_0 runtime error---" > /fhconf/ubifs_selffix.log
		echo "ubi0_0 runtime error---" >> /var/log/ubifs_selffix.log
		sleep 1
		mount -t ubifs -o sync ubi0_0 /opt/upt/apps
		rm -f $file
		sync
	fi
else
	echo "=== no need to repair fhbak or apps ubi vol ==="
fi

#/fhconf and usrconfig_conf fix
if [ -f /fhbak/ubi_repair_info ];then
	file="/fhbak/ubi_repair_info"
	log_content=`cat $file`

	if [ ! -f /dev/ubi0 ];then
		mknod /dev/ubi0 c 250 0
		ls -l /dev/ubi*
	fi
	if [ $log_content != "fhconf_ro_error" ];then
		exit
	fi
	umount /fhconf
	ubirmvol /dev/ubi0 -n 1
	ubimkvol /dev/ubi0 -s 6448KiB -N userdata -n 1
	echo "ubi0_1 runtime error---"
	echo "ubi0_1 runtime error---" > /opt/upt/apps/ubifs_selffix.log
	echo "ubi0_1 runtime error---" >> /var/log/ubifs_selffix.log
	sleep 1
	mount -t ubifs -o sync ubi0_1 /fhconf
	cp -f /fhbak/usrconfig_conf_bak /fhconf/usrconfig_conf
	rm -f $file
	sync
else 
	echo "=== no need to repair fhconf ubi vol ==="
fi
