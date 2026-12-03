#!/bin/sh
#creat by asb yq

#Backup file list
BACKUP_FILE_LIST="configs/bosa/cfg.bob
				  configs/hgu_slid 	
				  configs/loidRecord.txt 	
				  configs/confignew.cfg 
				  configs/confignew.cfg.bak"

#How long the backup task will keep alive
ALIVE_TIME=300

#The interval for checking olt reg status during the alive time
INTERVAL=10

#Backup file name
COMPRESS_FILE=tmp/backup.tar.gz

#Backup dir name
BACKUP_DIR=tmp/backup

#Start block from mtd device
BLOCK_NO=0;

#mtd device
DEVICE_NAME=mtd1

cd /

system_key_file_backup()
{
 	echo "system_key_file_backup"
 	mkdir -p $BACKUP_DIR
 	for i in $BACKUP_FILE_LIST
	do
		echo $i
		tar -cpf - $i | tar -xpf - -C $BACKUP_DIR
	done
	tar -zcvf $COMPRESS_FILE $BACKUP_DIR
	restore_configs backup /$COMPRESS_FILE $BLOCK_NO $DEVICE_NAME
	if [ "$?" != "0" ] ;then
		echo "can not backup maybe file too big or no backup file"
	else
		echo "backup sucessfully"
	fi
	rm $BACKUP_DIR -rf
}

system_key_file_autobackup()
{
	
	restore_configs show /$COMPRESS_FILE $BLOCK_NO $DEVICE_NAME
	if [ "$?" != "0" ] ;then
		system_key_file_backup
		echo  "back up key file if no backup file "
		exit
	fi
	for j in `seq $ALIVE_TIME`
	do
		MINUTE=`expr $j % $INTERVAL`
		if [ $MINUTE -eq 0 ];then 
			OLT_REG_STATUS=$(cfgcli -g InternetGatewayDevice.X_CT-COM_UserInfo.X_ASB_COM_RegStatus | awk '{print $0}' | cut -d'=' -f2)
			echo "REG OLT STATUS $OLT_REG_STATUS"
			if [ $OLT_REG_STATUS -eq 1 ];then
				system_key_file_backup
				exit
			fi
		fi
		sleep 1
	done
	echo  "finished"
}

system_key_file_restore()
{
	touch /$COMPRESS_FILE
	restore_configs restore /$COMPRESS_FILE $BLOCK_NO $DEVICE_NAME
	if [ "$?" != "0" ] ;then
		echo "the backup file maybe broken or not exist!!!!"
	else
		tar -zxvf $COMPRESS_FILE 
		cp /$BACKUP_DIR/* / -rf
		echo "restore sucessfully"
	fi
}



if [ "$1" == "backup" ];then
	system_key_file_backup
elif [ "$1" == "restore" ];then
	system_key_file_restore
elif [ "$1" == "autobackup" ];then
	system_key_file_autobackup
elif [ "$1" == "clean" ];then
	restore_configs clean /$COMPRESS_FILE $BLOCK_NO $DEVICE_NAME
else
	echo "Usage: backup_restore [backup/restore]"
	echo "------backup file list------"
	echo $BACKUP_FILE_LIST
fi
