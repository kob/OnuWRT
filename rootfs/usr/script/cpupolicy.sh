#!/bin/sh

#Wait for plugins, etc
sleep 60

BID=$(/sbin/ritool get BoardID | awk -F ':' '{print $2}')

if [ ! -e /usr/hwconfig/$BID/cpupolicy.conf ]; then
BID=$(/sbin/ritool get PartNumber | awk -F ':' '{print $2}')
fi

if [ -e /usr/hwconfig/$BID/cpupolicy.conf ]; then
	

for line in $(cat /usr/hwconfig/$BID/cpupolicy.conf)
do
    echo  "****$line***"
	type=$(echo $line | awk -F: '{print $1}'|sed s/[[:space:]]//g)
	name=$(echo $line | awk -F: '{print $2}'|sed s/[[:space:]]//g)
	mask=$(echo $line | awk -F: '{print $3}'|sed s/[[:space:]]//g)
	
	if [ "$mask" = "" ]; then
		continue
	fi
	echo "type=$type name=$name mask=$mask"
	if [ "$type" = "irq" ];then 
		digit_mask=`echo $mask | sed s/^0x//`
		if [ -f "/proc/irq/$name/smp_affinity" ]; then
			echo $digit_mask > /proc/irq/$name/smp_affinity
			if [ "$?" = "0" ] ;then
				echo "set IRQ $name = $mask ok"
			else
				echo "set IRQ $name = $mask failed"
			fi
		fi
	elif [ "$type" = "task" ];then
		PID=`pidof $name`
		if [ "$PID" == "" ]; then
			echo "can't find name $name"
			continue
		fi
		taskset -p $mask $PID
		if [ "$?" = "0" ] ;then
			echo "taskset $name = $mask ok"
		else
			echo "taskset $name = $mask failed"
		fi
	fi
	
done

fi
