'use strict';
'require view';
'require rpc';
'require view/onu/common as common';

/*
 * LAN 桥管理（br-lan 端口 / 端口绑定 / VLAN 绑定 / 组播泛洪）
 * 底层唯一真源 = /usr/bin/onu-lanctl + onu-lan-bind.sh
 *   - br-lan 由 netifd 通过 config device type=bridge 建立并管理；本页不写 network config device
 *   - br-lan 端口表可勾选摘口（先停二层守护，记入排除列表）
 *   - 端口绑定(strip): veip0.X + ethX 建 br-iptv，ethX 从 br-lan 摘除；二层透传不配 IP
 *   - VLAN 绑定(subif): ponvlan 口 + ethX.<vid> 子接口入 br-iptv（桥名取 onu.main.br）
 *   - 组播泛洪(flood): veip0.X 加入 br-lan 并关 snooping，eth0-3 全收组播
 *   - 同一 veip0.X 只能属于一个桥，故 port/vlan/flood 互斥
 * ⚠ 取数时序：先发 RPC，再在 .then() 里碰 DOM。
 */

var getLanBridge = rpc.declare({ object: 'luci.onu', method: 'getLanBridge' });
var lanApply     = rpc.declare({ object: 'luci.onu', method: 'lanApply' });
var lanReset     = rpc.declare({ object: 'luci.onu', method: 'lanReset' });
var lanPort      = rpc.declare({ object: 'luci.onu', method: 'lanPort', params: ['dev', 'act'] });
var lanMember    = rpc.declare({ object: 'luci.onu', method: 'lanMember', params: ['act', 'eth'] });
var lanExcludes  = rpc.declare({ object: 'luci.onu', method: 'lanExcludes' });
var lanWatch     = rpc.declare({ object: 'luci.onu', method: 'lanWatch', params: ['act'] });
var netifdRestart= rpc.declare({ object: 'luci.onu', method: 'netifdRestart' });
var vlanList     = rpc.declare({ object: 'luci.onu', method: 'vlanList' });
var bindList     = rpc.declare({ object: 'luci.onu', method: 'bindList' });
var bindAdd      = rpc.declare({ object: 'luci.onu', method: 'bindAdd', params: ['type', 'pondev', 'eth', 'vid'] });
var bindFlood    = rpc.declare({ object: 'luci.onu', method: 'bindFlood', params: ['pondev', 'act'] });
var bindDel      = rpc.declare({ object: 'luci.onu', method: 'bindDel', params: ['bridge'] });

var ETHS = ['eth0', 'eth1', 'eth2', 'eth3'];

function parseLines(raw) {
	var out = [];
	String(raw || '').split(/\r?\n/).forEach(function (l) {
		if (l) out.push(l.split('|'));
	});
	return out;
}

/* [PORT_SPEED_V1] 端口表显示协商速率 */
function linkSpeed(p) {
	var s = p.speed || '';
	if (s === '' || s === '-1' || s === 'unknown') return '-';
	return s + 'M' + (p.duplex && p.duplex !== 'unknown' ? '/' + p.duplex : '');
}

function sel(id, opts, cur, w) {
	var s = E('select', { 'id': id, 'class': 'cbi-input-select', 'style': 'width:' + (w || 150) + 'px' });
	(opts || []).forEach(function (o) {
		var a = { 'value': o };
		if (o === cur) a.selected = 'selected';
		s.appendChild(E('option', a, [o]));
	});
	return s;
}

function out(node, text, isErr) {
	if (!node) return;
	node.innerHTML = '';
	node.appendChild(E('div', { 'class': isErr ? 'onu-errbox' : 'onu-note' }, [String(text || '')]));
}

return view.extend({
	render: function () {
		var self = this;
		var v = E('div', { 'class': 'onu' }, [
			common.style(),
			E('h2', {}, ['LAN 桥管理']),
			E('div', { 'class': 'onu-note' }, [
				E('b', {}, ['br-lan 由 netifd 管理（config device type=bridge）。']),
				'增删端口、改 MAC 请到「网络 → 接口 → Devices」；本页不再提供 br-lan 端口摘除/建桥/复位（避免与 netifd 抢桥）。',
				E('br', {}),
				'下方「端口绑定 / VLAN 绑定 / 组播泛洪」建的是独立 br-iptv 桥，与本页无关，可正常使用。'
			]),

			/* ① br-lan 状态 + 端口表（带勾选摘口） */
			common.section('br-lan 状态与端口',
				E('div', { 'id': 'lb-status', 'class': 'onu-note' }, ['读取中…']),
				E('div', { 'id': 'lb-ports', 'style': 'margin-top:8px' }, []),
				E('div', { 'id': 'lb-excludes', 'class': 'onu-note', 'style': 'margin-top:6px' }, []),
				E('div', { 'style': 'margin-top:8px;display:flex;gap:8px;flex-wrap:wrap' }, [
					common.button('刷新状态', null, function () { self.statusFetch(); }),
					E('span', { 'class': 'onu-note' }, ['（端口增删请到 网络 → 接口 → Devices）'])
				]),
				E('div', { 'id': 'lb-lan-out', 'style': 'margin-top:8px' }, [])
			),

			/* ② 端口绑定（strip：veip0.X + ethX -> br-iptv） */
			common.section('端口绑定（strip：ponvlan + ethX → br-iptv，给 IPTV）',
				E('div', { 'class': 'onu-note' }, [
					'把 veip0.X 与选中的 ethX 一起建进 ',
					E('b', {}, ['br-iptv']),
					'，同时把 ethX 从 br-lan 剥离（停二层守护并记入排除列表）。单播/组播都在 br-iptv 二层透传，不配 IP，机顶盒自己处理。',
					E('b', {}, ['注意：同一 veip0.X 只能进一个桥，port/vlan/flood 三种模式互斥。']),
					'ponvlan 口需先在「PON VLAN」页建好，否则下拉为空。'
				]),
				E('div', { 'style': 'margin:8px 0;display:flex;gap:12px;align-items:center;flex-wrap:wrap' }, [
					E('span', {}, ['PON VLAN 接口：']),
					E('span', { 'id': 'lb-pv-sel' }, ['读取中…']),
					E('span', {}, ['目标 LAN 口：']),
					E('span', { 'id': 'lb-eth-cks' }, [])
				]),
				E('div', { 'style': 'margin-top:8px' }, [
					common.button('应用端口绑定(strip)', 'primary', function (ev) { self.doBind('port', ev.target); })
				]),
				E('div', { 'id': 'lb-port-out', 'style': 'margin-top:8px' }, []),
				E('div', { 'id': 'lb-port-binds', 'style': 'margin-top:10px' }, [])
			),

			/* ③ VLAN 绑定 */
			common.section('VLAN 绑定（ponvlan + ethX.vid → br-iptv）',
				E('div', { 'class': 'onu-note' }, [
					'建带 VLAN 的 ethX.<vid> 子口，与 ponvlan 口一起入 ',
					E('b', {}, ['br-iptv']),
					'（桥名取 onu.main.br）；ethX 本体不动。ponvlan 口需先带 VLAN。'
				]),
				E('div', { 'style': 'margin:8px 0;display:flex;gap:12px;align-items:center;flex-wrap:wrap' }, [
					E('span', {}, ['PON VLAN 接口：']),
					E('span', { 'id': 'lb-pv-sel2' }, ['读取中…']),
					E('span', {}, ['LAN 口：']),
					sel('lb-vlan-eth', ETHS, 'eth2', 90),
					E('span', {}, ['VLAN 号：']),
					E('input', { 'id': 'lb-vlan-vid', 'class': 'cbi-input-text', 'placeholder': '如 50', 'style': 'width:90px' })
				]),
				E('div', { 'style': 'margin-top:8px' }, [
					common.button('应用 VLAN 绑定', 'primary', function (ev) { self.doBind('vlan', ev.target); })
				]),
				E('div', { 'id': 'lb-vlan-out', 'style': 'margin-top:8px' }, [])
			),

			/* ③b 组播全 LAN 泛洪 */
			common.section('组播泛洪（ponvlan → br-lan，所有 LAN 口）',
				E('div', { 'class': 'onu-note' }, [
					'把 veip0.X 加入 br-lan 并关闭 br-lan 的 IGMP snooping，组播帧泛洪到 eth0-3 全部 LAN 口。',
					E('b', {}, ['这会与端口/VLAN 绑定互斥（同一 veip0.X 只能进一个桥）；igmpproxy 保留做查询器，防止成员老化断流。'])
				]),
				E('div', { 'style': 'margin:8px 0;display:flex;gap:12px;align-items:center;flex-wrap:wrap' }, [
					E('span', {}, ['PON VLAN 接口：']),
					E('span', { 'id': 'lb-pv-sel3' }, ['读取中…']),
					E('span', { 'id': 'lb-flood-status', 'class': 'onu-note' }, [])
				]),
				E('div', { 'style': 'margin-top:8px;display:flex;gap:8px;flex-wrap:wrap' }, [
					common.button('开启全 LAN 泛洪', 'primary', function (ev) { self.doFlood(ev.target, 'on'); }),
					common.button('关闭全 LAN 泛洪', 'danger', function (ev) { self.doFlood(ev.target, 'off'); })
				]),
				E('div', { 'id': 'lb-flood-out', 'style': 'margin-top:8px' }, [])
			),

			/* 绑定总列表 */
			common.section('当前绑定',
				E('div', { 'id': 'lb-binds' }, ['读取中…'])
			),

			/* ④ 运维 */
			common.section('运维',
				E('div', { 'class': 'onu-note' }, ['单口链路 up/down。br-lan 端口/守护由 netifd 管理，本页不再操作。']),
				E('div', { 'id': 'lb-portbtns', 'style': 'margin:8px 0;display:flex;gap:8px;flex-wrap:wrap' }, []),
				E('div', { 'id': 'lb-misc-out', 'style': 'margin-top:8px' }, [])
			)
		]);

		self.statusFetch();
		self.pondevFetch();
		self.bindFetch();
		self.excludesFetch();
		return v;
	},

	/* ---- br-lan 状态 + 端口表（带勾选） ---- */
	/* [LINK_RX_V1] carrier 可能来自内部 HSGMII 常链；无收包一律 down */
	statusFetch: function () {
		var self = this;
		return getLanBridge().then(function (r) {
			var rows = parseLines(r && r.raw);
			var br = null, ports = [], watch = '-';
			rows.forEach(function (f) {
				if (f[0] === 'BR' && f[1] === 'br-lan')
					br = { exists: f[2], mac: f[3], admin: f[4], ports: f[6] };
				else if (f[0] === 'PORT')
					ports.push({ dev: f[1], master: f[3], oper: f[4], rx: f[6], tx: f[7], carrier: f[8], speed: f[9], duplex: f[10] });
				else if (f[0] === 'WATCH')
					watch = (f[1] === '1') ? ('运行中 pid=' + f[2]) : '未运行';
			});
			out(document.getElementById('lb-status'),
				br ? ('br-lan：' + (br.exists === '1' ? '已建' : '未建') + ' / ' + br.admin +
				      ' / MAC ' + br.mac + ' / 守护 ' + watch)
				    : ('读取失败：' + (r && r.raw || '')));

			var pt = E('table', { 'class': 'cbi-section-table', 'style': 'width:100%;font-size:13px' }, [
				E('tr', {}, [E('th', {}, ['在桥']), E('th', {}, ['端口']), E('th', {}, ['所属桥']),
				             E('th', {}, ['链路']), E('th', {}, ['速率']), E('th', {}, ['RX']), E('th', {}, ['TX']), E('th', {}, ['操作'])])
			]);
			ports.forEach(function (p) {
				var inbr = (p.master === 'br-lan');
				pt.appendChild(E('tr', {}, [
					E('td', {}, [ inbr ? '✓' : '-' ]),
					E('td', {}, [p.dev]), E('td', {}, [p.master]),
					E('td', { 'title': 'operstate=' + p.oper + ' / carrier=' + (p.carrier || '-') + ' / rx=' + p.rx },
						[(p.carrier === '1' && (p.oper === 'up' || Number(p.rx || 0) > 0)) ? 'up' : 'down']),
					E('td', { 'title': 'speed=' + (p.speed || '-') + ' / duplex=' + (p.duplex || '-') }, [linkSpeed(p)]),
					E('td', {}, [p.rx]), E('td', {}, [p.tx]),
					E('td', {}, [ inbr ? 'netifd' : '外部' ])
				]));
			});
			var box = document.getElementById('lb-ports');
			if (box) { box.innerHTML = ''; box.appendChild(pt); }

			var bb = document.getElementById('lb-portbtns');
			if (bb) {
				bb.innerHTML = '';
				ports.forEach(function (p) {
					var down = (p.oper === 'down');
					bb.appendChild(common.button(p.dev + (down ? ' up' : ' down'), null, function (ev) {
						self.portAct(ev.target, p.dev, down ? 'up' : 'down');
					}));
				});
			}
		}).catch(function (e) { out(document.getElementById('lb-status'), String(e), true); });
	},

	removeChecked: function () {
		var picked = [];
		ETHS.forEach(function (e) {
			var c = document.getElementById('lb-rm-' + e);
			if (c && c.checked) picked.push(e);
		});
		if (!picked.length) { out(document.getElementById('lb-lan-out'), '请先勾选要移除的端口', true); return; }
		if (!confirm('将把 ' + picked.join(', ') + ' 从 br-lan 移除并停二层守护。若管理 PC 在其中会失联！确定？')) return;
		var self = this;
		var chain = Promise.resolve();
		picked.forEach(function (e) {
			chain = chain.then(function () { return lanMember('remove', e); });
		});
		chain.then(function (results) {
			out(document.getElementById('lb-lan-out'), '已移除: ' + picked.join(', '));
			self.statusFetch(); self.excludesFetch();
		}).catch(function (e) { out(document.getElementById('lb-lan-out'), String(e), true); });
	},

	memberAdd: function (dev) {
		var self = this;
		lanMember('add', dev).then(function (r) {
			out(document.getElementById('lb-lan-out'), (r && (r.output || r.error)) || JSON.stringify(r), !!(r && r.error));
			self.statusFetch(); self.excludesFetch();
		}).catch(function (e) { out(document.getElementById('lb-lan-out'), String(e), true); });
	},

	excludesFetch: function () {
		return lanExcludes().then(function (r) {
			var line = String((r && r.raw) || '');
			var ex = line.indexOf('EXCLUDES|') >= 0 ? line.split('EXCLUDES|')[1].trim() : '';
			var node = document.getElementById('lb-excludes');
			if (node) node.textContent = '已从 br-lan 摘除（排除列表）: ' + (ex || '无');
		}).catch(function (e) { /* 静默 */ });
	},

	portAct: function (btn, dev, act) {
		var self = this;
		if (btn) btn.disabled = true;
		return lanPort(dev, act).then(function (r) {
			out(document.getElementById('lb-misc-out'), (r && r.output) || JSON.stringify(r));
			self.statusFetch();
		}).catch(function (e) { out(document.getElementById('lb-misc-out'), String(e), true); });
	},

	watch: function (btn, act) {
		var self = this;
		return lanWatch(act).then(function (r) {
			out(document.getElementById('lb-misc-out'), (r && (r.output || r.raw)) || JSON.stringify(r));
			self.statusFetch();
		}).catch(function (e) { out(document.getElementById('lb-misc-out'), String(e), true); });
	},

	act: function (btn, fn, okMsg) {
		var self = this;
		if (btn) btn.disabled = true;
		return Promise.resolve(fn()).then(function (r) {
			out(document.getElementById('lb-lan-out'), okMsg + '\n' + ((r && (r.output || r.error)) || ''));
			self.statusFetch(); self.bindFetch();
		}).catch(function (e) { out(document.getElementById('lb-lan-out'), String(e), true); });
	},

	/* ---- ponvlan 下拉（来自 vlanList，已自动排除 WAN 口） ---- */
	pondevFetch: function () {
		return vlanList().then(function (r) {
			var list = (r && r.vlans) || [];
			var devs = [];
			list.forEach(function (x) { if (x && x.dev && x.exists !== false) devs.push(String(x.dev)); });
			['lb-pv-sel', 'lb-pv-sel2', 'lb-pv-sel3'].forEach(function (id) {
				var box = document.getElementById(id);
				if (!box) return;
				box.innerHTML = '';
				if (!devs.length) {
					box.appendChild(E('span', { 'class': 'onu-note' }, ['无 ponvlan 口，请先在「PON VLAN」页建带 VLAN 的接口']));
				} else {
					box.appendChild(sel(id + '-inner', devs, devs[0], 160));
				}
			});
			/* ethX 勾选框（端口绑定目标：不区分在桥/已摘除，全部可选） */
			var cbox = document.getElementById('lb-eth-cks');
			if (cbox) {
				cbox.innerHTML = '';
				ETHS.forEach(function (e) {
					cbox.appendChild(E('label', { 'style': 'margin-right:10px' }, [
						E('input', { 'id': 'lb-ck-' + e, 'type': 'checkbox' }), ' ' + e
					]));
				});
			}
		}).catch(function (e) {
			['lb-pv-sel', 'lb-pv-sel2', 'lb-pv-sel3'].forEach(function (id) { out(document.getElementById(id), String(e), true); });
		});
	},

	_pv: function (suffix) {
		var s = document.getElementById(suffix + '-inner');
		return s ? s.value : '';
	},

	doBind: function (type, btn) {
		var self = this;
		var pondev = this._pv(type === 'port' ? 'lb-pv-sel' : 'lb-pv-sel2');
		var outId = (type === 'port') ? 'lb-port-out' : 'lb-vlan-out';
		if (!pondev) { out(document.getElementById(outId), '没有可用的 ponvlan 口', true); return; }
		var params = { type: type, pondev: pondev, eth: '', vid: '' };
		if (type === 'port') {
			var cks = [];
			ETHS.forEach(function (e) { var c = document.getElementById('lb-ck-' + e); if (c && c.checked) cks.push(e); });
			if (!cks.length) { out(document.getElementById(outId), '请勾选至少一个 LAN 口', true); return; }
			params.eth = cks[0];
		} else {
			var eth = document.getElementById('lb-vlan-eth');
			var vid = document.getElementById('lb-vlan-vid');
			params.eth = eth ? eth.value : 'eth2';
			params.vid = vid ? vid.value.trim() : '';
			if (!params.vid) { out(document.getElementById(outId), '请填入 VLAN 号', true); return; }
		}
		if (btn) btn.disabled = true;
		return bindAdd(params.type, params.pondev, params.eth, params.vid).then(function (r) {
			out(document.getElementById(outId), (r && (r.output || r.error)) || JSON.stringify(r), !!(r && r.error));
			self.bindFetch(); self.statusFetch();
		}).catch(function (e) { out(document.getElementById(outId), String(e), true); });
	},

	doFlood: function (btn, act) {
		var self = this;
		var pondev = this._pv('lb-pv-sel3');
		if (!pondev) { out(document.getElementById('lb-flood-out'), '没有可用的 ponvlan 口', true); return; }
		if (act === 'on' && !confirm('开启后 veip0.X 加入 br-lan 并关闭 IGMP snooping，所有 LAN 口泛洪组播；会与端口/VLAN 绑定互斥。确定？')) return;
		if (btn) btn.disabled = true;
		return bindFlood(pondev, act).then(function (r) {
			out(document.getElementById('lb-flood-out'), (r && (r.output || r.error)) || JSON.stringify(r), !!(r && r.error));
			self.bindFetch(); self.statusFetch();
		}).catch(function (e) { out(document.getElementById('lb-flood-out'), String(e), true); });
	},

	/* ---- 绑定结果列表 ---- */
	bindFetch: function () {
		var self = this;
		return bindList().then(function (r) {
			var rows = parseLines(r && r.raw);
			var box = document.getElementById('lb-binds');
			var pbox = document.getElementById('lb-port-binds');
			var fstat = document.getElementById('lb-flood-status');
			if (fstat) {
				var fr = null;
				rows.forEach(function (f) { if (f[0] === 'MCAST_FLOOD') fr = f; });
				fstat.textContent = fr
					? ('当前: 泛洪=' + (fr[1] === 'enabled=1' ? '开' : '关') + '，snooping=' + (fr[2] === 'snooping=0' ? '关(泛洪)' : '开'))
					: '';
			}
			rows = rows.filter(function (f) { return f[0] === 'BIND'; });
			if (!box) return;
			box.innerHTML = '';
			if (!rows.length) {
				box.appendChild(E('div', { 'class': 'onu-note' }, ['（当前无绑定）']));
				if (pbox) pbox.innerHTML = '';
				return;
			}
			var t = E('table', { 'class': 'cbi-section-table', 'style': 'width:100%;font-size:13px' }, [
				E('tr', {}, [E('th', {}, ['类型']), E('th', {}, ['PON 接口']), E('th', {}, ['目标 LAN 口']),
				             E('th', {}, ['VID']), E('th', {}, ['桥']), E('th', {}, ['成员']), E('th', {}, ['操作'])])
			]);
			var portRows = [];
			rows.forEach(function (f) {
				var type = f[1], pondev = f[2], eth = f[3], vid = f[4], br = f[5], members = f[6];
				if (type === 'port') portRows.push(pondev + ' → ' + eth + ' (' + br + ')');
				t.appendChild(E('tr', {}, [
					E('td', {}, [type]), E('td', {}, [pondev]), E('td', {}, [eth]), E('td', {}, [vid || '-']),
					E('td', {}, [br]), E('td', {}, [members || '-']),
					E('td', {}, [ type === 'flood' ? '用「关闭全 LAN 泛洪」按钮' : common.button('删除', 'danger', function () {
						if (!confirm('删除绑定 ' + br + '？')) return;
						bindDel(br).then(function (rr) {
							out(document.getElementById('lb-vlan-out'), (rr && rr.output) || JSON.stringify(rr));
							self.bindFetch(); self.statusFetch();
						});
					}) ])
				]));
			});
			box.appendChild(t);
			if (pbox) {
				pbox.innerHTML = '';
				pbox.appendChild(E('div', { 'class': 'onu-note' }, ['端口绑定: ' + (portRows.length ? portRows.join('；') : '无')]));
			}
		}).catch(function (e) { out(document.getElementById('lb-binds'), String(e), true); });
	}
});
