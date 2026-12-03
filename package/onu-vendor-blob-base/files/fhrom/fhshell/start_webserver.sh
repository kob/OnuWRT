#!/bin/sh
operators_code_ex=`uci -c /fhrom/fhconf get fiberweb_conf.operators_code_ex.value 2>/dev/null`
# [xg040] wait ubus+shm
# [xg040] wait cmdserver
# [xg040] wait cmdserver: nginx ngx_web_send_socket_message connects /var/cmdserver
# (created by /fhrom/bin/sysproxy). Without it login returns 502.
_w=0
while [ ! -S /var/cmdserver ] && [ $_w -lt 40 ]; do sleep 0.25; _w=$((_w+1)); done
# [xg040] wait ubus+shm: webs exits 255 (init_web_basic_info -1) when
# fhapi_ubus_init or sysmgr shared memory is not ready yet.
_w=0
while [ ! -S /var/run/ubus.sock ] && [ $_w -lt 40 ]; do sleep 0.25; _w=$((_w+1)); done
_w=0
_shmlines=`wc -l < /proc/sysvipc/shm 2>/dev/null`
while [ "$_shmlines" -le 1 ] && [ $_w -lt 40 ]; do
    sleep 0.25; _w=$((_w+1)); _shmlines=`wc -l < /proc/sysvipc/shm 2>/dev/null`
done

updateNginxConf()
{
	area=`uci -c /fhdata get sysinfo_conf.area_code.value`
	authmode=`cfg_cmd get InternetGatewayDevice.X_FH_Auth.Mode | grep success | cut -d "=" -f 2`
	if [ "${authmode}" == "1" ]; then
		cp -f -p /fhrom/fhconf/webconf/nginx_portal_port.conf /var/web_temp/
		if [ "$area" != "Anhui" -a "$area" != "Hubei" ]; then
			echo "" > /var/web_temp/nginx_portal_port.conf
		fi
	else
		rm -rf /var/web_temp/nginx_portal_port.conf
		touch /var/web_temp/nginx_portal_port.conf
	fi
	
	cp -f -p /fhrom/fhconf/webconf/nginx_rewrite_port.conf /var/web_temp/
}

closeAppPort()
{
	echo "" > /var/web_temp/fhapp.conf
	chmod 666 /var/web_temp/fhapp.conf
}

getNginxConf()
{
	mkdir -p /var/web_temp/
	chmod 777 /var/web_temp/

	updateNginxConf
	
	#close app 8443 port 
	closeAppPort

	if [ -f "/fhdata/factorymodeflag" ]; then
		cp -f -p /fhrom/fhconf/webconf/nginx_factory.conf /var/web_temp/nginx.conf
	else
		if [ "$operators_code_ex" == "FTTR_SUB" ]; then
			cp -f -p /fhrom/fhconf/webconf/nginx_sub.conf /var/web_temp/nginx.conf
		else
			cp -f -p /fhrom/fhconf/webconf/nginx.conf /var/web_temp/
		fi
	fi
}

if [ "$1" = "restart_webs" ];then
	# restart webs
	killall -9 webs
	spawn-fcgi -a 127.0.0.1 -p 8840 -f webs &
elif [ "$1" = "restart_nginx" ];then
	# restart nginx
	killall -9 nginx
	getNginxConf
	nginx &
elif [ "$1" = "restart_thttpd" ];then
	# restart thttpd
	killall -9 thttpd
	thttpd -C /fhrom/fhconf/webconf/thttpd.conf &
elif [ "$1" = "open_app_port" ]; then
	cp -f -p /fhrom/fhconf/webconf/fhapp.conf /var/web_temp/
	killall -9 nginx
	nginx &
elif [ "$1" = "close_app_port" ]; then
	#close app 8443 port 
	closeAppPort
	killall -9 nginx
	nginx &
else
	# start fcgi
	spawn-fcgi -a 127.0.0.1 -p 8840 -f webs

	# start thttpd
	thttpd -C /fhrom/fhconf/webconf/thttpd.conf &

	# start nginx
	getNginxConf
	nginx &
fi
