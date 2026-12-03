#!/bin/sh
# XG-040G (hw 0480): GPIO38 low enables BOSA/en7572 optical TX
[ -d /sys/class/gpio/gpio38 ] || echo 38 > /sys/class/gpio/export 2>/dev/null
echo out > /sys/class/gpio/gpio38/direction 2>/dev/null
echo 0 > /sys/class/gpio/gpio38/value 2>/dev/null
