#!/bin/sh

TCSUPPORT_ETHER_8811=$1

PHYReset_GPIO=$(hcfgtool get Phy.Reset.Pin)
PHYReset_value=$(hcfgtool get Phy.Reset.Active)
if [ "$TCSUPPORT_ETHER_8811" != "" ]; then
    echo "an8811 start"
    if [ "$PHYReset_GPIO" != "" ];then
        echo "reset 8811"
        echo active $PHYReset_GPIO $PHYReset_value > /proc/tc3162/gpio_output
        sleep 0.1
        echo active $PHYReset_GPIO $((! $PHYReset_value)) > /proc/tc3162/gpio_output
    fi

    echo "check if dts of mdio-bus exist"
    if [ ! -d "/proc/device-tree/mdio-bus/" ]; then
        echo "Error! please check the device tree file, whether mdio-bus is added"
    fi

    echo "insmode mdio_arht.ko"
    insmod /lib/modules/mdio_arht.ko

    echo "insmod 8811_bbu_api.ko"
    insmod /lib/modules/air_en8811h.ko
	insmod /lib/modules/8811_bbu_api.ko
    echo "an8811 end"
fi
