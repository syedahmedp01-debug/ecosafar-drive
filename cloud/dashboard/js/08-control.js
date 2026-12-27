// ------------------------------------------------------------------ remote control, phones, messages, BMS settings
const CMDST = {done: ['p-charge', 'Done'], failed: ['p-bad', 'Failed'], waiting: ['p-warn', 'Waiting'], pending: ['p-drive', 'Sent'], cancelled: ['p-off', 'Cancelled'], expired: ['p-off', 'Expired']};
function controlTab(c, r) {
  const b = packOf(c);
  return [
    {id: 'ctl', title: 'Car control', w: 6, html: () => controlHtml(b)},
    {id: 'ph', title: 'Phones on this car', w: 6, html: () => wait(r, () => phonesHtml(r))},
    {id: 'cmd', title: 'Commands', w: 6, flush: true, html: () => wait(r, () => commandsHtml(r.commands || []))},
    {id: 'msg', title: 'Messages to the customer', w: 6, html: () => wait(r, () => messagesHtml(r.messages || []))},
    {id: 'set', title: 'BMS settings', meta: () => (b && b.set_t ? 'read ' + ago(b.set_t) : ''), html: () => settingsHtml(b)}
  ];
}
function controlHtml(b) {
  const sw = (b && b.switches) || {}, dsg = sw.discharge != null ? sw.discharge : (b ? b.dsg !== false : null);
  const row = (type, key, label, on, help) => '<div class="ctl"><div class="grow"><div class="h">' + esc(label) + '</div><div class="d">' + (on == null ? '' : 'Now <b>' + (on ? 'on' : 'off') + '</b>. ') + esc(help || '') + '</div></div>' + btn('switch', on === false ? 'Switch on' : 'Switch off', 'sm' + (on === false ? ' primary' : ''), arg(JSON.stringify([type, key, on === false, label]))) + '</div>';
  return '<div class="bigctl">' + btn('shutdown', ic('stop') + ' Shut down car', 'danger') + btn('allow', ic('play') + ' Allow driving', 'primary') + '</div><p class="note" style="margin:0 0 8px">Shut down means no power to the motor. If the car is moving, it waits until the car has stood still for 20 seconds, and the driver is told to park safely first.' + (dsg === false ? ' <b class="alarm">Driving power is off now.</b>' : '') + '</p>' +
    row('charge', '', 'Charging', b ? (sw.charge != null ? sw.charge : b.chg !== false) : null, 'Lets the charger fill the battery') + row('discharge', '', 'Driving power', dsg, 'Lets the battery feed the motor') + row('balancer', '', 'Balancer', sw.balancer != null ? sw.balancer : null, 'Evens out the cells') +
    JK.switches.filter(x => ['charge', 'discharge', 'balancer'].indexOf(x.key) < 0 && sw[x.key] != null).map(x => row('switch', x.key, x.label, sw[x.key], x.help)).join('') + '<p class="note">The phone connected to the car does it within about a minute, reads it back from the BMS and reports under Commands.</p>';
}
function sendCmd(args, msg) {
  const v = S.car;
  return api('command', Object.assign({vehicle: v}, args)).then(x => { if (hist(v)) S.hist[v] = Object.assign({}, hist(v), {commands: x.commands || []}); toast(msg); render(true); }, oops);
}
ACT.shutdown = () => ask('Shut down ' + S.car + '?\n\nThe motor gets no power until you allow driving again. If the car is moving, it waits until the car has stood still for 20 seconds; the driver is told to park safely.', 'Shut down', true).then(ok => { if (ok) sendCmd({type: 'shutdown', value: true}, 'Shut down sent'); });
ACT.allow = () => sendCmd({type: 'shutdown', value: false}, 'Allow driving sent');
ACT.switch = a => {
  const x = JSON.parse(a);
  ask(x[3] + ': switch ' + (x[2] ? 'on' : 'off') + '?' + (x[0] === 'discharge' && !x[2] ? '\n\nThe car gets no power (it waits until the car stands still).' : ''), x[2] ? 'Switch on' : 'Switch off', !x[2])
    .then(ok => { if (ok) sendCmd(x[0] === 'switch' ? {type: 'switch', key: x[1], value: x[2], label: x[3]} : {type: x[0], value: x[2]}, 'Sent to the car'); });
};
function settingsHtml(b) {
  const vals = (b && b.settings) || {}, list = JK.params.filter(p => !p.ro && vals[p.key] != null);
  if (!list.length) return emptyBox('info', 'The settings appear once the car\'s phone has read them from the BMS (EcoSafar Drive 2.7 or newer).');
  const groups = [...new Set(list.map(p => p.group))];
  return '<div style="columns:2 380px;column-gap:36px">' + groups.map(g => '<div style="break-inside:avoid"><h3 class="h3">' + esc(g) + '</h3>' + list.filter(p => p.group === g).map(p => '<div class="ctl"><div class="grow"><div class="h">' + esc(p.label) + '</div><div class="d">' + esc(p.min + ' to ' + p.max + ' ' + p.unit) + '</div></div><b class="num">' + Number(vals[p.key]).toFixed(p.dec) + ' ' + esc(p.unit) + '</b>' + btn('setting', 'Change', 'sm', arg(p.key)) + '</div>').join('') + '</div>').join('') + '</div>' +
    '<p class="note">Each value is checked here and again on the phone against the related limits before it is written, then read back from the BMS.</p>';
}
ACT.setting = key => {
  const p = JK.params.find(x => x.key === key), cur = packOf(carBy(S.car)).settings[key];
  modal('<h2>' + esc(p.label) + '</h2>' + (p.help ? '<p class="muted">' + esc(p.help) + '</p>' : '') + '<label class="f" style="margin-top:14px"><span>New value in ' + esc(p.unit) + ', now ' + Number(cur).toFixed(p.dec) + ', allowed ' + p.min + ' to ' + p.max + '</span><input id="sv" type="number" step="any" value="' + Number(cur).toFixed(p.dec) + '"></label><div class="err" id="se" role="alert"></div><div class="acts"><button class="btn" data-close>Cancel</button><button class="btn primary" id="sok">Send to the car</button></div>',
    (d, close) => $('#sok', d).addEventListener('click', () => {
      const x = parseFloat(String($('#sv', d).value).replace(',', '.'));
      if (!isFinite(x)) { $('#se', d).textContent = 'Enter a number'; return; }
      if (x < p.min || x > p.max) { $('#se', d).textContent = 'Allowed: ' + p.min + ' to ' + p.max + ' ' + p.unit; return; }
      close(); sendCmd({type: 'setting', key: p.key, value: x, label: p.label}, 'Setting sent');
    }));
};
function commandsHtml(list) {
  return list.length ? '<div class="scroll"><div class="list">' + list.slice(0, 30).map(c => {
    const s = CMDST[c.status] || ['p-off', esc(c.status)], open = c.status === 'pending' || c.status === 'waiting';
    return '<div class="row"><div><div class="t">' + esc(c.label || c.type) + '</div><div class="d">' + dt(c.created) + (c.phone ? ', by ' + esc(c.phone) : '') + (c.result ? '. ' + esc(c.result) : '') + '</div></div><div class="w"><span class="pill ' + s[0] + '">' + s[1] + '</span>' + (open ? btn('cancelCmd', 'Cancel', 'sm link', arg(c.id)) : '') + '</div></div>';
  }).join('') + '</div></div>' : emptyBox('send', 'No commands yet.');
}
ACT.cancelCmd = id => { const v = S.car; api('cancelCommand', {vehicle: v, id: id}).then(x => { if (hist(v)) S.hist[v] = Object.assign({}, hist(v), {commands: x.commands || []}); toast('Cancelled'); render(true); }, oops); };
function phonesHtml(r) {
  const ph = r.phones || [], logs = r.logs || [];
  return (ph.length ? ph.map(p => {
    const s = p.st || {}, on = p.status === 'active';
    return '<div class="ctl" style="align-items:flex-start;flex-wrap:wrap"><div class="grow" style="flex-basis:200px"><div class="h">' + esc(p.model || 'Phone') + (p.name ? ', ' + esc(p.name) : '') + (s.car ? ' <span class="pill p-charge">with the car</span>' : '') + (!on ? ' <span class="pill p-bad">' + esc(p.status) + '</span>' : '') + '</div><div class="d">' + (p.seen ? 'heard ' + ago(p.seen) : 'not heard yet') + (p.kind === 'web' ? ', My EcoSafar in a browser' : p.app ? ', app ' + esc(p.app) : '') + (p.phone ? ', ' + esc(p.phone) : '') + '</div>' +
      (s.phone ? '<div class="d" style="color:var(--warn)">Fix on this phone: ' + esc(s.phone) + '</div>' : '') + (s.gps ? '<div class="d" style="color:var(--warn)">Location: ' + esc(s.gps) + '</div>' : '') + '</div><div class="toolbar" style="margin:0;gap:6px">' + (on ? (p.kind === 'web' ? '' : btn('phRefresh', 'Send data now', 'sm', arg(p.id)) + btn('phLog', 'Get log', 'sm', arg(p.id))) + btn('phBlock', 'Block', 'sm', arg(p.id)) : btn('phAllow', 'Allow', 'sm primary', arg(p.id))) + btn('phDelete', 'Delete', 'sm danger', arg(p.id)) + '</div></div>';
  }).join('') : emptyBox('phone', 'No phones yet.')) + ((r.shares || []).length ? '<p class="note">The customer shares this car live with ' + (r.shares.length === 1 ? 'a link' : r.shares.length + ' links') + ', until ' + dt(Math.max.apply(null, r.shares.map(x => x.until))) + '.</p>' : '') + (logs.length ? '<h3 class="h3">App logs</h3>' + logs.map((l, i) => '<div class="ctl"><div class="grow"><div class="h">' + esc(l.model || 'Phone') + '</div><div class="d">' + dt(l.t) + ', ' + f(l.size / 1000, 1) + ' KB</div></div>' + btn('viewLog', 'View', 'sm', arg(i)) + '</div>').join('') : '');
}
ACT.phRefresh = id => sendCmd({type: 'refresh', target: id}, 'The phone will send everything within a minute');
ACT.phLog = id => sendCmd({type: 'log', target: id}, 'The phone will send its log within a minute');
const bookThen = (r, msg) => { takeBook(r); toast(msg); render(true); if (S.view === 'car') loadCar(S.car).catch(oops); };
ACT.phBlock = id => ask('Block this phone?\n\nIt can no longer send or read data until you allow it again.', 'Block', true).then(ok => { if (ok) api('block', {device: id}).then(r => bookThen(r, 'Phone blocked'), oops); });
ACT.phAllow = id => { const p = S.phones.find(x => x.id === id) || {}; api('activate', {device: id, vehicle: p.vehicle || S.car}).then(r => bookThen(r, 'Phone allowed again'), oops); };
ACT.phDelete = id => ask('Delete this phone?\n\nIt is signed out and its registration is removed. What it already recorded stays. To use it again, the customer has to register again with the key.', 'Delete phone', true).then(ok => { if (ok) api('deletePhone', {device: id}).then(r => bookThen(r, 'Phone deleted'), e => toast(needsUpdate(e))); });
ACT.viewLog = i => api('logs', {vehicle: S.car}).then(x => { const l = (x.logs || [])[+i]; if (l) modal('<h2>App log, ' + esc(l.model || 'phone') + '</h2><p class="muted">' + dt(l.t) + '</p><pre class="log" style="margin-top:12px">' + esc(l.text) + '</pre><div class="acts"><button class="btn" data-close>Close</button></div>', null, 'wide'); }, oops);
function messagesHtml(ms) {
  return '<label class="f"><span>New message, shows in the customer\'s app</span><textarea id="mtx" rows="3" maxlength="400" placeholder="e.g. Service due: please visit EcoSafar this week"></textarea></label><div class="toolbar"><select id="mlv" aria-label="How important"><option value="info">Normal</option><option value="warn">Important</option><option value="alarm">Urgent</option></select><span class="grow"></span>' + btn('sendMsg', ic('send') + ' Send', 'primary') + '</div>' +
    ms.slice().reverse().map(m => '<div class="msg"><div class="t">' + esc(m.text) + '</div><div class="w">' + dt(m.t) + ', ' + (m.read ? 'read ' + ago(m.read) : 'not read yet') + (m.level !== 'info' ? ', ' + (m.level === 'alarm' ? 'urgent' : 'important') : '') + '</div></div>').join('');
}
ACT.sendMsg = (a, b) => {
  const v = S.car, t = $('#mtx').value.trim(); if (!t) { toast('Write the message'); return; }
  b.disabled = true;
  api('message', {vehicle: v, text: t, level: $('#mlv').value}).then(x => { const e = $('#mtx'); if (e) e.value = ''; if (hist(v)) S.hist[v] = Object.assign({}, hist(v), {messages: x.messages || []}); toast('Message sent'); b.disabled = false; b.blur(); render(true); }, e => { b.disabled = false; oops(e); });
};
ACT.messageAll = () => modal('<h2>Message to all customers</h2><p class="muted">Shows in every customer\'s EcoSafar Drive app.</p><label class="f" style="margin-top:14px"><span>Message</span><textarea id="atx" rows="4" maxlength="400"></textarea></label><div class="err" id="ae" role="alert"></div><div class="acts"><button class="btn" data-close>Cancel</button><button class="btn primary" id="aok">' + ic('send') + ' Send to all</button></div>', (d, close) => {
  $('#aok', d).addEventListener('click', () => {
    const t = $('#atx', d).value.trim(); if (!t) { $('#ae', d).textContent = 'Write the message'; return; }
    $('#aok', d).disabled = true;
    api('message', {all: true, text: t}).then(() => { close(); toast('Sent to all customers'); }, e => { $('#aok', d).disabled = false; $('#ae', d).textContent = e.message; });
  });
});
