#!/bin/sh

BID=$1
#check en7572 calibration file
if [ -e /usr/script/bosa_check_en7572_calibration_file.sh ]; then
	sh /usr/script/bosa_check_en7572_calibration_file.sh $BID
fi

echo "insmod en7572 driver"
insmod /lib/modules/en7572.ko

/usr/etc/scripts/bosa_load.sh
