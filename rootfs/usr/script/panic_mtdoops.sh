#! /bin/sh
#set -x .
OOPSMTD=`cat /proc/mtd |fgrep oopsfs | cut -d':' -f 1`
REBOOT_REASON=/proc/realtek/reboot_reason
REBOOT_LOG=/logs/reboot/reboot.log
CRASH_INFO=/logs/reboot/crash_info
DATA_CRASH_INFO=/data/info/crash_info
LOG_CRASH_INFO=/logs/crash_info
REBOOT_INFO=/logs/reboot/reboot_info
REBOOT_FLAG=/logs/reboot/rebootflag
REBOOT_LOG_SIZE_MAX=1048576
currentTime="Unsynchronized"
mtdoops_log()
{
	mtd_debug read /dev/$OOPSMTD 0 0x1 /logs/crash_info
	logs_buf=`hexdump /logs/crash_info |grep 0000000 |awk '{printf $2}'`

# Big-Endian and Little-Endian
	if [ x$logs_buf != x"ff00" -a x$logs_buf != x"00ff" ];then
		mtd_debug read /dev/$OOPSMTD 0 0x4000 /logs/crash_info
		#mv /data/logs /data/info/crash_info
		echo 2 > /logs/reboot/rebootflag
		mtd_debug erase /dev/$OOPSMTD 0 0x60000
	else
		rm -rf /logs/crash_info
	fi
	if [ -d /data/info  -a -e /logs/crash_info ]; then
        cp /logs/crash_info /data/info/crash_info
        #mv /data/logs /data/info/crash_info
	fi

	#dmesg -n8
	echo "insmod mtdoops ..."
	MTDDIR=`find /lib/ -name mtdoops.ko `
	insmod $MTDDIR mtddev=oopsfs record_size=0x6000	
#read
}

save_reboot_info()
{
	echo "{" > $REBOOT_INFO
	echo '"Time":"'$1'",' >> $REBOOT_INFO
	echo '"Source":"'$2'"' >> $REBOOT_INFO
	echo '}' >> $REBOOT_INFO

}

get_current_time()
{
	cur_date=`rwflashfiletool read /logs/time_record`
		
	if [ x"$cur_date" != x"" ];then
		currentTime=$cur_date
	else
		currentTime="Unsynchronized"
	fi
}
get_reboottime()
{
	if [ -e $LOG_CRASH_INFO ]; then
		    while read line
		    do
                line_file=`echo -e $line |grep " - Date:"`
                if [ x"$line_file" != x"" ]; then
					currentTime=${line_file#*Date:}
					break;                
				fi
		    done < $LOG_CRASH_INFO
			if [ x"$currentTime" == x"" ];then
				get_current_time
			fi
		else
			get_current_time
		fi
}

save_powerdown_log()
{
	echo "Time:[$currentTime] Reason:[Power]" >> $REBOOT_LOG
}

save_powerdown_rebootinfo()
{
	save_reboot_info "$currentTime" "Power"
}

save_panic_rebootinfo()
{
	save_reboot_info "$currentTime" "Exception"
}
save_panic_log()
{
	echo "Time:[$currentTime] Reason:[Panic]" >> $REBOOT_LOG	
}
save_watchdog_log()
{
	echo "Time:[$currentTime] Reason:[watchdog]" >> $REBOOT_LOG	
}

reboot_log()
{
	#
	# 0 -- Powerdown
	# 1 -- Reboot
	# 2 -- Exception
	#
	if [ -e $REBOOT_FLAG ]; then
		flag=`cat $REBOOT_FLAG`
	fi

	echo "0x1fb00080" > /proc/tc3162/reg_read
	reg_value=$(cat /proc/tc3162/reg_read)

	if [ $reg_value -ne "" ]; then
		###### power ######
		if [ $reg_value -eq "00010000" ]; then
			echo "reboot Reason: PowerDown ..."
			save_powerdown_log
			save_powerdown_rebootinfo
		fi
		
		###### watchdog ######
		if [ $reg_value -eq "80010000" -a x$flag != x'1' ] ;then
			if ! [ -e $LOG_CRASH_INFO ]; then
				echo "reboot Reason: watchdog ..."
				save_watchdog_log
				save_panic_rebootinfo
			fi
		fi
	else
		##### power ######
		if [ x$flag != x'1' -a x$flag != x'2' ]; then
			echo "reboot Reason: PowerDown ..."
			save_powerdown_log
			save_powerdown_rebootinfo
		fi
	fi
	
	###### panic ######	
	if [ x$flag == x'2' -a -z "$OOPSMTD"  -o -e $LOG_CRASH_INFO ]; then
		save_panic_log
		save_panic_rebootinfo
	fi
		
	/sbin/rebootinfo_power &
	echo 0 > /logs/reboot/rebootflag
}

if [ -z "$OOPSMTD" ]; then
	get_reboottime
	reboot_log
else
	mtdoops_log
	get_reboottime
	reboot_log
fi

if [ -e /logs/crash_info ];then
	mv /logs/crash_info /logs/reboot/crash_info
fi
if [ -e /logs/reboot/reboot_info ]; then
	cp /logs/reboot/reboot_info /data/info/reboot_source
	cp /logs/reboot/reboot_info /data/info/reboot_info
	mv /logs/reboot/reboot_info /logs/reboot/reboot_info_cur
fi
