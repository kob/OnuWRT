#!/bin/sh

help()
{
	echo "usage: $0 trx<tx|rx> prbs_level<0|1|7|23|31> clock<1|2>"
}

if [ ! $# -eq 2 -a $# != 3 -a $# != 4 ]; then
	help;
fi

trx=$1
mode=$2
prbs_level=$3
clock=$4
#formate echo tx_pattern <enable> <pattern> <clock> >/proc/pon_phy/debug
#enable on:1 off:0
#pattern 0=PRBS7,1=PRBS23,2=PRBS31,3=USER_CONFIG
#clock 0:undefined 1:local 2:downstream(OLT)
if [ "$trx" = "tx" ]; then

	if [ "$clock" == "1" ]; then
		clock=1
	else
		clock=2
	fi
	case "$mode" in
	"0")
		echo tx_pattern 0 > /proc/pon_phy/debug
		echo int 0 > /proc/pon_phy/debug
		;;
	"1")
		if [ "$prbs_level" == "7" ]; then
			echo tx_pattern 1 0 $clock > /proc/pon_phy/debug
			echo int 1 0 > /proc/pon_phy/debug
		elif [ "$prbs_level" == "23" ]; then
			echo tx_pattern 1 1 $clock > /proc/pon_phy/debug
			echo int 1 0 > /proc/pon_phy/debug
		elif [ "$prbs_level" == "31" ]; then
			echo tx_pattern 1 2 $clock > /proc/pon_phy/debug
			echo int 1 0 > /proc/pon_phy/debug
		else
			#default bob ftx 1 prbs31
			echo tx_pattern 1 2 $clock > /proc/pon_phy/debug
			echo int 1 0 > /proc/pon_phy/debug
		fi
		;;	
	esac
elif [ "$trx" = "ttx" ]; then
	if [ "$mode" == "1" ]; then
		echo rogue 1 > /proc/pon_phy/debug
	elif [ "$mode" == "0" ]; then
		echo rogue 0 > /proc/pon_phy/debug
	fi	
elif [ "$trx" = "rx" ]; then
	#for prbs rx, do nothing 
	echo "do nothing";
fi