#! /bin/sh
#this mknod wrapper is for samba bug #7651(https://bugzilla.samba.org/show_bug.cgi?id=7651)
#because some of our member's home directory location is at cifs
# [移植 2026-09-17] immortal 的 /dev 是内核 devtmpfs，节点已由内核建好且权限正确
# （/dev/null 是 666、/dev/console 是 5:1 …）。原逻辑会 rm -f 后按厂商表重建，
# 把权限统一改成 644、并把 /dev/console 改成 4:64 —— 所以改为「已存在就跳过」，
# 只补 devtmpfs 没有的厂商节点。原厂 /dev 是空 tmpfs，什么都不存在，行为与原来一致。
if [ -e $1 ]; then
	exit 0
fi
if [ $2 = "c" ];then
	mknod -m 644 $@
	[ -c $1 ] && exit 0 || echo "$1 create faild!";exit 1;
elif [ $2 = "b" ];then
	mknod -m 644 $@
	[ -b $1 ] && exit 0 || echo "$1 create faild!";exit 1;
else
	mknod -m 644 $@ 
fi
