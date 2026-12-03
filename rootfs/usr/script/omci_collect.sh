#!/bin/sh
echo ">>>>>>>>>>>>>>>>>>>>>>>>" > $1
top -n 1 >> $1 2> /dev/null
pkill -9 top 2> /dev/null
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
dmesg >> $1	2> /dev/null    
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
kill -l >> $1 2> /dev/null
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
ls /logs/core -al >> $1 2> /dev/null
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
ls /data/core -al >> $1 2> /dev/null
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
ls /configs -al >> $1 2> /dev/null
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
ps >> $1 2> /dev/null
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
cat /proc/cpu/alignment >> $1 2> /dev/null
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
cat /proc/cpuinfo >> $1 2> /dev/null
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
cat /proc/meminfo >> $1 2> /dev/null
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
cat /proc/stat >> $1 2> /dev/null
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
cat /proc/vmstat >> $1 2> /dev/null
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
free >> $1 2> /dev/null
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
date >> $1 2> /dev/null
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
uptime >> $1 2> /dev/null	   
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
ifconfig >> $1 2> /dev/null	   
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
cat /tmp/omci.log | tail -n 100 >> $1 2> /dev/null	
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
ls /logs/reboot >> $1 2> /dev/null	
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
cat /logs/reboot/crash_info >> $1 2> /dev/null	
echo ">>>>>>>>>>>>>>>>>>>>>>>>" >> $1
cat /logs/reboot/reboot.log | tail -n 30 >> $1 2> /dev/null	