'use strict';
'require view';
'require rpc';
'require view/xg040/common as common';

var getAuth = rpc.declare({ object: 'luci.xg040', method: 'getAuth' });
var setAuth = rpc.declare({
	object: 'luci.xg040', method: 'setAuth',
	params: ['loid', 'authtype', 'password', 'ploam', 'ascii', 'hex', 'sn']
});
/* [2026-09-27 z48] 前端不再传重启放行参数（z45 反转：失败自动直接重启，无弹窗确认）；
 *   rpcd 的 args schema 仅为 API 兼容保留该可选参数（强制 reboot 档运维入口）。 */
var callRereg = rpc.declare({ object: 'luci.xg040', method: 'authReregister' });
var getAuthLog = rpc.declare({ object: 'luci.xg040', method: 'getAuthLog' });
/* [2026-09-27 z50] 注册成功后的可选重启（标准 LuCI 系统重启 RPC） */
var sysReboot = rpc.declare({ object: 'luci.system', method: 'reboot' });
var callStatus = rpc.declare({ object: 'luci.xg040', method: 'getStatus', params: ['details'] });
var getPonMode = rpc.declare({ object: 'luci.xg040', method: 'getPonMode' });
var setPonMode = rpc.declare({
	object: 'luci.xg040', method: 'setPonMode',
	params: ['mode']
});

function inp(id, ph, type) {
	return E('input', {
		'id': id, 'class': 'cbi-input-text', 'type': type || 'text',
		'placeholder': ph || '', 'style': 'width:220px'
	});
}

/* 折叠块：<details> + <summary> + 内容容器(bodyId)。paint 只刷新 body，不重建 details，保留展开态 */
function collapsible(id, summaryText, bodyId) {
	return E('details', { 'id': id }, [
		E('summary', {}, [summaryText]),
		E('div', { 'id': bodyId }, [common.card('加载中', '…')])
	]);
}

/* 从 getStatus 摘要推断注册 / 认证状态，作为「重新注册」成功判据 */
function regState(st) {
	var items = (st && st.summary) || [];
	var mpcpp = null, onu = null, auth = null;
	for (var i = 0; i < items.length; i++) {
		var it = items[i];
		if (it.label === 'MPCP 注册') mpcpp = it;
		else if (it.label === 'ONU 状态') onu = it;
		else if (it.label === 'OAM 认证' || it.label === 'OMCI 认证') auth = it;
	}
	var registered = false, detail = '';
	if (mpcpp) { registered = (mpcpp.level === 'ok'); detail = mpcpp.value; }
	else if (onu) { registered = /O5/.test(onu.value || ''); detail = onu.value; }
	var authenticated = !!(auth && auth.level === 'ok');
	return { mpcpp: mpcpp, onu: onu, auth: auth, registered: registered, authenticated: authenticated, detail: detail };
}

return view.extend({
	render: function () {
		var v = E('div', { 'class': 'xg040' }, [
			common.style(),
			E('h2', {}, ['认证设置']),
			E('div', { 'class': 'xg040-note' },
				['PON 认证参数（LOID / 认证方式 / 密码 / PLOAM / SN 序列号）。写操作走 ubus，参数在后端清洗。'
					+ '认证方式定稿口径：2=仅 LOID，3=SN+LOID（both），默认 3。'
					+ '⚠ 修改 SN 会写入 RI，但 RI 必须整机重启才被 PON 栈采用；下方「SN变更待重启」栏会标记，请重启设备后生效。']),

			/* 当前状态：默认折叠，点击展开 */
			collapsible('auth-cur', '当前认证参数（点击展开）', 'auth-cur-body'),
			collapsible('ponmode-cur', '当前 PON 模式（点击展开）', 'ponmode-cur-body'),

			common.section('修改认证参数',
				E('div', { 'class': 'xg040-fields' }, [
					E('div', { 'class': 'xg040-field' }, [
						E('span', { 'class': 'xg040-fk' }, ['LOID']), inp('a-loid', '留空=不改')]),
					E('div', { 'class': 'xg040-field' }, [
						E('span', { 'class': 'xg040-fk' }, ['认证方式']), inp('a-type', '1-5（2=仅LOID / 3=SN+LOID），留空=不改')]),
					E('div', { 'class': 'xg040-field' }, [
						E('span', { 'class': 'xg040-fk' }, ['Password']), inp('a-pass', '留空=不改')]),
					E('div', { 'class': 'xg040-field' }, [
						E('span', { 'class': 'xg040-fk' }, ['PLOAM']), inp('a-ploam', '留空=不改')]),
					E('div', { 'class': 'xg040-field' }, [
						E('span', { 'class': 'xg040-fk' }, ['is_ascii_mode']), inp('a-ascii', '0/1')]),
					E('div', { 'class': 'xg040-field' }, [
						E('span', { 'class': 'xg040-fk' }, ['HexSLID']), inp('a-hex', '0/1')]),
					E('div', { 'class': 'xg040-field' }, [
						E('span', { 'class': 'xg040-fk' }, ['SN 序列号']), inp('a-sn', '留空=不改；12位 MfrID4+G984Serial8hex')])
				]),
				E('div', { 'style': 'margin-top:10px;display:flex;gap:8px' }, [
					common.button('保存', 'primary', (function (self) {
						return function () { self.save(); };
					})(this)),
					common.button('重新注册', null, (function (self) {
						return function () { self.rereg(); };
					})(this))
				]),
				E('div', { 'id': 'auth-out' }, [])
			),

			/* 重新注册进度 / 信息流（点击后填充） */
			E('div', { 'id': 'auth-rereg' }, []),

			common.section('PON 工作模式（双模）',
				E('div', { 'class': 'xg040-fields' }, [
					E('div', { 'class': 'xg040-field' }, [
						E('span', { 'class': 'xg040-fk' }, ['目标模式']),
						E('select', { 'id': 'a-ponmode', 'class': 'cbi-input-select' }, [
							E('option', { 'value': 'auto' }, ['auto（按板型判定）']),
							E('option', { 'value': 'xgpon' }, ['XGPON（onu_type 62）']),
							E('option', { 'value': 'xepon' }, ['XEPON（onu_type 32）'])
						])
					])
				]),
				E('div', { 'style': 'margin-top:10px;display:flex;gap:8px' }, [
					common.button('切换模式', 'primary', (function (self) {
						return function () { self.setponmode(); };
					})(this))
				]),
				E('div', { 'class': 'xg040-note' },
					['切换会写入 /configs/pon_mode_target 并立即写 flash（noReboot），需重启后 cmdline 的 onu_type 才变更。']),
				E('div', { 'id': 'ponmode-out' }, [])
			)
		]);
		this.fetch();
		return v;
	},

	fetch: function () {
		var self = this;
		return getAuth().then(function (r) { self.paint(r || {}); })
			.catch(function (e) { console.error('[xg040-auth]', e); })
			.then(function () { return getPonMode(); })
			.then(function (r) { self.paintmode(r || {}); })
			.catch(function (e) { console.error('[xg040-auth-mode]', e); });
	},

	paintmode: function (r) {
		var box = document.getElementById('ponmode-cur-body');
		if (!box) return;
		box.innerHTML = '';
		if (r.fields && Object.keys(r.fields).length) box.appendChild(common.fields(r.fields));
		var t = String(((r && r.fields) || {})['锁定目标'] || '').toLowerCase();
		if (t === 'xgpon' || t === 'xepon' || t === 'auto') {
			var el = document.getElementById('a-ponmode');
			if (el) el.value = t;
		}
		/* [2026-09-27 z51] 「锁定目标」是持久化在 /configs 的覆盖值（分段刷不擦 data 会残留），
		 *   与 cmdline 实际家族不一致时必须明示——否则用户把残留目标误当实际模式。
		 * [2026-10-21 恢复 auto] auto 档已恢复；ctl 无锁定时显示 "auto"（= 按板型判定）。 */
		var fam = String(((r && r.fields) || {})['mode'] || '').trim().split(/\s+/)[0].toLowerCase();
		var famNorm = (fam === 'xepon_asy') ? 'xepon' : fam;
		var locked = (t === 'xgpon' || t === 'xepon');
		if (locked && famNorm && famNorm !== t) {
			box.appendChild(E('div', { 'class': 'xg040-errbox' },
				['⚠ 覆盖目标（' + t + '）与当前实际模式（' + fam + '）不一致。'
					+ '状态页显示的是实际模式（cmdline）；覆盖目标在重启后才生效。'
					+ '若与线路不符，请在下方改目标并重启；若一致（残留旧值），可改回 auto 清除覆盖。']));
		} else if (locked && famNorm && famNorm === t) {
			box.appendChild(E('div', { 'class': 'xg040-note' },
				['覆盖目标（' + t + '）与当前实际模式一致。']));
		}
	},

	setponmode: function () {
		var out = document.getElementById('ponmode-out');
		var self = this;
		var el = document.getElementById('a-ponmode');
		out.innerHTML = '';
		out.appendChild(E('div', { 'class': 'xg040-note' }, ['提交中…']));
		setPonMode(String(el ? el.value : 'auto')).then(function (r) {
			out.innerHTML = '';
			if (r && r.error) out.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
			else out.appendChild(E('div', { 'class': 'xg040-note' },
				['已执行 —— 详细输出见「调试诊断」页。']));
			self.fetch();
		}).catch(function (e) {
			out.innerHTML = '';
			out.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
		});
	},

	paint: function (r) {
		var box = document.getElementById('auth-cur-body');
		if (!box) return;
		box.innerHTML = '';
		if (r.fields && Object.keys(r.fields).length) box.appendChild(common.fields(r.fields));
		/* 把当前运行态 SN 预填进可编辑输入框（留空=不改；与 RI 相同则保存时跳过写，幂等） */
		var snEl = document.getElementById('a-sn');
		if (snEl && r.fields) snEl.value = (r.fields['SN'] || r.fields['sn'] || '');
	},

	save: function () {
		var out = document.getElementById('auth-out');
		var g = function (id) { var e = document.getElementById(id); return e ? e.value.trim() : ''; };
		var self = this;
		out.innerHTML = '';
		out.appendChild(E('div', { 'class': 'xg040-note' }, ['提交中…']));
		setAuth(g('a-loid'), g('a-type'), g('a-pass'), g('a-ploam'), g('a-ascii'), g('a-hex'), g('a-sn'))
			.then(function (r) {
				out.innerHTML = '';
				if (r && r.error) {
					out.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
				} else {
					var txt = String((r && r.output) || '');
					out.appendChild(E('div', { 'class': 'xg040-note' },
						['已保存 —— 详细输出见「调试诊断」页。']));
					/* ★ PON 自检 P0-2 断点 5: SN 写 RI 后必须重启才生效, 页面要明示 */
					if (/重启设备|重启后生效|SN变更待重启/.test(txt))
						out.appendChild(E('div', { 'class': 'xg040-errbox' },
							['⚠ 本次修改了 SN：RI 需整机重启才生效，请重启设备（上方「当前认证参数」的「SN变更待重启」栏会显示待生效 SN）。']));
				}
				self.fetch();
			}).catch(function (e) {
				out.innerHTML = '';
				out.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
			});
	},

	rereg: function () {
		var box = document.getElementById('auth-rereg');
		var self = this;
		self._rebootReminded = false; /* [2026-09-27 用户令] MPCP 注册即弹重启提醒，用此标记避免重复弹窗 */
		/* [2026-09-27 z48] 旧的「已询问重启」标记随 z45 弹窗机制废除一并删除。 */
		if (!box) return;
		box.innerHTML = '';
		box.appendChild(common.section('重新注册进度',
			E('div', { 'class': 'xg040-note' },
				['已触发重新注册（后台执行）：回灌认证参数 → 重拉 PON 编排链(chain) 完成完整认证 → 拉起上行与业务口。'
					+ '⚠ 注册成功后，若上行 / 业务接口仍无法获取 IP 或拨不上号，请重启设备（约 1~2 分钟）——'
					+ '首次注册实测需重启才拿 IP。MPCP 注册即弹重启提示，超时未注册时自动整机重启兜底。下方实时显示步骤日志与注册状态。']),
			E('div', { 'id': 'auth-rereg-state', 'class': 'xg040-note' }, ['状态：进行中…']),
			E('pre', { 'id': 'auth-rereg-log', 'class': 'xg040-dump', 'style': 'max-height:240px' }, ['（等待日志…）'])
		));
		var stEl = document.getElementById('auth-rereg-state');
		var logEl = document.getElementById('auth-rereg-log');
		callRereg().then(function () {
			self._pollRereg(stEl, logEl, 0);
		}).catch(function (e) {
			stEl.textContent = '触发失败：' + e;
		});
	},

	_pollRereg: function (stEl, logEl, n) {
		var self = this;
		/* ★ z36（保留窗口）+ [2026-09-27 z48] 修订：
		 *   现流程 = chain 直通一条线（回灌 → chain_restart → 等注册 → 上行拉起），
		 *   成功不重启；超时/业务面未就绪 ⇒ 后端自动整机重启兜底（无弹窗，z45 定案）。
		 *   窗口 200×3s=600s 仍保留（余量充足）。
		 *   超时文案已注明"后台可能仍在执行，稍后刷新本页查看日志"。 */
		var MAX = 200; /* 200 × 3s ≈ 600s */
		if (n > MAX) {
			stEl.innerHTML = '';
			stEl.appendChild(E('div', { 'class': 'xg040-errbox' },
				['轮询超时（后台可能仍在执行，稍后刷新本页查看日志）。若长时间未注册，请核对 LOID / 密码与 OLT 登记是否一致。']));
			return;
		}
		/* ★ PON 自检 P1-1 (2026-11-15):
		 *   callStatus(1) 每 3s 触发全量 collect_status(true)（20+ 条厂商命令），
		 *   是注册轮询超时放大器；改 callStatus(0) 只取摘要（status.js 的
		 *   fetchLight() 已是这个口径）。.catch 必须重新排程，一次瞬时 XHR
		 *   超时不能把整个进度循环打死。 */
		Promise.all([
			getAuthLog(),
			callStatus(0),
			getPonMode().catch(function () { return {}; })
		]).then(function (res) {
			var log = (res[0] && res[0].log) || '';
			var st = res[1] || {};
			var pm = String(((res[2] && res[2].fields) || {}).mode || '').toLowerCase();
			/* GPON/XGPON 走 SN/PLOAM 认证，不依赖 LOID；AuthStatus 只在 EPON 有意义 */
			var epon = pm.indexOf('epon') >= 0;
			logEl.textContent = log || '（暂无日志）';
			logEl.scrollTop = logEl.scrollHeight;
			var rs = regState(st);
			/* [2026-09-27 用户令] MPCP 已注册即提醒重启生效（实测首次注册后 TR069 / 业务通道需重启才拿 IP）。
			 *   只管"提醒重启"，不提前判定注册成功 —— 成功仍以 AuthStatus 终态为准（下方分支）。
			 *   用 _rebootReminded 保证只弹一次。 */
			if (rs.registered && !self._rebootReminded) {
				self._rebootReminded = true;
				if (window.confirm('MPCP 已注册。\n\n⚠ 注册成功后，若上行 / 业务接口无法获取 IP 或拨不上号，请重启设备。\n（实测首次注册后 TR069 等业务通道需重启才能拿到 IP）\n\n是否立即重启？（约 1~2 分钟，选「取消」可稍后手动重启）')) {
					stEl.textContent = '状态：已确认，正在重启…';
					sysReboot().catch(function (e) {
						stEl.textContent = '重启触发失败：' + e + '（可稍后手动重启）';
					});
					return;
				}
				/* 取消：继续轮询，等 AuthStatus 终态再判定成功，不再二次弹窗 */
			}
			/* [2026-09-27 z48] 旧的兜底重启确认弹窗分支已删：
			 *   z45 反转后 ctl 不再写确认标记文件、不再等待确认，
			 *   超时兜底重启由后端直接执行。 */
			/* ★ z36（铁律 132）：MPCP 注册 ≠ 业务下发。
			 *   后端终态行里带 LOID 认证态 —— 只有 AuthStatus=1 才是"OLT 会下发业务"。
			 *   口径与后端 _auth_ok 一致：**只有明确读到 0 才算未认证**，
			 *   空/读不到（cfgcli 未就绪）一律放行，避免误报失败。 */
			if (/重新注册完成: 已注册/.test(log)) {
				var mauth = /AuthStatus=\[([^\]]*)\]/.exec(log);
				/* ★ PON 自检 P0-2 断点 8: AuthStatus 是 EPON 的 LOID/OAM 认证态。
				 *   GPON/XGPON 的 SN+密码 / PLOAM 认证不写这个节点 ⇒ 旧判据硬绑
				 *   「LOID AuthStatus」会把成功的 SN+密码注册误报成失败。
				 *   非 EPON 一律以「后端已报注册终态」为准。 */
				var aok = true;
				if (epon) aok = mauth ? (mauth[1] !== '0') : rs.authenticated;
				stEl.innerHTML = '';
				if (aok) {
					stEl.appendChild(E('div', { 'class': 'xg040-badge xg040-ok' },
						['✓ 已注册成功' + (epon && mauth ? '（LOID AuthStatus=' + mauth[1] + '）' : '（认证通过）')]));
					/* [2026-09-27 用户令] 重启提醒已前置到 MPCP 注册阶段弹出，这里不再二次弹窗；
					 * 仅补一句提示，避免用户误以为还可一键重启。 */
					stEl.appendChild(E('div', { 'class': 'xg040-note' },
						['⚠ 注册成功后，若上行 / 业务接口无法获取 IP 或拨不上号，请重启设备（约 1~2 分钟）——'
							+ '实测首次注册后 TR069 等业务通道需重启才能拿到 IP。']));
				} else {
					stEl.appendChild(E('div', { 'class': 'xg040-errbox' },
						['△ MPCP 已注册，但 LOID 未认证通过（AuthStatus=' + (mauth ? mauth[1] : '未知') + '）：'
							+ 'OLT 不会下发业务。请核对 LOID / 认证方式 / 密码与 OLT 侧登记是否一致。']));
				}
				self.fetch();
				return;
			}
			if (/重新注册完成: 未注册/.test(log)) {
				stEl.innerHTML = '';
				stEl.appendChild(E('div', { 'class': 'xg040-errbox' },
					['✗ 未注册：后端已依次尝试 重启认证栈 / 重拉 PON 编排链 / 兜底整机重启。请核对 LOID 与 OLT 登记是否一致（无光/光纤未插也会如此）。']));
				return;
			}
			/* ★ z36（铁律 132）：删掉"MPCP 一注册就自报成功"的早退。
			 *   EPON 上 MPCP 注册（state=8）只代表拿到 LLID，重拉认证栈后很快就成立；
			 *   而 OLT 下发业务的前置是 LOID 经 OAM 认证通过。旧版在这里就报
			 *   「✓ 已注册」并停止轮询 ⇒ 后端此时往往还在拉认证栈、认证尚未重做，
			 *   用户看到"已注册"却仍无业务，误判成"修复无效"。
			 *   ⇒ 成功与否一律以后端终态日志为准，这里只显示实时进度。 */
			stEl.textContent = '状态：进行中…（已等待 ' + (n * 3) + ' 秒）'
				+ '　MPCP：' + (rs.registered ? '已注册' : '未注册')
				+ (epon ? '　LOID 认证：' + (rs.authenticated ? '通过' : '未通过')
				        : '　SN/PLOAM 认证：以注册终态为准');
			setTimeout(function () { self._pollRereg(stEl, logEl, n + 1); }, 3000);
		}).catch(function (e) {
			/* ★ P1-1: 旧版只写文案不重排 ⇒ 一次瞬时 XHR 超时整个进度循环死掉 */
			stEl.textContent = '轮询出错（3 秒后重试）：' + e;
			setTimeout(function () { self._pollRereg(stEl, logEl, n + 1); }, 3000);
		});
	},
		handleSaveApply: null, handleSave: null, handleReset: null
});
