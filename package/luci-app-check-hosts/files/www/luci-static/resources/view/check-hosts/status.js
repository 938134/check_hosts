'use strict';
'require view';
'require ui';
'require request';

const CGI = '/cgi-bin/check-hosts';

function fetchJSON(action, method, content) {
	return request.request(CGI + '?action=' + action, {
		method: method || 'GET',
		content: content,
		headers: content ? { 'Content-Type': 'application/x-www-form-urlencoded' } : {}
	}).then(r => r.json());
}

function b64encode(str) {
	return btoa(unescape(encodeURIComponent(str)));
}

function section(title, hint, body) {
	return E('section', { class: 'cbi-section' }, [
		E('h3', { class: 'cbi-section-title' }, [
			title,
			hint ? E('span', { style: 'float:right;font-size:12px;font-weight:400;color:var(--muted-foreground)' }, hint) : ''
		]),
		body
	]);
}

return view.extend({
	load: function () {
		return Promise.all([fetchJSON('config'), fetchJSON('status')]);
	},

	render: function (data) {
		const cfg = data[0] || {};
		const st = data[1] || {};
		const self = this;
		this.pollTimer = null;

		// ① 域名列表
		this.domainsEl = E('textarea', {
			id: 'ch-domains',
			rows: 9,
			spellcheck: 'false',
			style: 'width:100%;font-family:monospace;line-height:1.6'
		}, (cfg.domains || []).join('\n'));

		const secDomains = section('域名列表', '一行一个 URL · 默认取自脚本 domains.txt',
			E('div', { class: 'cbi-section-node' }, this.domainsEl));

		// ② 运行周期
		const opts = [
			['6h', '每 6 小时'],
			['12h', '每 12 小时'],
			['daily', '每天 06:00'],
			['weekly', '每周'],
			['manual', '仅手动']
		];
		this.scheduleEl = E('select', { id: 'ch-schedule' },
			opts.map(o => E('option', { value: o[0] }, o[1])));
		this.scheduleEl.value = cfg.schedule || '6h';

		const secSchedule = section('运行周期', '其余用脚本默认值',
			E('div', {}, [
				E('div', { style: 'display:flex;align-items:center;gap:12px' }, [
					E('label', {}, '定时执行'),
					this.scheduleEl
				]),
				E('p', { class: 'cbi-help', style: 'margin-top:10px' },
					'默认：scores=3 · timeout=8s · 优先国内段 · 输出 ' +
					(cfg.output || '/usr/share/check-hosts/hosts') +
					' · 无可达 IP 沿用上次')
			]));

		// ③ 运行与实时日志
		this.statusEl = E('span', { style: 'font-size:12px' }, '');
		this.logEl = E('pre', {
			id: 'ch-log',
			style: 'background:var(--muted);padding:10px 12px;border-radius:var(--border-radius-md);font-family:monospace;font-size:12px;line-height:1.7;max-height:320px;overflow:auto;white-space:pre-wrap'
		}, '');

		const runBtn = E('button', {
			class: 'btn',
			click: function () { self.handleRun(); }
		}, '立即运行');

		const secRun = section('运行与实时日志', '点击后逐行实时刷新',
			E('div', {}, [
				E('div', { style: 'display:flex;align-items:center;gap:12px;margin-bottom:10px' }, [
					runBtn,
					this.statusEl
				]),
				this.logEl
			]));

		// 底部按钮
		const saveBtn = E('button', {
			class: 'btn primary',
			click: function () { self.handleSave(); }
		}, '保存并应用');
		const resetBtn = E('button', {
			class: 'btn',
			click: function () {
				self.domainsEl.value = (cfg.domains || []).join('\n');
				self.scheduleEl.value = cfg.schedule || '6h';
			}
		}, '重置');

		const body = E('div', { class: 'cbi-map' }, [
			E('div', { class: 'cbi-title' }, 'Anchor 锚定'),
			E('p', { style: 'color:var(--muted-foreground);margin:0 0 16px' },
				'境内出口 SNI 实测 · 锚定可达 IP 到 hosts · 与 AdGuard Home 无关'),
			secDomains,
			secSchedule,
			secRun,
			E('div', { style: 'display:flex;gap:10px;margin:12px 0' }, [saveBtn, resetBtn])
		]);

		this.updateStatus(st);
		if (st.state === 'running')
			this.startPoll();

		return body;
	},

	updateStatus: function (st) {
		const log = st.log || [];
		this.logEl.textContent = log.join('\n');
		this.logEl.scrollTop = this.logEl.scrollHeight;
		if (st.state === 'running') {
			this.statusEl.textContent = '运行中 ' + (st.done || 0) + '/' + (st.total || 0);
		} else if (st.state === 'done') {
			this.statusEl.textContent = '上次运行完成 · 成功 ' + (st.ok || 0) + '/' + (st.total || 0);
		} else {
			this.statusEl.textContent = '尚未运行';
		}
		if (st.state !== 'running')
			this.stopPoll();
	},

	startPoll: function () {
		if (this.pollTimer)
			return;
		const self = this;
		this.pollTimer = setInterval(function () {
			fetchJSON('status')
				.then(function (st) { self.updateStatus(st); })
				.catch(function () { self.stopPoll(); });
		}, 1000);
	},

	stopPoll: function () {
		if (this.pollTimer) {
			clearInterval(this.pollTimer);
			this.pollTimer = null;
		}
	},

	handleRun: function () {
		const self = this;
		fetchJSON('run')
			.then(function () {
				self.statusEl.textContent = '运行中...';
				self.startPoll();
			})
			.catch(function (e) {
				ui.addNotification(null, E('p', {}, '启动失败：' + e));
			});
	},

	handleSave: function () {
		const self = this;
		const text = this.domainsEl.value || '';
		const lines = text.split('\n').map(s => s.trim()).filter(s => s.length > 0);
		if (!lines.length) {
			ui.addNotification(null, E('p', {}, '域名列表不能为空'));
			return;
		}
		const body = 'schedule=' + encodeURIComponent(this.scheduleEl.value) +
			'&domains=' + encodeURIComponent(b64encode(lines.join('\n')));
		fetchJSON('save', 'POST', body)
			.then(function (r) {
				if (r && r.saved)
					ui.addNotification(null, E('p', {}, '已保存并应用，周期：' + r.schedule));
				else
					ui.addNotification(null, E('p', {}, '保存失败'));
			})
			.catch(function (e) {
				ui.addNotification(null, E('p', {}, '保存失败：' + e));
			});
	}
});
