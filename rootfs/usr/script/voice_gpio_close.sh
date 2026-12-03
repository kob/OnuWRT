#!/bin/sh
SLICTYPE=$(/sbin/ritool get SlicType |grep SlicType |awk '{print $2}')
echo "SLICTYPE is $SLICTYPE"

str="[LANTIQ32001],[PEF31001]"
result=$(echo $str | grep "$SLICTYPE")

if [ "$result" != "" ] ;then
	gpio_tool write 87 0
	echo "gpio_tool write 87 0"
else
        echo "SLICTYPE is not [LANTIQ32001/PEF31001]"
fi 
