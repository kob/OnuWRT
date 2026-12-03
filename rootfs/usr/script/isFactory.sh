#!/bin/sh

Pro_id=$(/sbin/ritool get Province |grep Province |awk '{print substr($2,10)}')
echo $Pro_id


#
# 0 = is factory
# 1 = is not factory
#
isFactoryMode()
{
	if [ "${Pro_id}x" = "00x" ];then 
		return 0
	else
		return 1
	fi
}
