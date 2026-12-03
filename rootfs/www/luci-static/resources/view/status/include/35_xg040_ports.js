'use strict';
'require baseclass';
'require rpc';

/*
 * 端口状态（2026-09-24 z32 建 / 2026-09-25 z38 改走厂商真值 / z38b 卡片化）
 * —— LuCI -> 状态 -> 总览 页区块，由 status/index.js 自动加载（它 fs.list 本目录后按名排序 require）。
 *
 * ★ z38b 样式：**照搬原厂/ImmortalWrt 原生「接口状态」卡片**（参考 192.168.200.1 的
 *   `luci-static/resources/view/status/include/29_ports.js`）——
 *     外层  display:grid / repeat(auto-fit, minmax(110px,1fr))  自动铺满
 *     卡片  div.ifacebox  →  head(端口名) / body(图标+速率) / head(细色条) / body(▲▼流量)
 *   与原表格相比：一屏横排、链路一眼可辨、带流量。设备名/MAC 移入悬停提示。
 *   ⚠ `ifacebox` / `ifacebox-head` / `ifacebox-body` / `zonebadge` / `cbi-tooltip` 都是
 *     **主题自带**类（bootstrap 与 argon 都有）⇒ 换主题自动跟随，别自造类名。
 *
 * 数据源：rpcd `luci.xg040.portStatus` -> `xg040-ctl port_status`
 *   行协议 PT|名称|设备|存在|operstate|carrier|速率Mb|双工|MAC|收字节|发字节
 *   LAN1..LAN4 的口映射与 pon-vlan 页**同源**（板型：eth0 / eth1.0 / eth2.0 / eth3.0）
 *   PON 上行口 = veip0
 *
 * ⚠ 本板 sysfs 的 link 语义不可用（铁律 63）—— 链路/速率全部由 ctl 从**厂商 proc** 取；
 *   前端只消费，不自己读 /sys。流量计数是另一子系统，可用。
 * ⚠ PON 口常报 operstate=unknown 且没有 carrier —— PON 没有传统 PHY 语义，**不是故障**
 *   ⇒ 本区块只报状态，不做红/绿判定（与 pon-vlan 页 uplink_status 同口径）。
 * ⚠ 不要用 `%1024.1mB` / `String.format` 数字扩展：本 build 的 luci.js **没有**该格式器
 *   （原厂 29_ports.js 能用是它那边 LuCI 较新）⇒ 自带 fmtBytes()。
 */

var callPortStatus = rpc.declare({ object: 'luci.xg040', method: 'portStatus' });

var LINK_TEXT  = { up: '已连接', down: '未连接', unknown: '未知', none: '不存在' };
var LINK_COLOR = { up: '#2e7d32', down: '#9e9e9e', unknown: '#f9a825', none: '#9e9e9e' };
var LINK_OPA   = { up: '1', down: '.25', unknown: '.55', none: '.25' };

function linkState(p) {
	if (!p || !p.exists)
		return 'none';
	if (p.operstate === 'up')
		return 'up';
	if (p.operstate === 'unknown')
		return 'unknown';
	return 'down';
}

/* 字节数格式化（自带，不依赖 LuCI 的 %1024.1mB 扩展） */
function fmtBytes(v) {
	if (v === null || v === undefined || v === '' || v === '-')
		return '\u2014';
	var n = Number(v);
	if (!isFinite(n) || n < 0)
		return '\u2014';
	var u = ['B', 'KB', 'MB', 'GB', 'TB'];
	var i = 0;
	while (n >= 1024 && i < u.length - 1) { n /= 1024; i++; }
	return (i === 0 ? n.toFixed(0) : n.toFixed(1)) + '\u202f' + u[i];
}

/*
 * 速率/双工文案 —— 与原厂 formatSpeed() 同款口径：
 *   <1000 → "100 M" · ==1000 → "1 GbE" · >1000 → "2.5 GbE"；半双工缀 " (H)"。
 *   速率或双工取不到 ⇒ 退化成链路态文案（原厂同样是 Connected / no link）。
 */
function speedText(p, st) {
	var s = parseInt(p && p.speed, 10);
	var d = p && p.duplex;

	if (isNaN(s) || s <= 0 || !d || d === '-') {
		if (st === 'up')      return '已连接';
		if (st === 'unknown') return '未知';
		return '未连接';
	}

	var half = (d === 'half') ? '\u202f(H)' : '';
	var txt;
	if (s < 1000)        txt = s + '\u202fM' + half;
	else if (s === 1000) txt = '1\u202fGbE' + half;
	else                 txt = (s / 1000).toFixed(1).replace(/\.0$/, '') + '\u202fGbE' + half;

	return E('span', { 'title': '速率 ' + s + ' Mbit/s，双工 ' + d }, [txt]);
}

function renderPort(p) {
	var st  = linkState(p);
	var dev = String(p.dev || '');
	var mac = (p.mac && p.mac !== '-') ? String(p.mac) : '';

	var tip = [E('div', {}, ['链路：' + LINK_TEXT[st]]), E('div', {}, ['设备：' + dev])];
	if (mac)
		tip.push(E('div', {}, ['MAC：' + mac]));

	return E('div', { 'class': 'ifacebox', 'style': 'margin:.25em;width:110px' }, [
		/* 顶栏：端口名（LAN1..4 / PON） */
		E('div', {
			'class': 'ifacebox-head', 'style': 'font-weight:bold',
			'title': dev + (mac ? ' \u00b7 ' + mac : '')
		}, [String(p.name || '')]),

		/* 主体：链路图标 + 速率/双工 */
		E('div', { 'class': 'ifacebox-body' }, [
			E('img', {
				'src': L.resource('icons/port_' + (st === 'up' ? 'up' : 'down') + '.png'),
				'title': LINK_TEXT[st],
				'style': 'margin:0 auto'
			}),
			E('br'),
			speedText(p, st)
		]),

		/* 细色条：链路态（占据原厂卡片里 zone 色条的位置） */
		E('div', { 'class': 'ifacebox-head cbi-tooltip-container', 'style': 'display:flex' }, [
			E('div', {
				'class': 'zonebadge',
				'style': 'flex:1;height:3px;background-color:' + LINK_COLOR[st] +
				         ';opacity:' + LINK_OPA[st]
			}),
			E('span', { 'class': 'cbi-tooltip left' }, tip)
		]),

		/* 流量：▲ 发送 / ▼ 接收（原厂同款记号） + 设备名（原表格「设备」列） */
		E('div', { 'class': 'ifacebox-body' }, [
			E('div', { 'class': 'cbi-tooltip-container', 'style': 'text-align:left;font-size:80%' }, [
				'\u25b2\u202f' + fmtBytes(p.tx),
				E('br'),
				'\u25bc\u202f' + fmtBytes(p.rx),
				E('br'),
				E('span', { 'style': 'opacity:.65' }, [dev])
			])
		])
	]);
}

return baseclass.extend({
	title: '端口状态',

	load: function () {
		return L.resolveDefault(callPortStatus(), {});
	},

	render: function (data) {
		var ports = (data && data.ports) || [];

		if (!ports.length)
			return E('em', {}, ['未能读取端口状态（rpcd luci.xg040.portStatus 无数据）']);

		return E('div', {
			'style': 'display:grid;grid-template-columns:repeat(auto-fit, minmax(110px, 1fr));' +
			         'margin-bottom:1em;align-items:center;justify-items:center;text-align:center'
		}, ports.map(renderPort));
	}
});
