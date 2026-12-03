#!/bin/bash
#called by /etc/init.d/rcS. used to clean boot fail counter.
[[ -d /configs/etc ]] || mkdir -p /configs/etc
[[ -d /configs/spc ]] || mkdir -p /configs/spc
mount --bind /configs/etc /etc

copy_etc_and_set_flag()
{
	echo "do etc update"
	touch /configs/rtscfg_usercfg 
	cp /usr/etc/* /configs/etc -rpf
	touch /configs/spc/firstboot_afterupgrade
	touch /configs/spc/firstboot_afterupgrade_spc
	cp /usr/etc/buildinfo /configs/buildinfo
}

diff /usr/etc/buildinfo /etc/buildinfo > /dev/null
if [ "$?" == "0" ];then
echo "/usr/etc/buildinfo == /etc/buildinfo"
else
echo "/usr/etc/buildinfo != /etc/buildinfo"
copy_etc_and_set_flag
fi

diff /usr/etc/buildinfo /configs/buildinfo > /dev/null
if [ "$?" == "0" ];then
echo "/usr/etc/buildinfo == /configs/buildinfo"
else
echo "/usr/etc/buildinfo != /configs/buildinfo"
copy_etc_and_set_flag
fi

if [ -f "/configs/restore_to_default_flag" ]; then
	echo "restore to default copy etc"
	cp /usr/etc/* /configs/etc -rpf
fi

#show active image version for tracking problems in future, add, 20121218
echo "check build date done"
