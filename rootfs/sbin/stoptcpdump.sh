#!/usr/bin/env bash

killall_tcpdump()
{
    echo "Reach capture file's max size, stop the tcpdump..."
    killall tcpdump
}

main()
{
    killall_tcpdump
}

main

exit 0

