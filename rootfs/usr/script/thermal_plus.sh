#!/bin/sh

cmd=$1
var=$2
var2=$3
var3=$4

wifi_num=$(/sbin/hcfgtool get Wifi.Num)
pots_num=$(/sbin/hcfgtool get Pots.Num)
lan1_type=$(/sbin/hcfgtool get Lan.1.Port.Type)

if [ ! -d "/var/ther" ]; then
	mkdir -p /var/ther
fi

BID=$(/sbin/ritool get BoardID | awk -F ':' '{print $2}')
if [ -e /var/ther/conf_plus ]; then
	echo "/var/ther/conf_plus found" >> /var/ther/log
else
	echo "/var/ther/conf_plus not found, try to copy from hwconfig ther_plus.conf" >> /var/ther/log
	if [ -e /usr/hwconfig/$BID/ther_plus.conf ]; then
		cp -f /usr/hwconfig/$BID/ther_plus.conf /var/ther/conf_plus
		echo "ther_plus.conf found" >> /var/ther/log
	else
		echo "ther_plus.conf not found, exit" >> /var/ther/log
		exit 1
	fi
fi

echo "thermal plus start" >> /var/ther/log

ther_conf_file_path="/var/ther/conf_plus"

plan_id=$(grep plan0 $ther_conf_file_path | awk '{print $1}')
max=$(grep plan0 $ther_conf_file_path | awk '{print $2}')
high=$(grep plan0 $ther_conf_file_path | awk '{print $3}')
low=$(grep plan0 $ther_conf_file_path | awk '{print $4}')
npu_off=$(grep plan0 $ther_conf_file_path | awk '{print $5}')
lan1_to_1g=$(grep plan0 $ther_conf_file_path | awk '{print $6}')
voip_current=$(grep plan0 $ther_conf_file_path | awk '{print $7}')
net_driver_cap=$(grep plan0 $ther_conf_file_path | awk '{print $8}')

npu_off_status=0
lan1_to_1g_status=0
voip_current_status=0
net_driver_cap_status=0

echo "thermal control running in $plan_id" >> /var/ther/log
echo "read config: max=$max high=$high low=$low npu_off=$npu_off lan1_to_1g=$lan1_to_1g voip_current=$voip_current net_driver_cap=$net_driver_cap" >> /var/ther/log
if [ "$npu_off" != "0" -a "$wifi_num" != "0" ]; then
	npu_off=0
	echo "wifi num is not 0, npu can not be off" >> /var/ther/log
fi
if [ "$voip_current" != "0" -a "$pots_num" = "0" ]; then
	voip_current=0
	echo "pots num is 0, voip_current can not be down" >> /var/ther/log
fi
if [ "$lan1_to_1g" != "0" -a "$lan1_type" != "GE2.5" ]; then
	lan1_to_1g=0
	echo "lan1 not support 2.5g, lan1_to_1g can not be set" >> /var/ther/log
fi
set_lan1_to_1g()
{
	oflt phy mode set 1 1000 auto
}

set_lan1_to_25g()
{
	oflt phy mode set 1 auto auto
}

set_voip_current_low()
{
	cvpcli gvhw setLoopCurrent 1 12
}

set_voip_current_normal()
{
	cvpcli gvhw setLoopCurrent 1 22
}

set_net_driver_cap_low()
{
	echo "tce emiiw 10 1e 5c 4444" > /proc/tc3162/tcci_cmd
	echo "tce emiiw 11 1e 5c 4444" > /proc/tc3162/tcci_cmd
	echo "tce emiiw 12 1e 5c 4444" > /proc/tc3162/tcci_cmd
	echo "tce miiw 10 23 b0" > /proc/tc3162/tcci_cmd
	echo "tce emiiw 10 1e 3e 0" > /proc/tc3162/tcci_cmd
	echo "tce miiw 11 23 b0" > /proc/tc3162/tcci_cmd
	echo "tce emiiw 11 1e 3e 0" > /proc/tc3162/tcci_cmd
	echo "tce miiw 12 23 b0" > /proc/tc3162/tcci_cmd
	echo "tce emiiw 12 1e 3e 0" > /proc/tc3162/tcci_cmd
	echo "tce miiw 10 0 1200" > /proc/tc3162/tcci_cmd
	echo "tce miiw 11 0 1200" > /proc/tc3162/tcci_cmd
	echo "tce miiw 12 0 1200" > /proc/tc3162/tcci_cmd
}

set_net_driver_cap_normal()
{
	echo "tce emiiw 10 1e 5c 7777" > /proc/tc3162/tcci_cmd
	echo "tce emiiw 11 1e 5c 7777" > /proc/tc3162/tcci_cmd
	echo "tce emiiw 12 1e 5c 7777" > /proc/tc3162/tcci_cmd
	echo "tce miiw 10 23 b0" > /proc/tc3162/tcci_cmd
	echo "tce emiiw 10 1e 3e 0" > /proc/tc3162/tcci_cmd
	echo "tce miiw 11 23 b0" > /proc/tc3162/tcci_cmd
	echo "tce emiiw 11 1e 3e 0" > /proc/tc3162/tcci_cmd
	echo "tce miiw 12 23 b0" > /proc/tc3162/tcci_cmd
	echo "tce emiiw 12 1e 3e 0" > /proc/tc3162/tcci_cmd
	echo "tce miiw 10 0 1200" > /proc/tc3162/tcci_cmd
	echo "tce miiw 11 0 1200" > /proc/tc3162/tcci_cmd
	echo "tce miiw 12 0 1200" > /proc/tc3162/tcci_cmd
}

set_npu_off()
{
	sys memwl 0x1ec06004 0x0
	sys memwl 0x1ec06000 0x0
	sys memwl 0x1ec06000 0x1
	sys memwl 0x1EC06008 0x000001ff
	sys memwl 0x1fa201E4 0xFFFFFFEF
	sys memwl 0x1fa201EC 0xFFEFFFFF
	sys memwl 0x1FA20204 0xFFFF8FFF
	sys memwl 0x1fa201fc 0x7
}
if [ "$cmd" = "init" ]; then
	echo 0 > /var/ther/dbg_plus
	echo "thermal control in dormancy" > /var/ther/status_plus
	if [ -z "$2" ]; then  
	  sleep 24h 
	else  
	  sleep "$var"
	fi 
	echo "thermal control in first check status" > /var/ther/status_plus	  
	temp_bosa=$(bob ddm | grep temperature | sed -n 's/.*:\([-0-9.]*\).*/\1/p')		
	while [ $(awk "BEGIN {print ($temp_bosa < $high) ? 1 : 0}") -eq 1 ]
	do
		sleep 30
		temp_bosa=$(bob ddm | grep temperature | sed -n 's/.*:\([-0-9.]*\).*/\1/p')					
		echo "temp_bosa = $temp_bosa" >> /var/ther/log
	done
	if [ -z "$3" ]; then  
		echo "high temp warning, thermal control will begin after 30 minutes" > /var/ther/status_plus
		sleep 30m 
	else
		echo "high temp warning, thermal control will begin after $var2" > /var/ther/status_plus		
		sleep "$var2"
	fi
	date >> /var/ther/status_plus
	echo "status:npu_off_status:$npu_off_status lan1_to_1g_status:$lan1_to_1g_status voip_current_status=$voip_current_status net_driver_cap_status=$net_driver_cap_status" >> /var/ther/status_plus
	if [ "$npu_off" = "1" ]; then
		echo "npu_off flag on, npu closed" >> /var/ther/log	
		set_npu_off
		npu_off_status=1
	fi		
	if [ "$lan1_to_1g" = "1" ]; then		
		set_lan1_to_1g  
		lan1_to_1g_status=1
	fi
	if [ "$voip_current" = "1" ]; then
		set_voip_current_low
		voip_current_status=1
	fi
	if [ "$net_driver_cap" = "1" ]; then
		set_net_driver_cap_low
		net_driver_cap_status=1
	fi
	if [ -z "$4" ]; then  
		sleep 6h
	else		
		sleep "$var3"
	fi

	while true
	do
		debug=$(cat /var/ther/dbg_plus)		
		temp_bosa=$(bob ddm | grep temperature | sed -n 's/.*:\([-0-9.]*\).*/\1/p')	
		if [ $(awk "BEGIN {print ($temp_bosa < $low) ? 1 : 0}") -eq 1 ]; then
			if [ "$lan1_to_1g_status" = "1" ]; then
				set_lan1_to_25g  
				lan1_to_1g_status=0
			fi
			if [ "$voip_current_status" = "1" ]; then
				set_voip_current_normal
				voip_current_status=0
			fi
			if [ "$net_driver_cap_status" = "1" ]; then
				set_net_driver_cap_normal
				net_driver_cap_status=0
			fi
		fi
		if [ $(awk "BEGIN {print ($temp_bosa > $high) ? 1 : 0}") -eq 1 ]; then
			if [ "$lan1_to_1g" = "1" -a "$lan1_to_1g_status" = "0" ]; then
				set_lan1_to_1g 
				lan1_to_1g_status=1
			fi
			if [ "$voip_current" = "1" -a "$voip_current_status" = "0" ]; then
				set_voip_current_low
				voip_current_status=1
			fi
			if [ "$net_driver_cap" = "1" -a "$net_driver_cap_status" = "0" ]; then
				set_net_driver_cap_low
				net_driver_cap_status=1
			fi
			date >> /var/ther/status_plus
			echo "status:npu_off_status:$npu_off_status lan1_to_1g_status:$lan1_to_1g_status voip_current_status=$voip_current_status net_driver_cap_status=$net_driver_cap_status" >> /var/ther/status_plus			
			if [ -z "$4" ]; then  
				sleep 6h
			else		
				sleep "$var3"
			fi
		fi	
		if [ "$debug" = "1" ]; then
			date >> /var/ther/log
			echo "status:npu_off_status:$npu_off_status lan1_to_1g_status:$lan1_to_1g_status voip_current_status=$voip_current_status net_driver_cap_status=$net_driver_cap_status"
			echo "status:npu_off_status:$npu_off_status lan1_to_1g_status:$lan1_to_1g_status voip_current_status=$voip_current_status net_driver_cap_status=$net_driver_cap_status" >> /var/ther/log			
			echo "temp_bosa = $temp_bosa"
			echo "temp_bosa = $temp_bosa" >> /var/ther/log
		fi	
		sleep 30
	done
elif [ "$cmd" = "readtemp" ]; then
	bob ddm | grep temperature | sed -n 's/.*:\([-0-9.]*\).*/\1/p'
fi

