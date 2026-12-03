#!/bin/sh
serialToTelnet on
echo "int 1 0 >/proc/pon_phy/debug"
echo int 1 0 >/proc/pon_phy/debug
sleep 1
echo "pma_reset >/proc/pon_phy/debug"
echo pma_reset >/proc/pon_phy/debug
sleep 1
echo "bob ttx 1"
bob ttx 1
echo "pma_init >/proc/pon_phy/debug"
echo pma_init >/proc/pon_phy/debug
sleep 1
echo "freq >/proc/pon_phy/debug"
echo freq >/proc/pon_phy/debug
sleep 1
echo "rx_bist_check 1 5 10 >/proc/pon_phy/debug"
echo rx_bist_check 1 5 10 >/proc/pon_phy/debug
sleep 10
echo rx_bist_check_cnt 1 1 >/proc/pon_phy/debug
sleep 1
echo rx_bist_check 0 >/proc/pon_phy/debug

serialToTelnet off
