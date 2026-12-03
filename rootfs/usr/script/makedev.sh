#!/bin/sh
#creat by asb yq

#for convenience, collect all the used device node num here:
#1 2 3 4 5 10 14 15 31 50 60 65 75 77 81 88 89 90 92 93 108 110 111 118 119 120 123 124 145 160 168 180 188 
#200 210 211 212 215 216 217 218 219 190 220 221 222 226 230 231 232 234 235 238 240 242 248 250

PROFILE_CFG=/userfs/profile.cfg
if [ -f $PROFILE_CFG ] ; then
    . $PROFILE_CFG
fi
mkdir /dev/pts
mkdir /dev/shm
#for NSB APP
/usr/script/mknod2.sh /dev/null c 1 3 
/usr/script/mknod2.sh /dev/full c 1 7
/usr/script/mknod2.sh /dev/kmem c 1 2
/usr/script/mknod2.sh /dev/mem c 1 1
/usr/script/mknod2.sh /dev/port c 1 4
/usr/script/mknod2.sh /dev/ram0 c 1 0
/usr/script/mknod2.sh /dev/ram1 c 1 1
/usr/script/mknod2.sh /dev/random c 1 8
/usr/script/mknod2.sh /dev/mixer c 14 0
/usr/script/mknod2.sh /dev/klog c 15 0
/usr/script/mknod2.sh /dev/ri_drv c 60 0
/usr/script/mknod2.sh /dev/hcfg c 218 0
/usr/script/mknod2.sh /dev/board_dev c 219 0
/usr/script/mknod2.sh /dev/powerstatus c 65 0
/usr/script/mknod2.sh /dev/hwWatchdog c 118 0
/usr/script/mknod2.sh /dev/pcmshim0 c 217 0
/usr/script/mknod2.sh /dev/bcmvlan c 238 0
/usr/script/mknod2.sh /dev/fcache c 242 0
#for MTK SDK
/usr/script/mknod2.sh /dev/console c 4 64
/usr/script/mknod2.sh /dev/gpio c 10 123
/usr/script/mknod2.sh /dev/button_driver c 77 0
/usr/script/mknod2.sh /dev/klpd c 88 2
/usr/script/mknod2.sh /dev/cslac c 92 0
/usr/script/mknod2.sh /dev/dxs c 93 0
/usr/script/mknod2.sh /dev/led c 211 0
/usr/script/mknod2.sh /dev/phy_adpt c 212 0
/usr/script/mknod2.sh /dev/i2c-0 c 89 0
/usr/script/mknod2.sh /dev/gpio_mgr_drv c 50 1

echo $TCSUPPORT_PORTBIND
if [ "$TCSUPPORT_PORTBIND" != "" ] ;then
/usr/script/mknod2.sh /dev/pmap c 200 0
fi
if [ "$TCSUPPORT_QOS" != "" ] ;then
/usr/script/mknod2.sh /dev/qostype c 111 2
fi
if [ "$TCSUPPORT_PON_VLAN" != "" ] ;then
/usr/script/mknod2.sh /dev/ponvlan c 215 0
fi
if [ "$TCSUPPORT_PON_MAC_FILTER" != "" ] ;then
/usr/script/mknod2.sh /dev/ponmacfilter c 216 0
fi
/usr/script/mknod2.sh /dev/vdsp c 232 0
/usr/script/mknod2.sh /dev/slic c 231 0
if [ "$TCSUPPORT_CT_SIMCARD_SEPARATION" != "" ] ;then
/usr/script/mknod2.sh /dev/simcard c 168 0
fi
/usr/script/mknod2.sh /dev/mtd b 31 0
/usr/script/mknod2.sh /dev/mtd0 c 90 0
/usr/script/mknod2.sh /dev/mtd1 c 90 2
/usr/script/mknod2.sh /dev/mtd2 c 90 4
/usr/script/mknod2.sh /dev/mtd3 c 90 6
/usr/script/mknod2.sh /dev/mtd4 c 90 8
/usr/script/mknod2.sh /dev/mtd5 c 90 10
/usr/script/mknod2.sh /dev/mtd6 c 90 12
/usr/script/mknod2.sh /dev/mtd7 c 90 14
/usr/script/mknod2.sh /dev/mtd8 c 90 16
/usr/script/mknod2.sh /dev/mtd9 c 90 18
/usr/script/mknod2.sh /dev/mtd10 c 90 20
/usr/script/mknod2.sh /dev/mtd11 c 90 22
/usr/script/mknod2.sh /dev/mtd12 c 90 24
/usr/script/mknod2.sh /dev/mtdblock0 b 31 0
/usr/script/mknod2.sh /dev/mtdblock1 b 31 1
/usr/script/mknod2.sh /dev/mtdblock2 b 31 2
/usr/script/mknod2.sh /dev/mtdblock3 b 31 3
/usr/script/mknod2.sh /dev/mtdblock4 b 31 4
/usr/script/mknod2.sh /dev/mtdblock5 b 31 5
/usr/script/mknod2.sh /dev/mtdblock6 b 31 6
/usr/script/mknod2.sh /dev/mtdblock7 b 31 7
/usr/script/mknod2.sh /dev/mtdblock8 b 31 8
/usr/script/mknod2.sh /dev/mtdblock9 b 31 9
/usr/script/mknod2.sh /dev/mtdblock10 b 31 10
/usr/script/mknod2.sh /dev/mtdblock11 b 31 11
/usr/script/mknod2.sh /dev/mtdblock12 b 31 12
/usr/script/mknod2.sh /dev/null c 1 3
/usr/script/mknod2.sh /dev/ppp c 108 0
/usr/script/mknod2.sh /dev/ptmx c 5 2
/usr/script/mknod2.sh /dev/ptyp0 c 2 0
/usr/script/mknod2.sh /dev/ptyp1 c 2 1
/usr/script/mknod2.sh /dev/ptyp2 c 2 2
/usr/script/mknod2.sh /dev/tty c 5 0
/usr/script/mknod2.sh /dev/tty0 c 4 0
/usr/script/mknod2.sh /dev/ttyp0 c 3 0
/usr/script/mknod2.sh /dev/ttyp1 c 3 1
/usr/script/mknod2.sh /dev/ttyp2 c 3 2
/usr/script/mknod2.sh /dev/ttyS0 c 4 64
if [ "$TCSUPPORT_UART2" != "" ] ;then
/usr/script/mknod2.sh /dev/ttyS20 c 4 65
fi
/usr/script/mknod2.sh /dev/urandom c 1 9
/usr/script/mknod2.sh /dev/watchdog c 10 130
/usr/script/mknod2.sh /dev/zero c 1 5
if [ "$TCSUPPORT_FON" != "" ] ;then
/usr/script/mknod2.sh /dev/tun c 10 200
fi
if [ "$TCSUPPORT_USB_NTFS" != "" ] ;then
/usr/script/mknod2.sh /dev/fuse c 10 229
mkdir /dev/misc
/usr/script/mknod2.sh /dev/misc/fuse c 10 229
fi
mkdir /dev/usb
if [ "$TCSUPPORT_USB_3G_DONGLE" != "" ] ;then
/usr/script/mknod2.sh /dev/ttyUSB0 c 188 0
/usr/script/mknod2.sh /dev/ttyUSB1 c 188 1
/usr/script/mknod2.sh /dev/ttyUSB2 c 188 2
/usr/script/mknod2.sh /dev/ttyUSB3 c 188 3
/usr/script/mknod2.sh /dev/ttyUSB4 c 188 4
fi
if [ "$TCSUPPORT_USB_PRINTER_SERVER" != "" ] ;then	
/usr/script/mknod2.sh /dev/usb/lp0 c 180 0
chmod 666 /dev/usb/lp0
fi
if [ "$TCSUPPORT_USB_CAMERA" != "" ] ;then
/usr/script/mknod2.sh /dev/usb/video0 c 81 0
chmod 666 /dev/usb/video0
ln -s /dev/usb/video0 /dev/video0
fi

if [ "$TCSUPPORT_CT_BUTTONDETECT" != "" ] ;then
/usr/script/mknod2.sh /dev/led_button c 248 0
fi
if [ "$TCSUPPORT_CT_ACCESSLIMIT" != "" ] ;then
/usr/script/mknod2.sh /dev/accesslimit c 123 0
fi
if [ "$TCSUPPORT_CT_URL_FILTER" != "" ] ;then
/usr/script/mknod2.sh /dev/urlfilter c 124 0
fi
if [ "$TCSUPPORT_CT" != "" ] ;then
if [ "$TCSUPPORT_SYSLOG" != "" ] ;then
ln -s /tmp/log /dev/log
fi
else
if [ "$TCSUPPORT_SYSLOG" != "" ] ;then
ln -s /var/log/log /dev/log
fi
fi

if [ "$TCSUPPORT_VOIP" != "" ] ;then
/usr/script/mknod2.sh /dev/AclDsp c 234 0
/usr/script/mknod2.sh /dev/FxsDrv c 235 0
fi
if [ "$TCSUPPORT_RA_HWNAT" != "" ] ;then
/usr/script/mknod2.sh /dev/hwnat0 c 220 0
/usr/script/mknod2.sh /dev/acl0 c 230 0
/usr/script/mknod2.sh /dev/ac0 c 240 0
/usr/script/mknod2.sh /dev/mtr0 c 250 0
fi
if [ "$TCSUPPORT_QDMA_BUFMGR" != "" ] ;then
/usr/script/mknod2.sh /dev/qdma_lan c 119 0
/usr/script/mknod2.sh /dev/qdma_wan c 120 0
fi

if [ "$TCSUPPORT_IFC_EN" != "" ] ;then
/usr/script/mknod2.sh /dev/ifc c 241 0
fi

/usr/script/mknod2.sh /dev/fe c 226 0
if [ "$TCSUPPORT_PONMGR" != "" ] ;then
/usr/script/mknod2.sh /dev/pon c 190 0
fi
if [ "$TCSUPPORT_WAN_EPON" != "" ] ;then
/usr/script/mknod2.sh /dev/epon_mac c 221 0
fi
/usr/script/mknod2.sh /dev/xponmap c 210 0
/usr/script/mknod2.sh /dev/cpu_interrupt c 224 0
/usr/script/mknod2.sh /dev/capdev c 222 0
