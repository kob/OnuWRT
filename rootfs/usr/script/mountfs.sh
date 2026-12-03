#!/bin/sh
#add by yq for mount ubifs
#PEB size: 131072 bytes (128 KiB), LEB size: 126976 bytes
#ubi disk size  = available logical eraseblocks * LEB size ,pls use ubinfo -d 1/2/3 to show ubi info 

#Traditional file systems like ext2 can easily calculate amount of free space. 
#The calculation is usually quite precise and users are accustomed to this. However, 
#the situation is very different in UBIFS - it cannot really report precise amount of free space which confuses users. 
#Instead, it reports minimum amount of free space, which usually less than the real amount. 
#Sometimes the mistake may be very high. For example, UBIFS may report (via the statfs() system call) that there is no free space, 
#but one would still be able to write quite a lot.
#so the real storage capability is decided by the file which how much be compressed
#for example:a file which have a high compression ratio ,the configs and logs can store 2.47M at most 
#opposite ,can store 15.3M .

UBI_TOOL_DIR=/opt/mtdtools
UBI_SYS_DIR=/sys/class/ubi
REMOUNT_CONFIG_COUNT_FILE=/logs/configs_remount_count
REMOUNT_DATA_COUNT_FILE=/logs/data_remount_count

op_id=$1
echo $op_id
check_volume_size()
{
	if [ -d "${UBI_SYS_DIR}/ubi${1}" -a -d "${UBI_SYS_DIR}/ubi${1}_0" ]; then
		partition_avail_ebs=$(cat ${UBI_SYS_DIR}/ubi${1}/avail_eraseblocks)
		volume_reserved_ebs=$(cat ${UBI_SYS_DIR}/ubi${1}_0/reserved_ebs)
		echo "avail_ebs=$partition_avail_ebs"
		echo "reserved_ebs=$volume_reserved_ebs"
	
		if [ $partition_avail_ebs -ne 0 -a $partition_avail_ebs -gt 0 ];then
			let "volume_reserved_ebs_max = $partition_avail_ebs + $volume_reserved_ebs"
			echo "volume 0 not use the max ebs ,so resize it to $volume_reserved_ebs_max"
			${UBI_TOOL_DIR}/ubirsvol /dev/ubi${1} -n 0 -S $volume_reserved_ebs_max
		fi
	fi
}

init_ubi_partition()
{
	echo "init ubi partition"
	${UBI_TOOL_DIR}/ubidetach -m ${1}
	${UBI_TOOL_DIR}/ubiformat /dev/mtd${1} -y
	${UBI_TOOL_DIR}/ubiattach /dev/ubi_ctrl -m ${1} -d ${2}
	mdev -s
	${UBI_TOOL_DIR}/ubimkvol /dev/ubi${2} -m -N ${3}
	mdev -s
}

#mount logs and start syslogd klogd 
mdev -s
/opt/mtdtools/ubiattach /dev/ubi_ctrl -m 15 -d 2
mdev -s

mount -t ubifs /dev/ubi2_0  /logs
if [ "$?" != "0" ] ;then
	init_ubi_partition 15 2 logs
	check_volume_size 2
	mount -t ubifs /dev/ubi2_0  /logs	
fi

# [移植 2026-09-17] 日志轮转/清理由 OpenWrt 负责
#source /usr/script/del_large_files.sh logs 2 90

# [移植 2026-09-17] syslog 由 OpenWrt logd 接管
#if [ -x /usr/script/syslog_boot.sh ]; then
#	source /usr/script/syslog_boot.sh
#else
#	echo "/usr/script/syslog_boot.sh not exist."
#fi

mdev -s
/opt/mtdtools/ubiattach /dev/ubi_ctrl -m 10 -d 1
/opt/mtdtools/ubiattach /dev/ubi_ctrl -m 13 -d 3
mdev -s

#mount configs ,database and bosa in this disk,if mount failed try mount 3 times
mount -t ubifs /dev/ubi1_0  /configs
if [ "$?" != "0" ] ;then
	if [ "$op_id" != "0000" ] ;then
	if [ ! -f "$REMOUNT_CONFIG_COUNT_FILE" ]; then
		echo 1 > $REMOUNT_CONFIG_COUNT_FILE
		if [ "$?" == "0" ] ;then
			#save_log "reboot try to remount 1 time"
			sync
			reboot
			exit
		fi
	else
		REMOUNT_COUNT=$(cat $REMOUNT_CONFIG_COUNT_FILE)
		#echo "old remount count = $REMOUNT_COUNT"
		if [ $REMOUNT_COUNT -ge 1 -a $REMOUNT_COUNT -le 2 ];then 
			INCREASE_COUNT=`expr $REMOUNT_COUNT + 1`
			echo $INCREASE_COUNT > $REMOUNT_CONFIG_COUNT_FILE
			if [ "$?" == "0" ] ;then
				#save_log "reboot try to remount $INCREASE_COUNT times"
				sync
				reboot
				exit
			fi
		elif [ $REMOUNT_COUNT -eq 3 ];then 
			#save_log "already remount configs 3 times "
			echo "already remount configs 3 times "
		fi
	fi
	fi
	init_ubi_partition 10 1 configs
	check_volume_size 1
	mount -t ubifs /dev/ubi1_0  /configs
else
	if [ -f "$REMOUNT_CONFIG_COUNT_FILE" ]; then
		rm $REMOUNT_CONFIG_COUNT_FILE -rf
	fi
fi

# [移植 2026-09-17] 日志轮转/清理由 OpenWrt 负责
#source /usr/script/del_large_files.sh configs 2 98

mount -t ubifs /dev/ubi3_0  /opt/upt/apps
if [ "$?" != "0" ] ;then
	init_ubi_partition 13 3 apps
	check_volume_size 3
	mount -t ubifs /dev/ubi3_0  /opt/upt/apps
fi
mount --bind /opt/upt/apps /data
