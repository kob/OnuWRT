'use strict';
'require view';
'require rpc';
'require ui';
'require baseclass';

/*
 * xg040/common —— XG040 LuCI2 视图共享组件
 *
 * 提供: CSS、转义、卡片、dump 文本块、ubus 调用封装、按钮。
 * 各页面用 'require view/xg040/common as common' 引入。
 */

var CSS = `
/* ============================================================
 * xg040 LuCI 统一样式（注入点：common.js 的 CSS 常量）
 * ------------------------------------------------------------
 * 作用域：所有 view/xg040/*.js 的根容器 .xg040 之内。
 * 设计目标：把原来「标签 + 裸控件 + 一条细线」的零散表单，
 *           收进卡片化的设置框，补齐圆角 / focus ring / hover /
 *           状态色 / 暗色适配，视觉对齐 argon 主题。
 * ⚠️ 本文件由 tools 脚本折叠进 common.js —— 改完必须重新生成。
 * ============================================================ */

/* ---- 设计令牌（亮色） ---- */
.xg040{
  --x-fg:#2b2f36; --x-strong:#111827; --x-muted:#7c8593;
  --x-border:#e4e8ee; --x-line:#d3d9e2;
  --x-card:#ffffff; --x-card2:#f6f8fa; --x-hover:#eef2f7;
  --x-input:#ffffff; --x-btn:#ffffff; --x-code:#f7f9fb;
  --x-accent:#2f6fed; --x-accent2:#1d4ed8; --x-soft:#eaf1fe; --x-ring:rgba(47,111,237,.18);
  --x-ok:#12b76a; --x-warn:#f59e0b; --x-err:#e5484d; --x-info:#3d8fd6;
  --x-okbg:#e7f8ef; --x-okbd:#b7ebcd; --x-okfg:#0a7f45;
  --x-warnbg:#fff4e5; --x-warnbd:#fbd9a5; --x-warnfg:#8a5300;
  --x-errbg:#fdecec; --x-errbd:#f8c9cb; --x-errfg:#8f2226;
  --x-sh:0 1px 2px rgba(16,24,40,.05), 0 1px 3px rgba(16,24,40,.06);
  --x-sh2:0 6px 16px rgba(16,24,40,.12);
  color:var(--x-fg); font-size:13px; line-height:1.6;
}

/* ---- 设计令牌（暗色：跟随系统） ---- */
@media (prefers-color-scheme:dark){
  .xg040{
    --x-fg:#e8eaed; --x-strong:#f5f6f8; --x-muted:#9aa2ad;
    --x-border:#33363d; --x-line:#454a54;
    --x-card:#1e2024; --x-card2:#252830; --x-hover:#2c3038;
    --x-input:#20232a; --x-btn:#2a2e36; --x-code:#171a1f;
    --x-accent:#6f9bff; --x-accent2:#8fb0ff; --x-soft:#24304a; --x-ring:rgba(111,155,255,.22);
    --x-ok:#3dd68c; --x-warn:#f7b955; --x-err:#ff6369; --x-info:#82b8f0;
    --x-okbg:#14301f; --x-okbd:#235c39; --x-okfg:#6ee7a5;
    --x-warnbg:#33250f; --x-warnbd:#5c4419; --x-warnfg:#f7b955;
    --x-errbg:#3a2226; --x-errbd:#5c3238; --x-errfg:#ffb3b7;
    --x-sh:0 1px 2px rgba(0,0,0,.30); --x-sh2:0 6px 16px rgba(0,0,0,.45);
  }
}

/* ---- 设计令牌（暗色：主题自带 html.dark 时） ---- */
html.dark .xg040{
  --x-fg:#e8eaed; --x-strong:#f5f6f8; --x-muted:#9aa2ad;
  --x-border:#33363d; --x-line:#454a54;
  --x-card:#1e2024; --x-card2:#252830; --x-hover:#2c3038;
  --x-input:#20232a; --x-btn:#2a2e36; --x-code:#171a1f;
  --x-accent:#6f9bff; --x-accent2:#8fb0ff; --x-soft:#24304a; --x-ring:rgba(111,155,255,.22);
  --x-ok:#3dd68c; --x-warn:#f7b955; --x-err:#ff6369;
  --x-okbg:#14301f; --x-okbd:#235c39; --x-okfg:#6ee7a5;
  --x-warnbg:#33250f; --x-warnbd:#5c4419; --x-warnfg:#f7b955;
  --x-errbg:#3a2226; --x-errbd:#5c3238; --x-errfg:#ffb3b7;
  --x-sh:0 1px 2px rgba(0,0,0,.30); --x-sh2:0 6px 16px rgba(0,0,0,.45);
}

/* ---- 标题与说明 ---- */
.xg040 h2{margin:0 0 14px; font-size:20px; font-weight:600; color:var(--x-strong); letter-spacing:.2px}
.xg040 h3{color:var(--x-strong)}
.xg040-note{margin:6px 0 12px; font-size:12px; color:var(--x-muted); line-height:1.75}
.xg040-note b,.xg040-note strong{color:var(--x-fg)}

/* ---- 区块 ---- */
.xg040-sec{margin:18px 0; padding:16px 18px 18px;
  background:var(--x-card); border:1px solid var(--x-border);
  border-radius:14px; box-shadow:var(--x-sh)}
.xg040-sec>h3{margin:0 0 14px; padding:0 0 10px 12px; font-size:14px; font-weight:600;
  border-bottom:1px solid var(--x-border); position:relative}
.xg040-sec>h3::before{content:""; position:absolute; left:0; top:3px; bottom:9px;
  width:3px; border-radius:3px; background:var(--x-accent)}

/* ============================================================
 * 设置框（表单）
 * ============================================================ */
.xg040-fields{display:grid; grid-template-columns:repeat(auto-fill,minmax(360px,1fr));
  gap:2px 14px; padding:8px 10px; margin:0;
  background:var(--x-card2); border:1px solid var(--x-border); border-radius:12px}
.xg040-field{display:flex; align-items:center; gap:10px;
  min-height:36px; padding:4px 8px; border-radius:9px;
  font-size:12px; transition:background .15s}
.xg040-field:hover{background:var(--x-hover)}
.xg040-fk{flex:0 0 148px; text-align:right; color:var(--x-muted);
  line-height:1.35; word-break:break-word}
.xg040-fv{flex:1 1 auto; min-width:0; color:var(--x-fg); word-break:break-all;
  font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace; font-size:12px}

/* ---- 输入控件 ---- */
.xg040 .cbi-input-text,.xg040 .cbi-input-password,.xg040 .cbi-input-select,
.xg040 input[type=text],.xg040 input[type=password],.xg040 select,.xg040 textarea{
  flex:1 1 auto; min-width:0; height:32px; padding:0 10px;
  box-sizing:border-box; font-size:13px; font-family:inherit;
  color:var(--x-fg); background:var(--x-input);
  border:1px solid var(--x-line); border-radius:9px;
  outline:none; transition:border-color .15s, box-shadow .15s, background .15s}
.xg040 textarea{height:auto; min-height:64px; padding:8px 10px; line-height:1.5; resize:vertical}
.xg040 select{padding-right:24px; cursor:pointer}
.xg040 .cbi-input-text:hover,.xg040 .cbi-input-password:hover,.xg040 .cbi-input-select:hover,
.xg040 input[type=text]:hover,.xg040 input[type=password]:hover,
.xg040 select:hover,.xg040 textarea:hover{border-color:#b9c2cf}
.xg040 .cbi-input-text:focus,.xg040 .cbi-input-password:focus,.xg040 .cbi-input-select:focus,
.xg040 input[type=text]:focus,.xg040 input[type=password]:focus,
.xg040 select:focus,.xg040 textarea:focus{
  border-color:var(--x-accent); box-shadow:0 0 0 3px var(--x-ring); background:var(--x-card)}
.xg040 input::placeholder,.xg040 textarea::placeholder{color:var(--x-muted); opacity:.75}
.xg040 input:disabled,.xg040 select:disabled,.xg040 textarea:disabled{opacity:.55; cursor:not-allowed}

/* ---- 复选框 ---- */
.xg040 input[type=checkbox]{width:16px; height:16px; margin:0 6px 0 0;
  accent-color:var(--x-accent); cursor:pointer; vertical-align:-2px}
.xg040 label{display:inline-flex; align-items:center; gap:3px;
  font-size:12px; color:var(--x-fg); cursor:pointer}

/* ============================================================
 * 按钮
 * ============================================================ */
.xg040 .btn,.xg040 .cbi-button,.xg040 button{
  display:inline-flex; align-items:center; justify-content:center;
  height:32px; padding:0 15px; margin:0;
  font-size:13px; font-weight:500; font-family:inherit; line-height:1;
  color:var(--x-fg); background:var(--x-btn);
  border:1px solid var(--x-line); border-radius:9px;
  cursor:pointer; white-space:nowrap;
  transition:background .15s, border-color .15s, color .15s, transform .1s, box-shadow .15s}
.xg040 .btn:hover,.xg040 .cbi-button:hover,.xg040 button:hover{
  background:var(--x-hover); border-color:var(--x-accent); color:var(--x-accent2)}
.xg040 .btn:active,.xg040 .cbi-button:active,.xg040 button:active{transform:translateY(1px)}
.xg040 .cbi-button-apply,.xg040 .cbi-button-save,.xg040 .cbi-button-positive,
.xg040 .btn.primary,.xg040 .cbi-button-primary{
  color:#fff; background:var(--x-accent); border-color:var(--x-accent)}
.xg040 .cbi-button-apply:hover,.xg040 .cbi-button-save:hover,
.xg040 .btn.primary:hover,.xg040 .cbi-button-primary:hover{
  color:#fff; background:var(--x-accent2); border-color:var(--x-accent2); box-shadow:var(--x-sh2)}
.xg040 .cbi-button-remove,.xg040 .cbi-button-reset,.xg040 .cbi-button-negative,
.xg040 .btn.danger,.xg040 .cbi-button-danger{
  color:#fff; background:var(--x-err); border-color:var(--x-err)}
.xg040 .cbi-button-remove:hover,.xg040 .cbi-button-reset:hover,
.xg040 .btn.danger:hover,.xg040 .cbi-button-danger:hover{
  color:#fff; background:#c93b40; border-color:#c93b40; box-shadow:var(--x-sh2)}
.xg040 button:disabled,.xg040 .cbi-button:disabled{opacity:.5; cursor:default; transform:none; box-shadow:none}

/* ============================================================
 * 状态卡片
 * ============================================================ */
.xg040-summary{display:flex; flex-wrap:wrap; gap:10px; margin-bottom:14px}
.xg040-card{position:relative; min-width:150px; flex:1 1 190px;
  padding:12px 14px; background:var(--x-card);
  border:1px solid var(--x-border); border-left:3px solid var(--x-line);
  border-radius:12px; box-shadow:var(--x-sh)}
.xg040-summary>.xg040-card{transition:transform .15s, box-shadow .15s}
.xg040-summary>.xg040-card:hover{transform:translateY(-2px); box-shadow:var(--x-sh2)}
.xg040-ok{border-left-color:var(--x-ok)}
.xg040-warn{border-left-color:var(--x-warn)}
.xg040-err{border-left-color:var(--x-err)}
/* [2026-09-27 z49] info 卡（OLT 设备/PON 模式/ONU 形态/FEC 状态等）：数值大字淡蓝 */
.xg040-info{border-left-color:var(--x-info)}
.xg040-label{font-size:12px; color:var(--x-muted); margin-bottom:3px; line-height:1.4}
.xg040-val{font-size:18px; font-weight:600; color:var(--x-strong); margin:2px 0;
  line-height:1.35; word-break:break-all;
  font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace}
.xg040-ok .xg040-val{color:var(--x-ok)}
.xg040-warn .xg040-val{color:var(--x-warn)}
.xg040-err .xg040-val{color:var(--x-err)}
.xg040-info .xg040-val{color:var(--x-info)}
.xg040-sub{font-size:12px; color:var(--x-muted); margin-top:4px; line-height:1.5; word-break:break-all}
.xg040-wide{flex-basis:100%}

/* ---- 状态药丸（对齐原版 .svc-tag / .vlan-state） ---- */
.xg040-badge{display:inline-flex; align-items:center; flex:none; min-width:0;
  padding:2px 10px; margin:0 5px 4px 0; border-radius:99px;
  font-size:11px; font-weight:500; line-height:1.6; white-space:nowrap;
  background:var(--x-card2); border:1px solid var(--x-border); color:var(--x-muted)}
.xg040-badge.xg040-ok{background:var(--x-okbg); border-color:var(--x-okbd); color:var(--x-okfg)}
.xg040-badge.xg040-warn{background:var(--x-warnbg); border-color:var(--x-warnbd); color:var(--x-warnfg)}
.xg040-badge.xg040-err{background:var(--x-errbg); border-color:var(--x-errbd); color:var(--x-errfg)}

/* ---- 进度条 ---- */
.xg040-bar{height:6px; background:var(--x-border); border-radius:99px; overflow:hidden; margin-top:6px}
.xg040-bar>i{display:block; height:100%; background:var(--x-accent); border-radius:99px; transition:width .3s}
.xg040-bar>i[class*=r]{background:var(--x-accent)}
.xg040-bar>i[class*=g]{background:var(--x-ok)}
.xg040-bar>i[class*=b]{background:var(--x-warn)}

/* ============================================================
 * 文本块 / 表格 / 提示 / 折叠
 * ============================================================ */
.xg040-dump{background:var(--x-code); border:1px solid var(--x-border);
  border-radius:12px; padding:12px 14px; margin:10px 0;
  white-space:pre-wrap; word-break:break-word; color:var(--x-fg);
  font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;
  font-size:12px; line-height:1.6; max-height:420px; overflow:auto}
.xg040-dump::-webkit-scrollbar{width:9px; height:9px}
.xg040-dump::-webkit-scrollbar-track{background:transparent}
.xg040-dump::-webkit-scrollbar-thumb{background:var(--x-line); border-radius:9px}
.xg040-dump::-webkit-scrollbar-thumb:hover{background:var(--x-muted)}

.xg040 table{width:100%; border-collapse:separate; border-spacing:0; margin:10px 0; font-size:12px;
  border:1px solid var(--x-border); border-radius:12px; overflow:hidden}
.xg040 table th,.xg040 table td{padding:8px 12px; text-align:left; vertical-align:top;
  border-bottom:1px solid var(--x-border)}
.xg040 table th{background:var(--x-card2); font-weight:600; color:var(--x-strong); white-space:nowrap}
.xg040 table tr:last-child>td{border-bottom:0}
.xg040 table tbody>tr:hover>td{background:var(--x-hover)}

.xg040-errbox{background:var(--x-errbg); border:1px solid var(--x-errbd);
  border-left:3px solid var(--x-err); border-radius:10px;
  padding:10px 12px; margin:10px 0; font-size:12px; color:var(--x-errfg); line-height:1.6}

.xg040 details{margin:12px 0; background:var(--x-card);
  border:1px solid var(--x-border); border-radius:12px; overflow:hidden}
.xg040 details>summary{cursor:pointer; padding:9px 14px; user-select:none;
  font-size:13px; font-weight:600; color:var(--x-strong); background:var(--x-card2)}
.xg040 details[open]>summary{border-bottom:1px solid var(--x-border)}
.xg040 details>.xg040-dump{margin:0; border:0; border-radius:0}

/* ============================================================
 * 窄屏：设置框改竖排
 * ============================================================ */
@media (max-width:820px){
  .xg040-fields{grid-template-columns:1fr; gap:2px}
  .xg040-field{flex-direction:column; align-items:stretch; gap:5px; padding:8px}
  .xg040-fk{flex:none; text-align:left}
  .xg040-val{font-size:16px}
}
`;

function esc(s) {
	if (s === null || s === undefined) return '';
	return String(s)
		.replace(/&/g, '&amp;').replace(/</g, '&lt;')
		.replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}

/* 卡片: card('标签', '值', '副标题', 'ok'|'warn'|'err'|null) */
function card(label, val, sub, state) {
	return E('div', {
		'class': 'xg040-card' + (state ? ' xg040-' + state : '')
	}, [
		E('div', { 'class': 'xg040-label' }, [label]),
		E('div', { 'class': 'xg040-val' }, [val]),
		sub ? E('div', { 'class': 'xg040-sub' }, [sub]) : ''
	]);
}

/* 纯文本 dump 块 */
function dumpBlock(text, maxheight) {
	var st = maxheight ? { 'class': 'xg040-dump', 'style': 'max-height:' + maxheight + 'px' }
	                   : { 'class': 'xg040-dump' };
	return E('pre', st, [String(text || '')]);
}

/* key/value 字段网格 */
function fields(obj) {
	var rows = [];
	var keys = Object.keys(obj || {});
	keys.sort();
	for (var i = 0; i < keys.length; i++) {
		rows.push(E('div', { 'class': 'xg040-field' }, [
			E('span', { 'class': 'xg040-fk' }, [keys[i]]),
			E('span', { 'class': 'xg040-fv' }, [String(obj[keys[i]])])
		]));
	}
	if (!rows.length) rows.push(E('div', { 'class': 'xg040-note' }, ['（无字段）']));
	return E('div', { 'class': 'xg040-fields' }, rows);
}

/* 带标题的区块 */
function section(title) {
	var children = Array.prototype.slice.call(arguments, 1);
	return E('div', { 'class': 'xg040-sec' },
		[E('h3', {}, [title])].concat(children));
}

/* 样式注入（每个页面 render 时调用一次） */
function style() {
	return E('style', { 'type': 'text/css' }, [CSS]);
}

/* 声明一个 ubus 调用: d('getStatus', ['details'])  ->  可调用的函数 */
function d(method, params) {
	return rpc.declare({ object: 'luci.xg040', method: method, params: params || [] });
}

/* 简单动作按钮: button('文本', 'primary'|'danger'|null, onclick) */
function button(text, kind, onclick) {
	return E('button', {
		'class': 'btn cbi-button' + (kind ? ' cbi-button-' + kind : ''),
		'click': onclick
	}, [text]);
}

/* 执行一个 ubus 方法并把输出塞进指定容器 */
function runInto(object, method, params, container, btn) {
	if (btn) { btn.disabled = true; btn.textContent = '执行中…'; }
	return Promise.resolve(rpc.declare({
		object: object, method: method, params: params || []
	})()).then(function (res) {
		container.innerHTML = '';
		if (res && res.error) {
			container.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(res.error)]));
		} else {
			container.appendChild(dumpBlock(res && res.output !== undefined ? res.output : JSON.stringify(res, null, 2)));
		}
		if (btn) { btn.disabled = false; btn.textContent = '执行'; }
	}).catch(function (err) {
		container.innerHTML = '';
		container.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(err)]));
		if (btn) { btn.disabled = false; btn.textContent = '执行'; }
	});
}

/*
 * 通用页面构造器 —— 用于「读若干方法 + 若干按钮」的标准页
 *
 * cfg = {
 *   title:   '页面标题',
 *   note:    '说明文字'（可选）,
 *   loads:   [ { method:'getXxx', title:'区块标题', kind:'fields'|'dump'|'text', key:'字段名' } ],
 *   actions: [ { label:'按钮', kind:'primary'|'danger'|null, method:'chainStart' } ]
 * }
 *
 * kind:
 *   fields -> 取 res.fields 渲染 key/value 网格（没有则回落 raw）
 *   dump   -> 取 res.raw 渲染文本块
 *   text   -> 取 res[key] 渲染文本块
 */
function genericPage(cfg) {
	var loads = cfg.loads || [];
	var actions = cfg.actions || [];

	function renderLoad(res, L) {
		if (!L) return E('div', {}, []);
		if (L.kind === 'fields') {
			if (res && res.fields && Object.keys(res.fields).length) return fields(res.fields);
			return dumpBlock((res && res.raw) || JSON.stringify(res, null, 2));
		}
		if (L.kind === 'text') {
			var v = res && res[L.key] !== undefined ? res[L.key] : '';
			return dumpBlock(v);
		}
		return dumpBlock((res && res.raw) || JSON.stringify(res, null, 2));
	}

	return view.extend({
		render: function () {
			var kids = [style(), E('h2', {}, [cfg.title || ''])];
			if (cfg.note) kids.push(E('div', { 'class': 'xg040-note' }, [cfg.note]));

			for (var i = 0; i < loads.length; i++) {
				kids.push(E('div', { 'id': 'ld-' + i }, [card('加载中', '…')]));
			}

			if (actions.length) {
				var btns = [];
				var self = this;
				(function (self) {
					for (var j = 0; j < actions.length; j++) {
						(function (a) {
							btns.push(button(a.label, a.kind, function () {
								self.doAction(a);
							}));
						})(actions[j]);
					}
				})(self);
				kids.push(section('操作',
					E('div', { 'style': 'display:flex;gap:8px;flex-wrap:wrap' }, btns),
					E('div', { 'id': 'act-out' }, [])));
			}

			this.fetch();
			return E('div', { 'class': 'xg040' }, kids);
		},

		fetch: function () {
			var self = this;
			var ps = [];
			for (var i = 0; i < loads.length; i++) {
				ps.push(d(loads[i].method, loads[i].params || [])());
			}
			return Promise.all(ps).then(function (res) {
				for (var i = 0; i < res.length; i++) {
					var box = document.getElementById('ld-' + i);
					if (!box) continue;
					box.innerHTML = '';
					box.appendChild(section(loads[i].title || loads[i].method,
						renderLoad(res[i], loads[i])));
				}
			}).catch(function (e) { console.error('[xg040]', e); });
		},

		doAction: function (a) {
			var out = document.getElementById('act-out');
			var self = this;
			if (!out) return;
			out.innerHTML = '';
			out.appendChild(E('div', { 'class': 'xg040-note' }, ['执行中…']));
			var fn = d(a.method, a.params || []);
			fn.apply(null, a.args || []).then(function (r) {
				out.innerHTML = '';
				if (r && r.error) out.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
				else out.appendChild(dumpBlock((r && r.output) || JSON.stringify(r, null, 2)));
				self.fetch();
			}).catch(function (e) {
				out.innerHTML = '';
				out.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
			});
		},

		handleSaveApply: null, handleSave: null, handleReset: null
	});
}

/*
 * 诊断命令页构造器 —— 页面列出一组只读诊断命令，点击执行
 *
 * cfg = {
 *   title, note,
 *   method: 'getOmci' | 'getOam'（页面加载时取一次的概要）,
 *   cmds: [ { label:'ONU SN', cmd:'omcicfgCmd get sn' } ]
 * }
 *
 * ⚠️ cmd 必须命中后端 CMDPAT 白名单，否则后端返回「命令不在白名单内（已拒绝）」。
 */
function commandPage(cfg) {
	var runCmd = rpc.declare({
		object: 'luci.xg040', method: 'runCommand', params: ['cmd']
	});
	var getPonMode = rpc.declare({ object: 'luci.xg040', method: 'getPonMode' });

	/* 从 getPonMode 结果推断模式家族: xepon / xgpon / gpon / unknown
	   ⚠ 顺序关键: xgpon 必须先于 gpon，否则 xgpon1 会被 *gpon* 误吞 */
	function modeFamily(r) {
		var s = String(((r && r.fields) || {}).mode || '').toLowerCase();
		if (!s) s = String((r && r.raw) || '').toLowerCase();
		if (s.indexOf('xepon') >= 0 || s.indexOf('epon') >= 0) return 'xepon';
		if (s.indexOf('xgpon') >= 0) return 'xgpon';
		if (s.indexOf('gpon') >= 0) return 'gpon';
		return 'unknown';
	}

	return view.extend({
		render: function () {
			var kids = [style(), E('h2', {}, [cfg.title || ''])];
			if (cfg.note) kids.push(E('div', { 'class': 'xg040-note' }, [cfg.note]));

			kids.push(E('div', { 'id': 'cmd-mode' }, []));
			if (cfg.method || cfg.methodByMode)
				kids.push(E('div', { 'id': 'cmd-head' }, [card('加载中', '…')]));
			kids.push(E('div', { 'id': 'cmd-rows' }, []));
			kids.push(section('输出', E('div', { 'id': 'cmd-out' }, [])));

			var self = this;
			var need = false;
			if (cfg.methodByMode) need = true;
			(cfg.cmds || []).forEach(function (c) { if (c.modes) need = true; });

			if (need) {
				getPonMode().then(function (r) {
					var m = modeFamily(r);
					self.paintMode(m, r);
					self.paintRows(m);
					self.fetch(m);
				}).catch(function (e) {
					console.error('[xg040-mode]', e);
					self.paintMode('unknown', null);
					self.paintRows('unknown');
					self.fetch('unknown');
				});
			} else {
				self.paintRows(null);
				if (cfg.method) self.fetch(null);
			}
			return E('div', { 'class': 'xg040' }, kids);
		},

		paintMode: function (m, r) {
			var box = document.getElementById('cmd-mode');
			if (!box) return;
			box.innerHTML = '';
			var f = (r && r.fields) || {};
			var kids = [E('div', { 'class': 'xg040-fields' }, [
				E('div', { 'class': 'xg040-field' }, [
					E('span', { 'class': 'xg040-fk' }, ['模式家族']),
					E('span', { 'class': 'xg040-fv' }, [String(m)])
				])
			])];
			if (Object.keys(f).length) kids.push(fields(f));
			box.appendChild(section('当前 PON 模式', kids[0], kids[1] || ''));
		},

		paintRows: function (m) {
			var box = document.getElementById('cmd-rows');
			if (!box) return;
			box.innerHTML = '';
			var rows = [];
			var self = this;
			(cfg.cmds || []).forEach(function (c) {
				if (c.modes && m && c.modes.indexOf(m) < 0) return;
				rows.push(E('div', { 'class': 'xg040-field' }, [
					E('span', { 'class': 'xg040-fk' }, [c.label]),
					E('span', { 'class': 'xg040-fv' }, [c.cmd]),
					button('执行', null, function () { self.run(c); })
				]));
			});
			if (!rows.length) {
				box.appendChild(section('诊断命令',
					E('div', { 'class': 'xg040-note' },
						['当前模式（' + (m || '未知') + '）下没有适用的诊断命令。'])));
				return;
			}
			box.appendChild(section(m ? ('诊断命令（' + m + '）') : '诊断命令',
				E('div', { 'class': 'xg040-fields' }, rows)));
		},

		fetch: function (m) {
			var meth = (m && cfg.methodByMode) ? (cfg.methodByMode[m] || cfg.method) : cfg.method;
			if (!meth) {
				/* 模式未知 / 该模式没配概要方法 —— 别把「加载中…」永久留在页面上 */
				var hb = document.getElementById('cmd-head');
				if (hb) {
					hb.innerHTML = '';
					hb.appendChild(section('概要', E('div', { 'class': 'xg040-note' },
						['当前模式（' + (m || '未知') + '）没有对应的概要接口。'])));
				}
				return;
			}
			d(meth)().then(function (r) {
				var box = document.getElementById('cmd-head');
				if (!box) return;
				box.innerHTML = '';
				box.appendChild(section('概要', fields(r || {})));
			}).catch(function (e) {
				console.error('[xg040]', e);
				var eb = document.getElementById('cmd-head');
				if (eb) {
					eb.innerHTML = '';
					eb.appendChild(section('概要',
						E('div', { 'class': 'xg040-errbox' }, [String(e)])));
				}
			});
		},

		run: function (c) {
			var out = document.getElementById('cmd-out');
			if (!out) return;
			out.innerHTML = '';
			out.appendChild(E('div', { 'class': 'xg040-note' }, ['执行: ' + c.cmd]));
			runCmd(c.cmd).then(function (r) {
				out.innerHTML = '';
				if (r && r.error) out.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(r.error)]));
				else out.appendChild(dumpBlock((r && r.output) || ''));
			}).catch(function (e) {
				out.innerHTML = '';
				out.appendChild(E('div', { 'class': 'xg040-errbox' }, [String(e)]));
			});
		},

		handleSaveApply: null, handleSave: null, handleReset: null
	});
}

return baseclass.extend({
	CSS: CSS,
	esc: esc,
	card: card,
	dump: dumpBlock,
	fields: fields,
	section: section,
	style: style,
	button: button,
	run: runInto,
	d: d,
	genericPage: genericPage,
	commandPage: commandPage
});
