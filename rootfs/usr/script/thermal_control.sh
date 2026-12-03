#!/bin/sh

cmd=$1

mkdir -p /var/ther

echo "thermal control start" > /var/ther/log

BID=$(/sbin/ritool get BoardID | awk -F ':' '{print $2}')

if [ -e /usr/hwconfig/$BID/ther.conf ]; then
	cp -f /usr/hwconfig/$BID/ther.conf /var/ther/conf
	[ -x /usr/script/thermal_wlan.sh ] && /usr/script/thermal_wlan.sh init &
	echo "ther.conf found, start thermal_wlan.sh" >> /var/ther/log
else
	echo "ther.conf not found" >> /var/ther/log
fi

if [ -e /usr/hwconfig/$BID/ther_plus.conf ]; then
	cp -f /usr/hwconfig/$BID/ther_plus.conf /var/ther/conf_plus
	/usr/script/thermal_plus.sh init &
	echo "ther_plus.conf found, start thermal_plus.sh" >> /var/ther/log
else
	echo "ther_plus.conf not found" >> /var/ther/log
fi
