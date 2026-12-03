#!/bin/sh
if [ "$#" -eq 1 ]
then
    oflt phy mode set $1 down
    sleep 5
    oflt phy mode set $1 auto auto
fi
