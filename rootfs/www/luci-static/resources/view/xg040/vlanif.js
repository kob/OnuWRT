'use strict';
'require view';
'require rpc';
'require view/xg040/common as common';

/*
 * pon-vlan 管理（页面置顶主区）
 *
 *   一条 pon-vlan = 底层 pon_<vid>_<pbit>_<idx> 8021q 子接口（veip0 上，mtu 2000）。
 *   本页**只管设备**，不管上层网络接口。
 *
 *   ⚠ 铁律: VLAN 标识（VID / 802.1p / 序号）**后端没有改写方法** —— 要改只能是「删除」后再新建。
 *
 *   ★ 2026-09-24（z29）: 「新建」只建底层设备，不再自动挂上层接口。
 *   ★ 2026-09-27（z52）: wanif 托管整组下线 —— 上层接口的新建 / 编辑 / 删除 / 应用
 *     四个按钮与 wanifAdd/wanifSet/wanifDel/wanifApply RPC 全部移除；开机 vlanif_restore
 *     也不再执行 wanif_apply。上层网络接口**一律到「网络 → 接口」手动创建**
 *     （物理设备选 pon_VID_pbit_idx）。OLT 下发 / 页面新建都只到「设备」层，
 *     接口层零自动。
 *
 *   按钮语义:
 *     保存       = vlanHot 建底层 8021q 设备（**不动 network**）
 *     重建设备    = vlanifRestore（按 xg040 的 vlan 节补回缺失的 pon_* 设备）
 *     删除 VLAN  = vlanDel（整条 VLAN）
 *
 * 页面结构（09-22 用户要求）：
 *   ① 新建 pon-vlan（设置项，置顶）—— 只建底层设备
 *   ② 当前 pon-vlan（信息栏，设置项下面，便于对照排障）
 *
 * ⚠ 取数时序：LuCI2 的 `luci.js` View.__init__ 是「先 this.render() 拿节点、之后才 DOM.content 挂载」
 *   → render() 执行期间 getElementById(本页 id) 返回 null。
 *   所以每个 *Fetch() 必须**先发 RPC，再在 .then() 里碰 DOM**（同 auth.js），否则永远停在占位卡。
 */
var vlanList = rpc.declare({ object: 'luci.xg040', method: 'vlanList' });
var vlanDel = rpc.declare({ object: 'luci.xg040', method: 'vlanDel', params: ['vid', 'pbit', 'idx'] });
var vlanHot = rpc.declare({ object: 'luci.xg040', method: 'vlanHot', params: ['vlan', 'pbit', 'idx'] });
/* ★594: 「上网」用途一键建 nas0_X routed VOPI（★590 满速形态, wan_index 自动分配+持久化） */
var vlanHotRouted = rpc.declare({ object: 'luci.xg040', method: 'vlanHotRouted', params: ['vlan', 'pbit'] });
/* z30：上行口状态查询（veip0 存在 + PON 已注册）。uplinks[0] = 基设备 veip0，
   uplinks[1] = voip0（原厂 VOIP 口，仅供参考，本固件 pon-vlan 不建在它上面）。
   ★ z54：该状态仅作信息展示，不再用于拦下建口（建 8021q 子接口不依赖 PON 注册）。 */
var uplinkStatus = rpc.declare({ object: 'luci.xg040', method: 'uplinkStatus' });
var vlanifRestore = rpc.declare({ object: 'luci.xg040', method: 'vlanifRestore' });

/* 802.1p 优先级策略：使用指定值 = 用下面选的值；使用默认值 = 0 */
var PV_POLICY = ['使用指定值', '使用默认值'];
var PV_PBITS = ['0', '1', '2', '3', '4', '5', '6', '7'];
/* ★594: 建口用途 —— 上网 = routed 直达 nas0_X；纯二层 = 原 bridge 行为
   ★623: routed 只在 vlanctl VOPI（XGPON/XGSPON）可用；内核 8021q 家族
     （XEPON/EPON/GPON）后端 vlan_hot_routed 直接拒绝 ⇒ 按 uplinkStatus.family 自动切。 */
var PV_USE_ROUTED = '上网（routed，自动建 nas0_X）';
var PV_USE_BRIDGE = '纯二层（bridge，建 pon_X）';
var PV_USES = [PV_USE_ROUTED, PV_USE_BRIDGE];

function inp(id, ph, w) {
	return E('input', { 'id': id, 'class': 'cbi-input-text', 'placeholder': ph || '',
		'style': 'width:' + (w || 130) + 'px' });
}

function sel(id, opts, cur, w) {
	var o = E('select', { 'id': id, 'class': 'cbi-input-select', 'style': 'width:' + (w || 130) + 'px' });
	for (var i = 0; i < opts.length; i++) {
		/* 不给 null 属性：只在该项被选中时才带 selected（E() 对 null 属性的处理不必依赖） */
		var a = { 'value': opts[i] };
		if (opts[i] === cur) a.selected = 'selected';
		o.appendChild(E('option', a, [opts[i]]));
	}
	return o;
}

function fld(label, node) {
	return E('div', { 'class': 'xg040-field' }, [
		E('span', { 'class': 'xg040-fk' }, [label]), node
	]);
}

/* 状态小标签（复用 common 的主题变量，浅/深色都能读） */
function badge(text, state) {
	return E('span', {
		'class': 'xg040-badge' + (state ? ' xg040-' + state : '')
	}, [text]);
}

function g(id) {
	var e = document.getElementById(id);
	return e ? String(e.value).trim() : '';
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
			E('h2', {}, ['pon-vlan 管理']),
			E('div', { 'class': 'xg040-note' }, [
				'① 填 ', E('b', {}, ['VLAN ID']), ' + ', E('b', {}, ['802.1p 优先级']), '，选用途，点「保存」。',
				'「上网」仅 XGPON/XGSPON 可用（建 nas0_X routed 口）；内核 8021q 家族（XEPON/EPON/GPON）请选「纯二层」，只建 pon_VID_pbit_序号。',
				'② 上网口到 ', E('b', {}, ['网络 → 接口']), ' 把 WAN 物理设备选对应口，填 PPPoE 账号。',
				'已有条目的 VLAN ID / 802.1p 不可改写 —— 要换就是「删除」后再新建。'
			]),

			/* ① 设置项（置顶） —— routed 直达 / bridge 只建底层设备 */
			common.section('新建 pon-vlan',
				E('div', { 'class': 'xg040-fields' }, [
					fld('VLAN ID', inp('pv-vid', '1-4094，必填', 110)),
					fld('802.1p 优先级策略', sel('pv-policy', PV_POLICY, '使用指定值')),
					fld('802.1p 优先级', sel('pv-pbit', PV_PBITS, '0')),
					fld('用途', sel('pv-use', PV_USES, PV_USE_ROUTED))
				]),
				E('div', { 'class': 'xg040-note', 'style': 'margin-top:6px' }, [
					'「上网」= 建 nas0_X routed VOPI 设备并持久化（仅 XGPON/XGSPON；wan_index 自动分配）；',
					'「纯二层」= 只建底层 8021q 设备 pon_VID_pbit_序号（vlanHot，不动网络接口）。'
				]),
				/* z30/z54：上行口就绪状态（veip0 存在 + PON 已注册），仅作信息展示，不再拦下「保存」 */
				E('div', { 'id': 'pv-up' }, []),
				E('div', { 'style': 'margin-top:8px;display:flex;gap:8px;flex-wrap:wrap' }, [
					common.button('保存', 'primary', function () { self.pvSave(); }),
					common.button('重建设备', null, function () { self.pvRestore(); }),
					common.button('清空表单', null, function () { self.pvClear(); })
				]),
				E('div', { 'id': 'pv-out' }, [])),

			/* ② 信息栏（设置项下方，便于对照排障） */
			E('div', { 'id': 'pv-body', 'style': 'margin-top:14px' }, [
				common.card('读取中', '正在读取 pon-vlan 列表 …')
			]),

		]);
		this.pvFetch();
		this.pvUplink();
		return v;
	},

	/* ★623: 按 uplinkStatus.family 决定 routed 用途是否可用（vopi = xgpon/xgspon）。
	   非 VOPI 时禁用 routed 选项并落到「纯二层」，避免保存必撞后端拒绝。 */
	pvApplyUseMode: function (fam) {
		var vopi = (fam === 'xgpon' || fam === 'xgspon');
		this._vopi = vopi;
		var box = document.getElementById('pv-use');
		if (!box) return;
		for (var i = 0; i < box.options.length; i++) {
			var o = box.options[i];
			if (o.value === PV_USE_ROUTED) {
				o.disabled = !vopi;
				o.text = vopi ? PV_USE_ROUTED : (PV_USE_ROUTED + '（当前模式不支持）');
			}
		}
		if (!vopi) setv('pv-use', PV_USE_BRIDGE);
	},

	/* z30：上行口（veip0）就绪状态 —— 与 pvFetch 同款时序：先发 RPC，再在 .then 里碰 DOM */
	pvUplink: function () {
		var self = this;
		return uplinkStatus().then(function (u) {
			var box = document.getElementById('pv-up');
			if (!box) return;
			box.innerHTML = '';
			var ups = (u && u.uplinks) || [];
			/* ★623: 按上行家族判 VOPI 能力，routed 选项只在 XGPON/XGSPON 可用 */
			var fam = '';
			for (var j = 0; j < ups.length; j++) {
				if (ups[j].dev === 'veip0') { fam = String(ups[j].family || ''); break; }
			}
			self.pvApplyUseMode(fam);
			if (!ups.length) {
				box.appendChild(E('div', { 'class': 'xg040-note', 'style': 'margin-top:6px' }, [
					'上行口状态读取失败（设备上的 rpcd 插件可能还是旧版 —— 需同步 luci.xg040 与 xg040-ctl）'
				]));
				return;
			}
			for (var i = 0; i < ups.length; i++) {
				var s = ups[i];
				/* 参考口（voip0 / pon / *0.ani，本固件不拿它们建 pon-vlan）一律中性提示；
				   veip0 才分就绪 / 未就绪。参考口只在设备上真存在时才会被后端列出。 */
				var cls = (s.dev !== 'veip0' || s.ready) ? 'xg040-note' : 'xg040-errbox';
				var head = (s.dev === 'veip0') ? ('上行口 ' + s.dev + '：' + (s.ready ? '就绪' : '未就绪'))
					: ('同族口 ' + s.dev + '：');
				box.appendChild(E('div', { 'class': cls, 'style': 'margin-top:6px' }, [
					head + '（' + (s.msg || '') + '）'
				]));
			}
			if (self._vopi === false) {
				box.appendChild(E('div', { 'class': 'xg040-note', 'style': 'margin-top:6px' }, [
					'当前上行家族 ' + (fam || '未知') + ' = 内核 8021q：已自动切到「纯二层」，routed 选项停用（XEPON 无 VOPI/PPE NAPT offload 这一层）。'
				]));
			}
		}).catch(function (e) {
			var box = document.getElementById('pv-up');
			if (!box) return;
			box.innerHTML = '';
			box.appendChild(E('div', { 'class': 'xg040-note', 'style': 'margin-top:6px' },
				['上行口状态：' + String(e)]));
		});
	},

	/* ================= pon-vlan 管理（主区） ================= */

	pvOut: function (node) {
		var out = document.getElementById('pv-out');
		if (!out) return;
		out.innerHTML = '';
		out.appendChild(node);
	},

	/* ⚠ 框架时序（luci.js 的 View.__init__）：render() 先返回节点、之后才 DOM.content 挂载
	   → render() 执行期间 getElementById 取不到本页子树。所以**必须先发 RPC，再在 .then 里碰 DOM**
	   （与 auth.js 同款写法）。在 render() 里同步 getElementById 会静默 return，页面永远停在占位卡。 */
	pvFetch: function () {
		var self = this;
		return vlanList().then(function (r) {
			var box = document.getElementById('pv-body');
			if (!box) return;
			box.innerHTML = '';
			if (r && r.error) {
				box.appendChild(E('div', { 'class': 'xg040-errbox' }, [
					String(r.error),
					E('div', { 'style': 'margin-top:6px' }, [
						'（若提示方法不存在，说明设备上的 rpcd 插件还是旧版 —— 需要同步 luci.xg040 与 xg040-ctl）'
					])
				]));
				return;
			}
			var list = (r && r.vlans) || [];
			if (!list.length) {
				box.appendChild(common.section('当前 pon-vlan',
					E('div', { 'class': 'xg040-note' }, [
						'还没有任何 pon-vlan。用上面「新建」建一条（只建底层设备）；',
						'需要上层网络接口时，到「网络 → 接口」手动创建。'
					])));
				return;
			}
			var rows = [];
			for (var i = 0; i < list.length; i++) rows.push(self.pvRow(list[i]));
			box.appendChild(common.section('当前 pon-vlan（' + list.length + ' 条）',
				E('div', {}, rows)));
		}).catch(function (e) {
			var box2 = document.getElementById('pv-body');
			if (!box2) return;
			box2.innerHTML = '';
			box2.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	pvRow: function (v) {
		var self = this;
		var isRouted = /^nas0_/.test(v.dev || '');
		var bs = [
			badge('VID ' + v.vid, 'ok'),
			badge('802.1p ' + v.pbit, null),
			badge('序号 ' + v.idx, null)
		];
		if (isRouted) bs.push(badge('routed 上网', 'ok'));
		bs.push(badge(v.exists ? '设备已建' : '设备缺失', v.exists ? 'ok' : 'warn'));
		bs.push(badge(v.persist ? '开机自动重建' : '未持久化', v.persist ? 'ok' : null));
		if (v.section && v.section !== '-') bs.push(badge('uci ' + v.section, null));
		return E('div', { 'class': 'xg040-card', 'style': 'flex-basis:100%' }, [
			E('div', { 'class': 'xg040-label' }, [v.dev]),
			E('div', { 'style': 'margin:4px 0 6px;display:flex;flex-wrap:wrap;align-items:center' }, bs),
			E('div', { 'style': 'display:flex;gap:8px;flex-wrap:wrap' }, [
				common.button('删除 VLAN', 'danger',
					(function (vv) { return function () { self.pvDel(vv); }; })(v))
			])
		]);
	},

	/* 保存 = 按用途建设备。上网 = vlanHotRouted（nas0_X routed + 持久化，★594）；
	   纯二层 = 原 vlanHot（只建底层 8021q 设备，不动 network）。★ z54：都不再等 PON 就绪 */
	pvSave: function () {
		var self = this;
		var vid = g('pv-vid');
		if (!vid) { this.pvOut(E('div', { 'class': 'xg040-errbox' }, ['请填 VLAN ID'])); return; }
		if (!/^[0-9]+$/.test(vid) || Number(vid) < 1 || Number(vid) > 4094) {
			this.pvOut(E('div', { 'class': 'xg040-errbox' }, ['VLAN ID 需为 1-4094 的整数'])); return;
		}
		/* 优先级策略：使用默认值 = 0；使用指定值 = 取下面选的 802.1p */
		var pbit = (g('pv-policy') === '使用默认值') ? '0' : (g('pv-pbit') || '0');
		var use = g('pv-use');
		/* ★623: 状态还没回来时 _vopi 为 undefined，不拦；确认为非 VOPI 才拦。 */
		if (self._vopi === false && use === PV_USE_ROUTED) {
			this.pvOut(E('div', { 'class': 'xg040-errbox' }, [
				'当前上行是内核 8021q（非 VOPI），不支持 nas0_X routed 口；请把「用途」改成「纯二层」。'
			]));
			return;
		}
		if (use === PV_USE_BRIDGE) return self.pvHotCreate(vid, pbit);
		return self.pvHotRoutedCreate(vid, pbit);
	},

	/* ★594: 上网用途 —— 一键建 nas0_X routed VOPI 并持久化（★590 满速形态） */
	pvHotRoutedCreate: function (vid, pbit) {
		var self = this;
		this.pvOut(E('div', { 'class': 'xg040-note' }, [
			'创建 routed 设备 nas0_X（VID ' + vid + ' / 802.1p ' + pbit + '，wan_index 自动分配）…'
		]));
		return vlanHotRouted(vid, pbit).then(function (r) {
			if (r && r.error) {
				self.pvOut(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
				return;
			}
			var nd = (r && r.dev) || 'nas0_X';
			self.pvOut(E('div', { 'class': 'xg040-note' }, [
				E('b', {}, [nd + ' 已建并持久化（开机自动重建）。']),
				'下一步：到「网络 → 接口」把上网接口的物理设备选 ' + nd +
				'，填 PPPoE 账号拨号。（详细输出见「调试诊断」页）'
			]));
			self.pvFetch();
			self.pvUplink();
		}).catch(function (e) {
			self.pvOut(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	/* 真正建底层设备（不动 network）。z54 起不再要求 PON 就绪 */
	pvHotCreate: function (vid, pbit) {
		var self = this;
		this.pvOut(E('div', { 'class': 'xg040-note' }, [
			'创建底层设备 pon_' + vid + '_' + pbit + '_…（不动网络接口）…'
		]));
		return vlanHot(vid, pbit, '').then(function (r) {
			if (r && r.error) {
				self.pvOut(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
				return;
			}
			self.pvOut(E('div', { 'class': 'xg040-note' }, [
				'底层设备已建。如需上网 / 拨号：到「网络 → 接口」手动新建接口，' +
				'物理设备选 pon_' + vid + '_' + pbit + '_1。（详细输出见「调试诊断」页）'
			]));
			self.pvFetch();
			self.pvUplink();
		}).catch(function (e) {
			self.pvOut(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	/* 重建设备：按 xg040 的 vlan 节把缺失的 pon_* 设备补回来（开机由 vlanif-restore 自动做） */
	pvRestore: function () {
		var self = this;
		this.pvOut(E('div', { 'class': 'xg040-note' }, ['重建缺失的 pon_* 设备…']));
		return vlanifRestore().then(function (r) {
			if (r && r.error) self.pvOut(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
			else self.pvOut(E('div', { 'class': 'xg040-note' },
				['已执行重建 —— 详细输出见「调试诊断」页。']));
			self.pvFetch();
		}).catch(function (e) {
			self.pvOut(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	/* 删除整条 pon-vlan */
	pvDel: function (v) {
		var self = this;
		var msg = '删除 ' + v.dev + ' ？\n' +
			'（VLAN ID / 802.1p / 序号无法改写 —— 要换值就是删掉这条再新建）\n' +
			(v.persist ? '' : '⚠ 这条不是本页持久化的（多为原厂 cfgmgr 建的），删除会直接下线该 VLAN 设备。\n');
		if (!window.confirm(msg)) return;
		this.pvOut(E('div', { 'class': 'xg040-note' }, ['删除 ' + v.dev + ' …']));
		return vlanDel(v.vid, v.pbit, v.idx).then(function (r) {
			if (r && r.error) self.pvOut(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
			else self.pvOut(E('div', { 'class': 'xg040-note' },
				['已删除 —— 现在可以重新「新建」。（详细输出见「调试诊断」页）']));
			self.pvFetch();
		}).catch(function (e) {
			self.pvOut(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	/* 清空新建表单（VLAN ID / 策略 / 802.1p / 用途） */
	pvClear: function () {
		var self = this;
		setv('pv-vid', '');
		setv('pv-policy', '使用指定值');
		setv('pv-pbit', '0');
		/* ★623: 清空后按当前上行家族恢复默认用途，别又回到必然被拒的 routed */
		setv('pv-use', (self._vopi === false) ? PV_USE_BRIDGE : PV_USE_ROUTED);
		this.pvOut(E('div', { 'class': 'xg040-note' }, ['表单已清空。']));
	},

	handleSaveApply: null, handleSave: null, handleReset: null
});
