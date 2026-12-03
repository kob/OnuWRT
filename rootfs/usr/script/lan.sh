#! /bin/sh

BR0_CONF="/configs/br0_ip_addr"

isIPAddrValid()
{
    echo $1|grep "^[0-9]\{1,3\}\.\([0-9]\{1,3\}\.\)\{2\}[0-9]\{1,3\}$" > /dev/null;
    if [ $? -ne 0 ];then
        return 1
    fi

    ipaddr=$1
    a=`echo $ipaddr|awk -F . '{print $1}'`
    b=`echo $ipaddr|awk -F . '{print $2}'`
    c=`echo $ipaddr|awk -F . '{print $3}'`
    d=`echo $ipaddr|awk -F . '{print $4}'`
    for num in $a $b $c $d
    do
        if [ $num -gt 255 ] || [ $num -lt 0 ];then
            return 1
        fi
    done

    return 0
}

IP=192.168.1.1

CUSTOM=$(/sbin/ritool get Custom | awk -F ':' '{print $2}')
PROVINCE=$(/sbin/ritool get Province | awk -F ':' '{print $2}')
echo $CUSTOM
echo $PROVINCE
if [ $CUSTOM == CU ] ; then
    
	if [ $PROVINCE == LN ] ; then
		IP=192.168.2.1
	fi
	if [ $PROVINCE == TJ ] ; then
		IP=192.168.18.1
	fi
fi

if [ -f $BR0_CONF ];then
	IPtmp=$(cat $BR0_CONF)

    isIPAddrValid $IPtmp
    if [ $? -eq 0 ]; then
        IP=$IPtmp
    fi
fi

echo $IP

brctl addbr br0
ifconfig br0 $IP netmask 255.255.255.0
MAC=$(/sbin/ritool get MACAddress | awk -F 'MACAddress:' '{print $2}')
echo $MAC
ifconfig br0 up hw ether $MAC
#to set br0 BROPT_MTU_SET_BY_USER flag, default mtu is 1500,BBDPROD-62175:wan MTU settings will be lost after reboot
ifconfig br0 mtu 2000
ifconfig br0 mtu 1500
#end set BROPT_MTU_SET_BY_USER
ifconfig eth3 mtu 2000
ifconfig eth2 mtu 2000
ifconfig eth1 mtu 2000
ifconfig eth0 mtu 2000
vlanctl --if-create-name eth3 eth3.0
vlanctl --if-create-name eth2 eth2.0
vlanctl --if-create-name eth1 eth1.0
vlanctl --if-create-name eth0 eth0.0   
vlanctl --if eth3 --rx --tags 0 --set-rxif eth3.0 --rule-append 
vlanctl --if eth2 --rx --tags 0 --set-rxif eth2.0 --rule-append 
vlanctl --if eth1 --rx --tags 0 --set-rxif eth1.0 --rule-append 
vlanctl --if eth0 --rx --tags 0 --set-rxif eth0.0 --rule-append
vlanctl --if eth0 --set-if-mode-rg                             
vlanctl --if eth1 --set-if-mode-rg                             
vlanctl --if eth2 --set-if-mode-rg                             
vlanctl --if eth3 --set-if-mode-rg 
ifconfig eth3 up
ifconfig eth2 up
ifconfig eth1 up
ifconfig eth0 up
ifconfig eth3.0 up
ifconfig eth2.0 up
ifconfig eth1.0 up
ifconfig eth0.0 up   
brctl addif br0 eth3.0
brctl addif br0 eth2.0
brctl addif br0 eth1.0
brctl addif br0 eth0.0

