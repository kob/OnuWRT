'use strict';
'require view';
'require rpc';
'require view/onu/common as common';

/*
 * IPTV / 业务接口（xpon_service） + 组播全局参数
 * 2026-09-23 按用户要求从 vlanif 页拆出，独立菜单 admin/onu/iptv。
 * 2026-09-23 z19 按用户要求：「PON 接口」下拉**唯一数据源 = pon-vlan 页的设置**
 *        （vlanList 里 persist=1 = /etc/config/onu 的 vlan 节），
 *        vid/pbit 直接取该条目的 uci 值，不再从设备名正则反解 —— 两页不再有差异。
 *
 * 三块：
 *   ① 业务列表（xpon_service）—— 信息栏，含「诊断原文」折叠区
 *   ② 新建 / 编辑业务 —— 写 network.<节名>=xpon_service（原厂业务模型）
 *   ③ 全局参数（UCI 落盘）—— 把原先写死在脚本里的固定值搬进 uci，便于换机/换 OLT 移植：
 *        [v34d] onu.main.{mcast_vlan,br}（其余键已无消费者，从 UI/键集移除）
 *        （= /etc/config/onu 的 `config iptv 'main'` 节；uci 寻址 3 段 onu.<节>.<option>）
 *      [v34d] 组播链路 = onu_igmpv3 + xponigmpcmd（MTK 硬件表）—— mcastfix/igmpd/xpon-iptv-sync
 *        在 v34 已不存在，igmp_* 键仅保留 UCI 兼容（不再被消费）。
 *      留空 = 删除该 option（回落脚本内建默认），不会写坏脚本。
 *
 * ⚠ 取数时序：LuCI2 的 View.__init__ 是「先 render() 拿节点、之后才挂 DOM」
 *   → 所有 *Fetch() 必须**先发 RPC，再在 .then() 里碰 DOM**，否则永远停在占位卡。
 */
var vlanList = rpc.declare({ object: 'luci.onu', method: 'vlanList' });


/* 全局参数（UCI 落盘）：与插件 methods.setIptvCfg 的 args 逐字一致（12 键） */
/* 全局参数（UCI 落盘）：与插件 methods.setIptvCfg 的 args 逐字一致 */
/* [mcastui] 新增 mcast_flood(泛洪开关) + lan_mcast_ports(参与组播的 LAN 口，空格分隔) */
/* [igmpui] 新增 igmpproxy(IGMP代理开关) + igmp_snooping(硬件IGMP snooping开关) */
var IPTV_CFG_KEYS = [ 'mcast_vlan', 'br', 'mcast_flood', 'lan_mcast_ports', 'igmpproxy', 'igmp_snooping' ];
var getIptvCfg = rpc.declare({ object: 'luci.onu', method: 'getIptvCfg' });
var setIptvCfg = rpc.declare({ object: 'luci.onu', method: 'setIptvCfg', params: IPTV_CFG_KEYS });
/* z34：保存/应用分离 —— 保存(setIptvCfg)只落盘，应用(iptvCfgApply)下发组播硬件表(v34d) */
var iptvCfgApply = rpc.declare({ object: 'luci.onu', method: 'iptvCfgApply' });
/* z57：组播运维/调试端点（v34d 重启 onu_igmpv3 + 诊断） */
var mcastRestart = rpc.declare({ object: 'luci.onu', method: 'mcastRestart' });
var iptvDiag = rpc.declare({ object: 'luci.onu', method: 'iptvDiag' });

/* LAN 侧桥接（2026-09-23 z18）：权威实现在 onu-ctl 的 iptv_bridge_sync */
var getIptvBridge = rpc.declare({ object: 'luci.onu', method: 'getIptvBridge' });
var iptvBridge = rpc.declare({ object: 'luci.onu', method: 'iptvBridge' });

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

/* 纯复选框（配合 fld 左标签右控件布局，不再自带 label） */
function chkOnly(id, on) {
	var a = { 'id': id, 'type': 'checkbox' };
	if (on) a.checked = 'checked';
	return E('input', a);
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
	return E('div', { 'class': 'onu-field' }, [
		E('span', { 'class': 'onu-fk' }, [label]), node
	]);
}

function badge(text, state) {
	return E('span', {
		'class': 'onu-badge' + (state ? ' onu-' + state : '')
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
var v = E('div', { 'class': 'onu' }, [
  common.style(),
  E('h2', {}, ['IPTV / 业务接口']),
  E('div', { 'class': 'onu-note' }, [
    '[v34d] 组播走原厂链路：onu_igmpv3 + xponigmpcmd（MTK 硬件表，无 Linux 组播口）；业务 VLAN 与 LAN 绑定统一在',
    '「网络 → PON VLAN (vlanif)」页配置（role=iptv 的 VLAN 行有「LAN 绑定」下拉）。'
  ]),

  /* ③ 全局参数（卡片化，对齐 vlanif/lan-bridge 页风格） */
  common.section('组播基本参数',
    E('div', { 'class': 'onu-note' }, [
      '组播 VLAN 为 OLT 推流域（默认 50）。转发方式二选一：勾选=按 IGMP 成员表转发（snooping），不勾=泛洪到所有 LAN 口。'
    ]),
    E('div', { 'class': 'onu-fields' }, [
      fld('组播 VLAN', inp('cf-mcast-vlan', '默认 50', 110)),
      fld('IGMP Snooping', chkOnly('cf-igmp-snooping', false)),
      fld('IGMP 代理', chkOnly('cf-igmpproxy', false))
    ]),
    E('div', { 'class': 'onu-note', 'style': 'margin-top:8px' }, [
      'IGMP Snooping 勾选=按成员表转发，不勾=泛洪到所有 LAN 口；IGMP 代理开启后自动按组播 VLAN 建 veip0 上游并配 IP。'
    ])
  ),

  common.section('参与组播的 LAN 口',
    E('div', { 'class': 'onu-note' }, [
      '勾选=该口参与组播（留在 br-lan）；未勾选=从 br-lan 摘除。留空不勾选则不改动端口。'
    ]),
    E('div', { 'class': 'onu-fields' }, [
      fld('LAN1 (eth0)', chkOnly('cf-port-eth0', false)),
      fld('LAN2 (eth1)', chkOnly('cf-port-eth1', false)),
      fld('LAN3 (eth2)', chkOnly('cf-port-eth2', false)),
      fld('LAN4 (eth3)', chkOnly('cf-port-eth3', false))
    ])
  ),

  E('div', { 'style': 'margin-top:8px;display:flex;gap:8px;flex-wrap:wrap' }, [
    common.button('保存参数', 'primary', function () { self.cfgSave(); }),
    common.button('保存并应用', 'primary', function () { self.cfgSave(true); }),
    common.button('重新读取', null, function () { self.cfgFetch(); }),
    /* z57：组播运维 —— 纯重启组播进程（不改配置）+ 一键诊断快照 */
    common.button('重启组播进程', null, function () { self.mcastRestart(); }),
    common.button('诊断', null, function () { self.mcastDiag(); })
  ]),
  E('div', { 'id': 'cf-out' }, []),
  E('div', { 'id': 'cf-diag' }, []),

  /* [v34d 砍旧接新] 旧「机顶盒 STB 业务桥」卡片（biz_vlan/pbit、br_addr/br_with_ip/lan_if
     —— br-iptv-up.sh 与 udpxy/rtp2httpd 专属，v34 无消费者）与「新建 / 编辑业务」
     （xpon_service CRUD —— pon-services/xpon-app/xpon-iptv-sync/mcastfix 均不在 v34）
     整体移除；业务 VLAN 建口 + LAN 绑定统一走 vlanif 页（onu.vlan_* 真源）。 */
  E('details', {}, [
    E('summary', {}, ['高级：LAN 侧桥接（机顶盒 STB 专用）']),
    E('div', { 'class': 'onu-note' }, [
      '业务桥名取全局参数 br（默认 br-iptv）。',
    ]),
    common.section('LAN 侧桥接（br-iptv）',
      E('div', { 'class': 'onu-note' }, [
        E('div', {}, ['[v34d] 业务 VLAN 在「网络 → PON VLAN (vlanif)」页建（用途=IPTV），该页 role=iptv 行的「LAN 绑定」下拉选择 none/VLAN 绑定/接口绑定与 LAN 口；']),
        E('div', {}, ['生效动作 = ', E('b', {}, ['onu-ctl iptv_bridge sync']),
          '：全量重算桥成员与 br-lan 口归属（幂等）。vlanLanBind 保存后自动跑；开机由 vlanif-restore(S96) 重跑。']),
        E('div', {}, ['桥名取全局参数 br（默认 br-iptv）；br-lan 基线口清单存 onu.main.lan_base_ports，撤销时按它还原。'])
      ]),
      E('div', { 'style': 'margin-top:8px;display:flex;gap:8px;flex-wrap:wrap' }, [
        common.button('重建桥接', 'primary', function () { self.brSync(); }),
        common.button('查看桥状态', null, function () { self.brShow(); })
      ]),
      E('div', { 'id': 'br-out' }, []))
  ])
]);
		this.cfgFetch();
		return v;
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
				self.cfgOut(E('div', { 'class': 'onu-errbox' }, [String(r.error)]));
				return;
			}
			var c = (r && r.cfg) || {};
			setv('cf-mcast-vlan', c.mcast_vlan);
			setv('cf-br', c.br);
			/* [igmpui] snooping 开关由 mcast_flood 反推：flood=0 → snooping 开 */
			var isp = document.getElementById('cf-igmp-snooping');
			if (isp) isp.checked = (String(c.mcast_flood) === '0');
			var ports = String(c.lan_mcast_ports || '').split(/\s+/);
			LANIFS.forEach(function (p) {
				var e = document.getElementById('cf-port-' + p);
				if (e) e.checked = (ports.indexOf(p) >= 0);
			});
			/* [igmpui] igmpproxy 开关回填 */
			var igmpp = document.getElementById('cf-igmpproxy');
			if (igmpp) igmpp.checked = (String(c.igmpproxy) === '1');
			if (!quiet) {
				self.cfgOut(E('div', { 'class': 'onu-note' }, [
					'已读取当前落盘值（留空项 = 内建默认）。',
					'组播 VLAN / 转发方式 / 参与端口均由「保存参数」即时生效。',
					'组播 VLAN 落 onu.main.mcast_vlan，由开机脚本 onu-mcast 读取下发到硬件。'
				]));
			}
		}).catch(function (e) {
			self.cfgOut(E('div', { 'class': 'onu-errbox' }, [String(e)]));
		});
	},

	/* z34：apply=true 时走「保存并应用」（OpenWrt Save & Apply 语义）：
	   先 setIptvCfg 落盘，成功后再 iptvCfgApply 下发组播硬件表，输出合并展示 */
	cfgSave: function (apply) {
		var self = this;
		var args = IPTV_CFG_KEYS.map(function (k) {
			/* [igmpui] 单一开关派生：snooping 勾选 → flood=0/snooping=1；不勾=泛洪 */
			if (k === 'mcast_flood') return gc('cf-igmp-snooping') === '1' ? '0' : '1';
			if (k === 'igmp_snooping') return gc('cf-igmp-snooping');
			if (k === 'igmpproxy') return gc('cf-igmpproxy');
			if (k === 'lan_mcast_ports') {
				return LANIFS.filter(function (p) {
					var e = document.getElementById('cf-port-' + p);
					return e && e.checked;
				}).join(' ');
			}
			var id = 'cf-' + k.replace(/_/g, '-');
			return String(g(id));
		});
		this.cfgOut(E('div', { 'class': 'onu-note' }, ['保存全局参数 …']));
		return setIptvCfg.apply(null, args).then(function (r) {
			if (r && r.error) {
				self.cfgOut(E('div', { 'class': 'onu-errbox' }, [String(r.error)]));
				return null;
			}
			if (!apply) {
				self.cfgOut(common.dump((r && r.output) || ''));
				return null;
			}
			return iptvCfgApply().then(function (a) {
				self.cfgOut(E('div', {}, [
					E('div', { 'class': 'onu-note' }, [
						'组播 VLAN 已下发（xponigmpcmd mvlan add，即时生效）。若提示未生效，点「诊断」检查 onu_igmpv3 是否在跑。'
					]),
					common.dump(((r && r.output) || '') + '\n' + ((a && a.output) || ''))
				]));
			}, function (e) {
				self.cfgOut(E('div', { 'class': 'onu-errbox' }, ['应用失败: ' + String(e)]));
			});
		}).then(function () {
			self.cfgFetch(true);
		}).catch(function (e) {
			self.cfgOut(E('div', { 'class': 'onu-errbox' }, [String(e)]));
		});
	},

	/* z57：重启组播进程 onu_igmpv3 —— 不改配置，纯重启（对应后端 methods.mcastRestart，v34d 原厂链路）。 */
	mcastRestart: function () {
		var self = this;
		this.cfgOut(E('div', { 'class': 'onu-note' }, ['重启组播进程 onu_igmpv3 …']));
		return mcastRestart().then(function (r) {
			if (r && r.error) { self.cfgOut(E('div', { 'class': 'onu-errbox' }, [String(r.error)])); return; }
			self.cfgOut(E('div', {}, [
				E('div', { 'class': 'onu-note' }, [
					'已触发重启（后台执行）。稍后点「诊断」查看组播进程是否恢复。'
				]),
				common.dump((r && r.output) || '')
			]));
		}).catch(function (e) {
			self.cfgOut(E('div', { 'class': 'onu-errbox' }, [String(e)]));
		});
	},

	/* z57：诊断快照 —— 后端 methods.iptvDiag 一次回采组播硬件表 / flag /
	   组播进程 pid / 链接 / ip 是否损坏 / igmp|mcast 日志，免 SSH 进设备。 */
	mcastDiag: function () {
		var self = this;
		self.diagShow('采集诊断信息 …');
		return iptvDiag().then(function (r) {
			if (!r || r.error) { self.diagShow('诊断失败：' + ((r && r.error) || '空响应')); return; }
			var lines = [
				'vid=' + (r.vid || '?') + '   mif=' + (r.mif || '?'),
				'ip_broken=' + (r.ip_broken ? 'YES（ip 命令损坏 → 见 ip -br link show）' : 'no'),
				'igmpd_pid=' + (r.igmpd_pid || '(无，onu_igmpv3 未运行)'),
				'',
				'--- xponigmpcmd mvlan show ---', r.vif || '(空)',
				'',
				'--- xponigmpcmd flag show ---', r.conf || '(空)',
				'',
				'--- mtk_xpon_multicast ---', r.force_igmp_version || '(n/a)',
				'',
				'--- ip -br link show ---', r.links || '(无)',
				'',
				'--- logread | grep igmp|mcast (tail 25) ---', r.syslog || '(无)'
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
		self.brOut(E('div', { 'class': 'onu-note' }, ['读取桥状态 …']));
		return getIptvBridge().then(function (r) {
			if (r && r.error) self.brOut(E('div', { 'class': 'onu-errbox' }, [String(r.error)]));
			else self.brOut(common.dump((r && r.raw) || ''));
		}).catch(function (e) {
			self.brOut(E('div', { 'class': 'onu-errbox' }, [String(e)]));
		});
	},

	brSync: function () {
		var self = this;
		self.brOut(E('div', { 'class': 'onu-note' }, ['重建 IPTV 桥（全量重算）…']));
		return iptvBridge().then(function (r) {
			if (r && r.error) self.brOut(E('div', { 'class': 'onu-errbox' }, [String(r.error)]));
			else self.brOut(common.dump((r && r.output) || ''));
		}).catch(function (e) {
			self.brOut(E('div', { 'class': 'onu-errbox' }, [String(e)]));
		});
	},

	handleSaveApply: null, handleSave: null, handleReset: null
});
