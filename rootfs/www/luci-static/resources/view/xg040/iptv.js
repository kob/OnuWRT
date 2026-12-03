'use strict';
'require view';
'require rpc';
'require view/xg040/common as common';

/*
 * IPTV / 业务接口（xpon_service） + 组播全局参数
 * 2026-09-23 按用户要求从 vlanif 页拆出，独立菜单 admin/xg040/iptv。
 * 2026-09-23 z19 按用户要求：「PON 接口」下拉**唯一数据源 = pon-vlan 页的设置**
 *        （vlanList 里 persist=1 = /etc/config/xg040 的 vlan 节），
 *        vid/pbit 直接取该条目的 uci 值，不再从设备名正则反解 —— 两页不再有差异。
 *
 * 三块：
 *   ① 业务列表（xpon_service）—— 信息栏，含「诊断原文」折叠区
 *   ② 新建 / 编辑业务 —— 写 network.<节名>=xpon_service（原厂业务模型）
 *   ③ 全局参数（UCI 落盘）—— 把原先写死在脚本里的固定值搬进 uci，便于换机/换 OLT 移植：
 *        xg040.main.{biz_vlan,biz_pbit,mcast_vlan,mcast_parent,br,br_addr,br_with_ip,lan_if}
 *        （= /etc/config/xg040 的 `config iptv 'main'` 节；uci 寻址 3 段 xg040.<节>.<option>）
 *        mcastfix.main.{igmpversion,is_querier,ipaddr,respawn}
 *      消费方：/usr/bin/br-iptv-up.sh、/usr/bin/xpon-iptv-sync、/etc/init.d/mcastfix。
 *      留空 = 删除该 option（回落脚本内建默认），不会写坏脚本。
 *
 * ⚠ 取数时序：LuCI2 的 View.__init__ 是「先 render() 拿节点、之后才挂 DOM」
 *   → 所有 *Fetch() 必须**先发 RPC，再在 .then() 里碰 DOM**，否则永远停在占位卡。
 */
var vlanList = rpc.declare({ object: 'luci.xg040', method: 'vlanList' });
var getIptv = rpc.declare({ object: 'luci.xg040', method: 'getIptv' });

/* 与插件 methods.iptvAdd / iptvSet 的 args 逐字一致（22 键，见 rpcd luci.xg040 IPTV_KEYS） */
var IPTV_KEYS = [
	'access_mode', 'vlan_id', 'mcast_vlan', 'priority', 'service_type', 'mode', 'proto',
	'mtu', 'lan_port', 'mcast', 'enable', 'service_key', 'interface', 'remark',
	'username', 'password', 'ipaddr', 'netmask', 'gateway', 'dns1', 'dns2',
	'lan_bind'
];
var iptvAdd = rpc.declare({ object: 'luci.xg040', method: 'iptvAdd', params: ['name'].concat(IPTV_KEYS) });
var iptvSet = rpc.declare({ object: 'luci.xg040', method: 'iptvSet', params: ['name'].concat(IPTV_KEYS) });
var iptvDel = rpc.declare({ object: 'luci.xg040', method: 'iptvDel', params: ['name'] });
var iptvSync = rpc.declare({ object: 'luci.xg040', method: 'iptvSync', params: ['dryrun'] });

/* 全局参数（UCI 落盘）：与插件 methods.setIptvCfg 的 args 逐字一致（12 键） */
var IPTV_CFG_KEYS = [
	'biz_vlan', 'biz_pbit', 'mcast_vlan', 'mcast_parent',
	'br', 'br_addr', 'br_with_ip', 'lan_if',
	'igmp_version', 'igmp_querier', 'igmp_ipaddr', 'igmp_respawn'
];
var getIptvCfg = rpc.declare({ object: 'luci.xg040', method: 'getIptvCfg' });
var setIptvCfg = rpc.declare({ object: 'luci.xg040', method: 'setIptvCfg', params: IPTV_CFG_KEYS });
/* z34：OpenWrt 保存/应用分离 —— 保存(setIptvCfg)只落盘，应用(iptvCfgApply)重启 mcastfix */
var iptvCfgApply = rpc.declare({ object: 'luci.xg040', method: 'iptvCfgApply' });
/* z57：组播运维/调试端点（页面「重启 mcastfix」+「诊断」按钮） */
var mcastRestart = rpc.declare({ object: 'luci.xg040', method: 'mcastRestart' });
var iptvDiag = rpc.declare({ object: 'luci.xg040', method: 'iptvDiag' });

/* LAN 侧桥接（2026-09-23 z18）：权威实现在 xg040-ctl 的 iptv_bridge_sync */
var getIptvBridge = rpc.declare({ object: 'luci.xg040', method: 'getIptvBridge' });
var iptvBridge = rpc.declare({ object: 'luci.xg040', method: 'iptvBridge' });

var SVC_TYPES = ['internet', 'tr069', 'iptv', 'voice', 'other'];
var LANPORTS = ['none', 'lan1', 'lan2', 'lan3', 'lan4'];
var LANIFS = ['eth0', 'eth1', 'eth2', 'eth3'];
var PBITS = ['0', '1', '2', '3', '4', '5', '6', '7'];
var ONOFF = ['1', '0'];
var IGMPVERS = ['2', '3', '1'];

function inp(id, ph, w) {
	return E('input', { 'id': id, 'class': 'cbi-input-text', 'placeholder': ph || '',
		'style': 'width:' + (w || 130) + 'px' });
}

function sel(id, opts, cur, w) {
	var o = E('select', { 'id': id, 'class': 'cbi-input-select', 'style': 'width:' + (w || 130) + 'px' });
	for (var i = 0; i < opts.length; i++) {
		var a = { 'value': opts[i] };
		if (opts[i] === cur) a.selected = 'selected';
		o.appendChild(E('option', a, [opts[i]]));
	}
	return o;
}

function chk(id, label, on) {
	var a = { 'id': id, 'type': 'checkbox', 'style': 'vertical-align:-1px;margin-right:4px' };
	if (on) a.checked = 'checked';
	return E('label', { 'style': 'margin-right:14px;white-space:nowrap' },
		[E('input', a), label]);
}

function radio(name, val, label, on, cb) {
	var a = { 'id': name + '-' + val, 'type': 'radio', 'name': name, 'value': val,
		'style': 'vertical-align:-1px;margin-right:4px' };
	if (on) a.checked = 'checked';
	var i = E('input', a);
	if (cb) i.onchange = cb;
	return E('label', { 'style': 'margin-right:16px;white-space:nowrap' }, [i, label]);
}

function rval(name) {
	var es = document.getElementsByName(name);
	for (var i = 0; i < es.length; i++) if (es[i].checked) return es[i].value;
	return '';
}

function show(id, on) {
	var e = document.getElementById(id);
	if (e) e.style.display = on ? '' : 'none';
}

/* 重建 select 的选项（设备列表是动态的） */
function setSel(id, opts, cur) {
	var o = document.getElementById(id);
	if (!o) return;
	o.innerHTML = '';
	for (var i = 0; i < opts.length; i++) {
		var a = { 'value': opts[i] };
		if (opts[i] === cur) a.selected = 'selected';
		o.appendChild(E('option', a, [opts[i]]));
	}
	if (!cur && o.options.length) o.selectedIndex = 0;
}

/* 重建 select；items 支持字符串 或 { v: 值, t: 显示文本 } */
function setSelRich(id, items, cur) {
	var o = document.getElementById(id);
	if (!o) return;
	o.innerHTML = '';
	for (var i = 0; i < items.length; i++) {
		var it = items[i];
		var v = (typeof it === 'object') ? it.v : it;
		var t = (typeof it === 'object') ? (it.t || it.v) : it;
		var a = { 'value': v };
		if (v === cur) a.selected = 'selected';
		o.appendChild(E('option', a, [t]));
	}
	if (!cur && o.options.length) o.selectedIndex = 0;
}

/* ★ 「PON 接口」下拉的唯一数据源 = pon-vlan 页的设置（vlanList 里 persist=1）。
     这样 IPTV 页能选的 PON 设备与 pon-vlan 页里「设置过」的完全一致，不会再有差异。
     返回 { items: [{v,t}], map: { dev: {vid,pbit,idx,section} } }。
     末尾追加一个**显式标注**的裸口选项（不带 tag 的业务用，不属于 pon-vlan 设置）。 */
function ponDevItems(vr) {
	var list = (vr && vr.vlans) || [];
	var map = {}, items = [];
	for (var i = 0; i < list.length; i++) {
		var v = list[i];
		if (!v || !v.dev || v.persist !== true) continue;
		if (map[v.dev]) continue;
		map[v.dev] = { vid: String(v.vid), pbit: String(v.pbit),
			idx: String(v.idx), section: String(v.section || '-') };
		items.push({ v: v.dev,
			t: v.dev + '（VID ' + v.vid + ' / pri ' + v.pbit + '）' });
	}
	items.push({ v: 'pon', t: 'pon（裸口 / 不带 tag，非 pon-vlan 设置）' });
	return { items: items, map: map };
}

function fld(label, node) {
	return E('div', { 'class': 'xg040-field' }, [
		E('span', { 'class': 'xg040-fk' }, [label]), node
	]);
}

function badge(text, state) {
	return E('span', {
		'class': 'xg040-badge' + (state ? ' xg040-' + state : '')
	}, [text]);
}

function g(id) {
	var e = document.getElementById(id);
	return e ? String(e.value).trim() : '';
}

function gc(id) {
	var e = document.getElementById(id);
	return (e && e.checked) ? '1' : '0';
}

function setv(id, val) {
	var e = document.getElementById(id);
	if (e) e.value = (val === undefined || val === null) ? '' : String(val);
}

return view.extend({
	render: function () {
		var self = this;
var v = E('div', { 'class': 'xg040' }, [
  common.style(),
  E('h2', {}, ['IPTV / 业务接口']),
  E('div', { 'class': 'xg040-note' }, [
    '组播出流由设备直收（插 LAN 口、无需配 VLAN）。日常只需关注下方「组播 VLAN」；',
    '其余为工厂 STB 桥接 / 组播内核参数，默认即可，误改可能致 LAN 口失联或组播中断。'
  ]),

  /* ③ 全局参数（精简：主区仅组播 VLAN，其余收进高级） */
  common.section('全局参数（UCI 落盘）',
    E('div', { 'class': 'xg040-note' }, [
      '组播 VLAN 为 OLT 推流域（默认 50）。其余参数见下方「高级」折叠，一般无需改动。'
    ]),
    E('div', { 'class': 'xg040-fields' }, [
      fld('组播 VLAN', inp('cf-mcast-vlan', '默认 50', 110))
    ]),
    E('div', { 'style': 'margin-top:8px;display:flex;gap:8px;flex-wrap:wrap' }, [
      common.button('保存参数', 'primary', function () { self.cfgSave(); }),
      common.button('保存并应用', 'primary', function () { self.cfgSave(true); }),
      common.button('重新读取', null, function () { self.cfgFetch(); }),
      /* z57：组播运维 —— 纯重启服务（不改配置）+ 一键诊断快照 */
      common.button('重启 mcastfix', null, function () { self.mcastRestart(); }),
      common.button('诊断', null, function () { self.mcastDiag(); })
    ]),
    E('div', { 'id': 'cf-out' }, []),
    E('div', { 'id': 'cf-diag' }, []),
    E('details', {}, [
      E('summary', {}, ['高级（组播内核参数，一般无需修改）']),
      E('div', { 'class': 'xg040-note' }, [
        E('div', {}, ['IGMP 版本仅支持 2（选 3 内核会拒绝，OLT 只认 v2）。'])
      ]),
      E('div', { 'class': 'xg040-fields' }, [
        fld('组播父接口', inp('cf-mcast-parent', '默认 veip0', 130)),
        fld('IGMP 版本', sel('cf-igmp-version', IGMPVERS, '2')),
        fld('IGMP 查询器', sel('cf-igmp-querier', ONOFF, '1')),
        fld('兜底上游 IP', inp('cf-igmp-ipaddr', '默认 10.255.0.3/16', 150)),
        fld('igmpd respawn', sel('cf-igmp-respawn', ONOFF, '1'))
      ])
    ])
  ),

  /* ④ 机顶盒 STB 业务桥（独立卡片）
     原先嵌在「全局参数 → 高级」里，与下方「业务接口与 LAN 侧桥接」重复；
     现独立成卡：桥名 / 桥地址 / LAN 口在此设，桥接与透传统一在下方生效。 */
  common.section('机顶盒 STB 业务桥',
    E('div', { 'class': 'xg040-note' }, [
      '给机顶盒/STB 单独开一张业务桥（br-iptv），桥接与 VLAN 透传在下方「业务接口与 LAN 侧桥接」里设置生效。',
      E('div', {}, ['业务 VLAN 与 802.1p 由 OLT 下发，此处留空即不建桥（出厂不预置局点值）。'])
    ]),
    E('div', { 'class': 'xg040-fields' }, [
      fld('IPTV 业务 VLAN', inp('cf-biz-vlan', '出厂不预置，按 OLT 下发填写', 170)),
      fld('业务 VLAN 802.1p', sel('cf-biz-pbit', [''].concat(PBITS), '')),
      fld('业务桥名', inp('cf-br', '默认 br-iptv', 130)),
      fld('业务桥地址', inp('cf-br-addr', '默认 10.255.255.1/24', 150)),
      fld('业务桥配地址', sel('cf-br-with-ip', ONOFF, '1')),
      fld('业务桥 LAN 口', sel('cf-lan-if', LANIFS, 'eth0'))
    ]),
    E('div', { 'class': 'xg040-note', 'style': 'margin-top:6px' }, [
      '「业务桥地址 / 配地址」供本机 udpxy / rtp2httpd 使用；纯二层桥给机顶盒用时把「配地址」改 0。'
    ])
  ),

  /* ①②③b 折叠为高级 STB 区（机顶盒专用）；恢复可见，便于在页面上管理机顶盒业务与 LAN 侧桥接 */
  E('details', {}, [
    E('summary', {}, ['高级：业务接口与 LAN 侧桥接（机顶盒 STB 专用）']),
    E('div', { 'class': 'xg040-note' }, [
      '以下为原厂业务模型（xpon_service）与 LAN 侧桥接管理，仅机顶盒场景使用；',
      '业务桥 LAN 口仅作 br-iptv 默认值；真正建桥在「新建业务」绑 LAN 口时触发，且只加 tagged 子接口、不摘 br-lan（实测 eth3 设了 lan_if 桥未建、br-lan 完整）。'
    ]),
    E('div', { 'id': 'ip-body' }, [
      common.card('读取中', '正在读取业务列表（xpon_service）…')
    ]),
    common.section('新建 / 编辑业务',
      E('div', { 'class': 'xg040-fields' }, [
        fld('节名', inp('ip-name', '字母数字下划线', 150)),
        fld('绑定方式', E('span', {}, [
          radio('ip-bind', 'subif', 'VLAN 绑定', true, function () { self.ipBindToggle(); }),
          radio('ip-bind', 'strip', '接口绑定', false, function () { self.ipBindToggle(); })
        ])),
        E('div', { 'id': 'ip-row-vid' }, [
          fld('VLAN ID', inp('ip-vlan', '1-4094，必填', 110))
        ]),
        E('div', { 'id': 'ip-row-dev', 'style': 'display:none' }, [
          fld('PON 接口', sel('ip-dev', ['pon'], 'pon', 260)),
          E('div', { 'id': 'ip-dev-hint' }, []),
          E('div', { 'id': 'ip-dev-readout' }, [])
        ]),
        fld('服务类型', sel('ip-type', SVC_TYPES, 'internet')),
        fld('LAN 侧绑定', sel('ip-lan', LANPORTS, 'none')),
        E('div', { 'id': 'ip-row-mvlan' }, [
          fld('组播 VLAN', inp('ip-mvlan', '留空=全局参数里的组播 VLAN', 110))
        ])
      ]),
      E('div', { 'class': 'xg040-note' }, [
        E('div', {}, [E('b', {}, ['绑定方式 = LAN 侧接法（两者都只在「LAN 侧绑定」≠ none 时生效）'])]),
        E('div', {}, ['· VLAN 绑定 = LAN 口不剥离：建 <LAN口>.<VLAN> 子接口，与 IPTV PON 口同桥（机顶盒照旧插该 LAN 口，该口仍可上网）']),
        E('div', {}, ['· 接口绑定 = LAN 口从 br-lan 剥离：物理口直接与 IPTV PON 口同桥，该口只走 IPTV（机顶盒拨号/带 tag 由机顶盒处理）']),
        E('div', {}, ['· ⚠ 接口绑定会立刻把该 LAN 口从 br-lan 摘掉 —— 管理 PC 若插在这个口上会当场失联，请换口或点下方「重建桥接」前先确认。']),
        E('div', {}, ['· 桥名/成员与 br-lan 口归属可在「全局参数」区下方查看与重建。'])
      ]),
      E('div', { 'style': 'margin-top:8px' }, [
        chk('ip-en', '启用', true),
        chk('ip-mcast', '组播上游（原厂 igmpd）', false)
      ]),
      E('div', { 'style': 'margin-top:8px;display:flex;gap:8px;flex-wrap:wrap' }, [
        common.button('保存', 'primary', function () { self.ipSave(); }),
        common.button('清空表单', null, function () { self.ipClear(); }),
        common.button('干跑预览', null, function () { self.ipSync(1); })
      ]),
      E('div', { 'id': 'ip-out' }, [])),
    common.section('LAN 侧桥接（br-iptv）',
      E('div', { 'class': 'xg040-note' }, [
        E('div', {}, ['业务节的「绑定方式」落成 ', E('b', {}, ['network.<节名>.lan_bind']),
          '（subif = VLAN 绑定 / strip = 接口绑定）；只有同时选了「LAN 侧绑定」≠ none 才生效。']),
        E('div', {}, ['生效动作 = ', E('b', {}, ['xg040-ctl iptv_bridge sync']),
          '：全量重算桥成员与 br-lan 口归属（幂等）。保存业务时自动跑；开机由 vlanif-restore(S96) 重跑。']),
        E('div', {}, ['桥名取上面的「业务桥名」；br-lan 基线口清单存 xg040.main.lan_base_ports，撤销时按它还原。'])
      ]),
      E('div', { 'style': 'margin-top:8px;display:flex;gap:8px;flex-wrap:wrap' }, [
        common.button('重建桥接', 'primary', function () { self.brSync(); }),
        common.button('查看桥状态', null, function () { self.brShow(); })
      ]),
      E('div', { 'id': 'br-out' }, []))
  ])
]);
		this.ipFetch();
		this.cfgFetch();
		return v;
	},

	/* ================= 业务列表 / 表单 ================= */

	ipOut: function (node) {
		var out = document.getElementById('ip-out');
		if (!out) return;
		out.innerHTML = '';
		out.appendChild(node);
	},

	ipFetch: function () {
		var self = this;
		/* PON 侧接口下拉：唯一数据源 = pon-vlan 页的设置（vlanList 里 persist=1） */
		return vlanList().then(function (vr) {
			var d = ponDevItems(vr);
			self._devItems = d.items;
			self._devMap = d.map;
		}).catch(function () {
			self._devItems = [{ v: 'pon', t: 'pon（裸口 / 不带 tag，非 pon-vlan 设置）' }];
			self._devMap = {};
		}).then(function () {
			return getIptv();
		}).then(function (r) {
			var box = document.getElementById('ip-body');
			if (!box) return;
			box.innerHTML = '';
			var selEl = document.getElementById('ip-dev');
			self.ipDevSet(selEl ? selEl.value : '');
			self.ipDevHint();
			if (r && r.error) {
				box.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
				return;
			}
			var list = Array.isArray(r && r.services) ? r.services : [];
			if (!list.length) {
				box.appendChild(common.section('业务列表（xpon_service）',
					E('div', { 'class': 'xg040-note' },
						['无 xpon_service 节。可在下面表单创建，或由 ACS/OMCI 下发后自动出现。']),
					E('details', {}, [
						E('summary', {}, ['诊断原文（xg040-ctl iptv_list）']),
						common.dump((r && r.raw) || '')
					])));
				return;
			}
			var rows = [];
			for (var i = 0; i < list.length; i++) {
				var s = list[i];
				var st = (s.enable !== '1') ? 'err'
					: (s.up ? 'ok' : (s.pending ? 'warn' : 'warn'));
				var rt = (s.enable !== '1') ? '已禁用'
					: (s.up ? '已连接' : (s.pending ? '连接中' : '未连接'));
				var bs = [
					badge(rt, st),
					badge(s.access_mode === 'untagged' ? 'untag' : ('VID ' + s.vlan_id), 'ok'),
					badge('pri ' + s.priority, null),
					badge(s.mode + '/' + s.proto, null),
					badge(s.dev_ok ? ('dev ' + s.dev) : ('dev ' + (s.dev || '?') + ' 未建'),
						s.dev_ok ? 'ok' : 'warn')
				];
				if (s.lan_bind && s.lan_bind !== 'none') {
					if (s.lan_port && s.lan_port !== 'none')
						bs.push(badge((s.lan_bind === 'strip' ? '接口绑定' : 'VLAN 绑定') + ' ' + s.lan_port, 'ok'));
					else
						bs.push(badge((s.lan_bind === 'strip' ? '接口绑定' : 'VLAN 绑定') + ' 未选 LAN 口', 'warn'));
				}
				if (s.service_type === 'iptv')
					bs.push(badge(s.mcast === '1'
						? (s.igmp_synced ? '原厂 igmpd 已启用' : '原厂 igmpd 未启用')
						: '组播上游未勾选',
						s.mcast === '1' ? (s.igmp_synced ? 'ok' : 'warn') : null));
				if (s.service_type === 'iptv' && s.mcast === '1' && r && r.mcastfix && r.mcastfix.running)
					bs.push(badge('igmpd 运行中 pid=' + r.mcastfix.pid, 'ok'));
				if (s.managed !== '1') bs.push(badge('非托管', 'err'));

				rows.push(E('div', { 'class': 'xg040-card', 'style': 'flex-basis:100%' }, [
					E('div', { 'class': 'xg040-label' }, [
						s.section + '　key=' + s.key + '　iface=' + s.iface +
						(s.remark ? '　(' + s.remark + ')' : '')
					]),
					E('div', { 'style': 'margin:4px 0 6px;display:flex;flex-wrap:wrap;align-items:center' }, bs),
					E('div', { 'class': 'xg040-sub' }, [
						'type=' + s.service_type + '  mcast_vlan=' + (s.mcast_vlan || '-') +
						'  lan_port=' + s.lan_port + '  lan_bind=' + (s.lan_bind || 'none') + '  mtu=' + s.mtu +
						(s.address ? '  addr=' + s.address : '')
					]),
					E('div', { 'style': 'margin-top:8px;display:flex;gap:8px;flex-wrap:wrap' }, [
						common.button('编辑', null, (function (svc) {
							return function () { self.ipFill(svc); };
						})(s)),
						common.button(s.enable === '1' ? '禁用' : '启用', null, (function (sec, on) {
							return function () { self.ipQuick(sec, 'enable', on); };
						})(s.section, s.enable === '1' ? '0' : '1')),
						(s.service_type === 'iptv' ? common.button(
							s.mcast === '1' ? '取消组播上游' : '设为组播上游', null,
							(function (sec, on) {
								return function () { self.ipQuick(sec, 'mcast', on); };
							})(s.section, s.mcast === '1' ? '0' : '1')) : ''),
						common.button('删除', 'danger', (function (sec) {
							return function () { self.ipDel(sec); };
						})(s.section))
					])
				]));
			}
			box.appendChild(common.section('业务列表（xpon_service）', E('div', {}, rows)));
			box.appendChild(E('details', {}, [
				E('summary', {}, ['诊断原文（xg040-ctl iptv_list）']),
				common.dump((r && r.raw) || '')
			]));
			if (r && r.iptv_sync_avail === false)
				box.appendChild(E('div', { 'class': 'xg040-errbox' },
					['⚠ /usr/bin/xpon-iptv-sync 不可执行 —— 勾选「组播上游」不会落到原厂 igmpd。']));
		}).catch(function (e) {
			console.error('[xg040-iptv]', e);
			var box2 = document.getElementById('ip-body');
			if (box2) {
				box2.innerHTML = '';
				box2.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
			}
		});
	},

	ipBindToggle: function () {
		/* strip(接口绑定) = 选 pon-vlan 里的 PON 设备（vid/pbit 取其 uci 值）
		   subif(VLAN 绑定) = 手填 VLAN ID */
		var vlan = (rval('ip-bind') !== 'strip');
		show('ip-row-vid', vlan);
		show('ip-row-dev', !vlan);
		this.ipDevSync();
	},

	/* 重建「PON 接口」下拉；cur 不在列表里时作为「当前值」补在首位（编辑老业务不丢值） */
	ipDevSet: function (cur) {
		var items = (this._devItems || []).slice();
		var found = false, i;
		for (i = 0; i < items.length; i++)
			if (items[i].v === cur) { found = true; break; }
		if (!found && cur)
			items.unshift({ v: cur, t: cur + '（当前值，不在 pon-vlan 设置里）' });
		setSelRich('ip-dev', items, cur || (items.length ? items[0].v : ''));
		var self = this;
		var o = document.getElementById('ip-dev');
		if (o) o.onchange = function () { self.ipDevSync(); };
		this.ipDevSync();
	},

	/* 下拉下方：这条取值从哪来 */
	ipDevSync: function () {
		var el = document.getElementById('ip-dev-readout');
		if (!el) return;
		var dev = g('ip-dev');
		var e = (this._devMap || {})[dev];
		var t;
		if (e)
			t = '取自 pon-vlan 设置：VID ' + e.vid + ' / 802.1p ' + e.pbit +
				'（uci 节 ' + e.section + '）';
		else if (dev === 'pon')
			t = '裸口 pon：不带 tag（access / untagged）';
		else {
			var m = /^pon_(\d+)_(\d+)_(\d+)$/.exec(dev || '');
			t = m ? ('设备名反解：VID ' + m[1] + ' / 802.1p ' + m[2] +
				'（⚠ 该设备不在 pon-vlan 设置里）') : '无法识别该设备名';
		}
		el.innerHTML = '';
		el.appendChild(E('div', { 'class': 'xg040-note' }, [t]));
	},

	/* 下拉上方：数据源说明 */
	ipDevHint: function () {
		var el = document.getElementById('ip-dev-hint');
		if (!el) return;
		var n = (this._devItems || []).length - 1;   /* 减掉末尾的裸口 pon */
		el.innerHTML = '';
		el.appendChild(E('div', { 'class': 'xg040-note' },
			n > 0
				? ['数据源 = pon-vlan 页的设置（uci ', E('b', {}, ['xg040']),
				   ' 的 vlan 节，开机自动重建的那几条）。在 pon-vlan 页增删后回到本页刷新即可。']
				: ['pon-vlan 页里还没有任何已设置的 VLAN —— 请先到「pon-vlan 管理」新建一条，',
				   '或选下面的「pon（裸口）」。']));
	},

	ipFill: function (s) {
		var lb = s.lan_bind || 'subif';
		var r = document.getElementById('ip-bind-' + lb);
		if (!r) r = document.getElementById('ip-bind-subif');
		if (r) r.checked = true;
		setv('ip-name', s.section);
		setv('ip-vlan', s.vlan_id);
		this.ipDevSet(s.dev || 'pon');
		setv('ip-type', s.service_type);
		setv('ip-lan', s.lan_port);
		setv('ip-mvlan', s.mcast_vlan);
		var en = document.getElementById('ip-en');
		if (en) en.checked = (s.enable === '1');
		var mc = document.getElementById('ip-mcast');
		if (mc) mc.checked = (s.mcast === '1');
		this._edit = s.section;
		this.ipBindToggle();
		this.ipOut(E('div', { 'class': 'xg040-note' },
			['正在编辑 ' + s.section + '（「节名」不可改，需重命名请删除后重建）。',
			 '绑定方式 / VLAN / 接口 / LAN 侧绑定 的改动会重建底层设备与 LAN 侧桥接；其余属性留空=不改。']));
	},

	ipClear: function () {
		setv('ip-name', '');
		setv('ip-vlan', '');
		setv('ip-mvlan', '');
		var r = document.getElementById('ip-bind-subif');
		if (r) r.checked = true;
		this.ipDevSet('pon');
		setv('ip-type', 'internet');
		setv('ip-lan', 'none');
		var en = document.getElementById('ip-en'); if (en) en.checked = true;
		var mc = document.getElementById('ip-mcast'); if (mc) mc.checked = false;
		this._edit = null;
		this.ipBindToggle();
		this.ipOut(E('div', { 'class': 'xg040-note' }, ['表单已清空（新增模式）。']));
	},

	/* 组装表单 -> { k: v }；空串 = 不发送该键（= 不改/不写） */
	ipVals: function () {
		var bind = (rval('ip-bind') || 'subif');
		var vid = '', pri = '', untag = false;
		if (bind === 'strip') {
			var dev = g('ip-dev');
			var e = (this._devMap || {})[dev];     /* 权威：pon-vlan 设置里的 vid/pbit */
			if (e) { vid = e.vid; pri = e.pbit; }
			else {
				var m = /^pon_(\d+)_(\d+)_(\d+)$/.exec(dev || '');
				if (m) { vid = m[1]; pri = m[2]; }  /* 兜底：非 pon-vlan 条目 */
				else untag = true;                   /* 裸口 pon = untagged */
			}
		} else {
			vid = g('ip-vlan');
		}
		/* 选了 LAN 口 = 走桥接业务 -> 该业务节不跑 L3 协议（proto=none） */
		var lp = g('ip-lan');
		var bridged = !!lp && lp !== 'none';
		return {
			access_mode: untag ? 'untagged' : 'tagged',
			vlan_id: vid,
			mcast_vlan: g('ip-mvlan'),
			priority: pri,
			service_type: g('ip-type'),
			mode: bridged ? 'bridged' : '',
			proto: bridged ? 'none' : '',
			mtu: '',
			lan_port: lp,
			lan_bind: bind,
			mcast: gc('ip-mcast'),
			enable: gc('ip-en'),
			service_key: '',
			interface: '',
			remark: '',
			username: '',
			password: ''
		};
	},

	ipSave: function () {
		var self = this;
		var name = g('ip-name');
		if (!name) { this.ipOut(common.dump('请填节名')); return; }
		if ((rval('ip-bind') || 'subif') !== 'strip' && !g('ip-vlan')) {
			this.ipOut(E('div', { 'class': 'xg040-errbox' }, ['VLAN 绑定请填 VLAN ID']));
			return;
		}
		var vals = this.ipVals();
		var args = [name].concat(IPTV_KEYS.map(function (k) {
			return vals[k] === undefined ? '' : String(vals[k]);
		}));
		var editing = !!this._edit;
		this.ipOut(E('div', { 'class': 'xg040-note' },
			[editing ? ('保存 ' + name + ' …') : ('创建 ' + name + ' …')]));
		var p = editing ? iptvSet.apply(null, args) : iptvAdd.apply(null, args);
		return p.then(function (r) {
			if (r && r.error) self.ipOut(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
			else self.ipOut(common.dump((r && r.output) || ''));
			if (!editing) self._edit = name;
			self.ipFetch();
		}).catch(function (e) {
			self.ipOut(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	ipQuick: function (section, key, val) {
		var self = this;
		var args = [section].concat(IPTV_KEYS.map(function (k) {
			return k === key ? val : '';
		}));
		this.ipOut(E('div', { 'class': 'xg040-note' },
			[section + ': ' + key + '=' + val + ' …']));
		return iptvSet.apply(null, args).then(function (r) {
			if (r && r.error) self.ipOut(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
			else self.ipOut(common.dump((r && r.output) || ''));
			self.ipFetch();
		}).catch(function (e) {
			self.ipOut(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	ipDel: function (section) {
		var self = this;
		if (!window.confirm('删除业务 ' + section + '？（含其托管接口与组播上游设置）')) return;
		this.ipOut(E('div', { 'class': 'xg040-note' }, ['删除 ' + section + ' …']));
		return iptvDel(section).then(function (r) {
			if (r && r.error) self.ipOut(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
			else self.ipOut(common.dump((r && r.output) || ''));
			if (self._edit === section) self._edit = null;
			self.ipFetch();
		}).catch(function (e) {
			self.ipOut(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	ipSync: function (dryrun) {
		var self = this;
		this.ipOut(E('div', { 'class': 'xg040-note' },
			[dryrun ? '干跑（不落盘）…' : '同步原厂 igmpd（mcastfix）…']));
		return iptvSync(dryrun ? 1 : 0).then(function (r) {
			if (r && r.error) self.ipOut(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
			else self.ipOut(common.dump((r && r.output) || ''));
			self.ipFetch();
		}).catch(function (e) {
			self.ipOut(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	/* ================= 全局参数（UCI 落盘） ================= */

	cfgOut: function (node) {
		var out = document.getElementById('cf-out');
		if (!out) return;
		out.innerHTML = '';
		out.appendChild(node);
	},

	/* quiet=true：只刷新表单、不碰输出框（供保存/应用后回读使用）。
	   否则回读的 cfgOut 会把刚展示的保存结果或报错整块冲掉，用户只看到"闪一下"。 */
	cfgFetch: function (quiet) {
		var self = this;
		return getIptvCfg().then(function (r) {
			if (r && r.error) {
				self.cfgOut(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
				return;
			}
			var c = (r && r.cfg) || {};
			setv('cf-biz-vlan', c.biz_vlan);
			setv('cf-biz-pbit', c.biz_pbit);
			setv('cf-mcast-vlan', c.mcast_vlan);
			setv('cf-mcast-parent', c.mcast_parent);
			setv('cf-br', c.br);
			setv('cf-br-addr', c.br_addr);
			setv('cf-br-with-ip', c.br_with_ip === undefined || c.br_with_ip === '' ? '1' : c.br_with_ip);
			setv('cf-lan-if', c.lan_if === undefined || c.lan_if === '' ? 'eth0' : c.lan_if);
			setv('cf-igmp-version', c.igmp_version === undefined || c.igmp_version === '' ? '2' : c.igmp_version);
			setv('cf-igmp-querier', c.igmp_querier === undefined || c.igmp_querier === '' ? '1' : c.igmp_querier);
			setv('cf-igmp-ipaddr', c.igmp_ipaddr);
			setv('cf-igmp-respawn', c.igmp_respawn === undefined || c.igmp_respawn === '' ? '1' : c.igmp_respawn);
			if (!quiet) {
				self.cfgOut(E('div', { 'class': 'xg040-note' }, [
					'已读取当前落盘值（留空项 = 脚本内建默认）。',
					'生效位置：业务 VLAN / 桥参数 → br-iptv-up.sh 与 xg040-ctl iptv_bridge；组播 VLAN / 父接口 → xpon-iptv-sync；'
						+ 'IGMP 版本 / 查询器 / 兜底 IP / respawn → /etc/init.d/mcastfix。',
					E('div', {}, ['OpenWrt 保存/应用分离（z34）：「保存参数」仅落盘不碰服务；「保存并应用」才重启 mcastfix，'
						+ '使组播 VLAN / IGMP 改动直达生效（业务级值优先于本页全局值）。'])
				]));
			}
		}).catch(function (e) {
			self.cfgOut(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	/* z34：apply=true 时走「保存并应用」（OpenWrt Save & Apply 语义）：
	   先 setIptvCfg 落盘，成功后再 iptvCfgApply 重启 mcastfix，输出合并展示 */
	cfgSave: function (apply) {
		var self = this;
		var args = IPTV_CFG_KEYS.map(function (k) {
			var id = 'cf-' + k.replace(/_/g, '-');
			return String(g(id));
		});
		this.cfgOut(E('div', { 'class': 'xg040-note' }, ['保存全局参数 …']));
		return setIptvCfg.apply(null, args).then(function (r) {
			if (r && r.error) {
				self.cfgOut(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
				return null;
			}
			if (!apply) {
				self.cfgOut(common.dump((r && r.output) || ''));
				return null;
			}
			return iptvCfgApply().then(function (a) {
				self.cfgOut(E('div', {}, [
					E('div', { 'class': 'xg040-note' }, [
						'已触发 mcastfix 重启（后台执行，约 20~60 秒内完成；组播 VLAN / vid 随后生效）。'
							+ '进度/耗时见 /tmp/mcastfix_apply.log。'
					]),
					common.dump(((r && r.output) || '') + '\n' + ((a && a.output) || ''))
				]));
			}, function (e) {
				self.cfgOut(E('div', { 'class': 'xg040-errbox' }, ['应用失败: ' + String(e)]));
			});
		}).then(function () {
			self.cfgFetch(true);
		}).catch(function (e) {
			self.cfgOut(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	/* z57：重启 mcastfix —— 不改配置，纯重启服务（对应后端 methods.mcastRestart）。
	   修完 /usr/sbin/ip 软链等外部问题后一键拉起，并回报 igmpd 是否恢复。 */
	mcastRestart: function () {
		var self = this;
		this.cfgOut(E('div', { 'class': 'xg040-note' }, ['重启 mcastfix …']));
		return mcastRestart().then(function (r) {
			if (r && r.error) { self.cfgOut(E('div', { 'class': 'xg040-errbox' }, [String(r.error)])); return; }
			self.cfgOut(E('div', {}, [
				E('div', { 'class': 'xg040-note' }, [
					'已触发重启（后台执行，约 20~60 秒完成）。稍后点「诊断」查看 igmpd / VIF 是否恢复。'
				]),
				common.dump((r && r.output) || '')
			]));
		}).catch(function (e) {
			self.cfgOut(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	/* z57：诊断快照 —— 后端 methods.iptvDiag 一次回采 VIF / igmprt.conf /
	   force_igmp_version / 链接 / ip 是否损坏 / mcastfix 日志，免 SSH 进设备。 */
	mcastDiag: function () {
		var self = this;
		self.diagShow('采集诊断信息 …');
		return iptvDiag().then(function (r) {
			if (!r || r.error) { self.diagShow('诊断失败：' + ((r && r.error) || '空响应')); return; }
			var lines = [
				'vid=' + (r.vid || '?') + '   mif=' + (r.mif || '?'),
				'ip_broken=' + (r.ip_broken ? 'YES（ip 命令损坏 → 见 ip -br link show）' : 'no'),
				'igmpd_pid=' + (r.igmpd_pid || '(无，igmpd 未运行)'),
				'',
				'--- /proc/net/ip_mr_vif ---', r.vif || '(空)',
				'',
				'--- /configs/igmprt.conf ---', r.conf || '(空)',
				'',
				'--- force_igmp_version ---', r.force_igmp_version || '(n/a)',
				'',
				'--- ip -br link show ---', r.links || '(无)',
				'',
				'--- logread | grep mcastfix (tail 25) ---', r.syslog || '(无)'
			];
			self.diagShow(lines.join('\n'));
		}).catch(function (e) {
			self.diagShow('诊断失败：' + String(e));
		});
	},

	diagShow: function (txt) {
		var box = document.getElementById('cf-diag');
		if (!box) return;
		box.innerHTML = '';
		box.appendChild(common.dump(String(txt)));
	},

	/* ================= LAN 侧桥接 ================= */

	brOut: function (node) {
		var out = document.getElementById('br-out');
		if (!out) return;
		out.innerHTML = '';
		out.appendChild(node);
	},

	brShow: function () {
		var self = this;
		self.brOut(E('div', { 'class': 'xg040-note' }, ['读取桥状态 …']));
		return getIptvBridge().then(function (r) {
			if (r && r.error) self.brOut(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
			else self.brOut(common.dump((r && r.raw) || ''));
		}).catch(function (e) {
			self.brOut(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	brSync: function () {
		var self = this;
		self.brOut(E('div', { 'class': 'xg040-note' }, ['重建 IPTV 桥（全量重算）…']));
		return iptvBridge().then(function (r) {
			if (r && r.error) self.brOut(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
			else self.brOut(common.dump((r && r.output) || ''));
			self.ipFetch();
		}).catch(function (e) {
			self.brOut(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	handleSaveApply: null, handleSave: null, handleReset: null
});
