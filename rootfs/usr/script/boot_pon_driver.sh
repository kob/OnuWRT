#!/bin/sh

echo "insmod pon driver"
#/usr/etc/scripts/read_bosa_config_new.sh

GPIOPIN1=$(hcfgtool get Pon.TxDisable.Pin)
GPIOPIN2=$(hcfgtool get Pon.TxPowerEnable.Pin)
ACTIVE=$(hcfgtool get Pon.TxDisable.Active)
ACTIVE2=$(hcfgtool get Pon.TxPowerEnable.Active)
if [ "$GPIOPIN1" != "" -a "$GPIOPIN2" != "" ]; then
	insmod /lib/driver/mtk_txpd.ko tx_dis=$GPIOPIN1 enable=$ACTIVE txdis_init_val=$((! $ACTIVE ))  txpd=$GPIOPIN2 txpd_enable=$ACTIVE2 txpd_init_val=$ACTIVE2;
fi

if [ "$GPIOPIN1" == "" -a "$GPIOPIN2" != "" ]; then
	insmod /lib/driver/mtk_txpd.ko txpd=$GPIOPIN2 txpd_enable=$ACTIVE2 txpd_init_val=$((! $ACTIVE2 ));
fi

if [ "$GPIOPIN1" != "" -a "$GPIOPIN2" == "" ]; then
 	insmod /lib/driver/mtk_txpd.ko tx_dis=$GPIOPIN1 enable=$ACTIVE txdis_init_val=$((! $ACTIVE ));
fi
