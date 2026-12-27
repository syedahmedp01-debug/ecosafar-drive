// ------------------------------------------------------------------ the EcoSafar website: enquiries, battery passports, its address
function leadsSeen(k) {
  if (k == null) return;
  if (k > (S.leadsNew || 0) && S.leads) loadLeads(); // new ones came in while the page is open
  S.leadsNew = k;
}
const LEAD = {new: ['New', 'p-drive'], contacted: ['Contacted', 'p-warn'], won: ['Customer', 'p-charge'], lost: ['Closed', 'p-off']};
function loadLeads() { return api('leads').then(r => { S.leads = r.leads || []; S.leadsNew = r.new || 0; S.leadErr = ''; if (S.view === 'enquiries') render(true); }, e => { S.leads = S.leads || []; S.leadErr = needsUpdate(e); if (S.view === 'enquiries') render(true); }); }
const waLead = x => 'https://wa.me/' + waNum(x.phone) + '?text=' + encodeURIComponent((x.lang === 'ur' ? 'السلام علیکم ' + x.name + '، ایکو سفر سے رابطہ کرنے کا شکریہ۔ ' : 'Assalam o Alaikum ' + x.name + ', thank you for writing to EcoSafar. '));
VIEWS.enquiries = () => {
  if (!S.leads && !S.leadAsked) { S.leadAsked = 1; loadLeads(); }
  const all = S.leads || [], pick = S.leadPick || 'open', l = all.filter(x => (pick === 'open' ? x.status === 'new' || x.status === 'contacted' : pick === 'all' || x.status === pick));
  return {
    title: 'Enquiries', sub: S.leads ? many(all.length, 'enquiry', 'enquiries') + ' from the website' : '',
    head: '<div class="toolbar"><div class="seg">' + [['open', 'Open'], ['won', 'Customers'], ['lost', 'Closed'], ['all', 'All']].map(k => '<button type="button" class="' + (pick === k[0] ? 'on' : '') + '" data-do="leadPick" ' + arg(k[0]) + '>' + k[1] + '</button>').join('') + '</div><span class="grow"></span>' + (all.length ? btn('csvLeads', ic('dl') + ' CSV') : '') + '</div>',
    defs: [{id: 'leads', title: 'People who asked about a conversion', html: () => {
      if (!S.leads) return loading();
      if (S.leadErr) return '<p class="muted">' + esc(S.leadErr) + '</p>';
      if (!l.length) return emptyBox('chat', all.length ? 'Nothing here.' : S.settings.site ? 'No enquiries yet. They come from the form on your website.' : 'Your website is not connected yet. Enter its address in Settings.');
      return l.map(x => '<div class="lead"><div class="grow"><div><b>' + esc(x.name) + '</b> <span class="pill ' + LEAD[x.status][1] + '">' + LEAD[x.status][0] + '</span> <span class="faint sm-t">' + ago(x.t) + '</span></div><div class="muted">' + [esc(x.phone), esc(x.city), esc(x.car), x.km ? f(x.km) + ' km a month, about Rs ' + f(saving(x.km, x.km * 0.11).rs) + ' to save' : ''].filter(Boolean).join(' · ') + '</div>' + (x.text ? '<p dir="auto" style="margin:8px 0 0;overflow-wrap:anywhere">' + esc(x.text) + '</p>' : '') + (x.note ? '<p class="note" dir="auto" style="margin:8px 0 0">' + esc(x.note) + '</p>' : '') + '</div>' +
        '<div class="toolbar" style="margin:0">' + '<a class="btn sm primary" target="_blank" rel="noopener" data-lead="' + esc(x.id) + '" href="' + esc(waLead(x)) + '">' + ic('send') + ' WhatsApp</a><a class="btn sm" data-lead="' + esc(x.id) + '" href="tel:' + esc(x.phone.replace(/[^0-9+]/g, '')) + '">' + ic('phone') + ' Call</a>' + btn('leadEdit', 'Note and state', 'sm', arg(x.id)) + (x.status === 'won' ? '' : btn('leadWon', ic('plus') + ' Make customer', 'sm', arg(x.id))) + '</div></div>').join('');
    }}]
  };
};
const saveLead = (id, x, msg) => api('saveLead', Object.assign({id: id}, x)).then(r => { S.leads = r.leads; S.leadsNew = r.new; if (msg) toast(msg); render(true); });
document.addEventListener('click', e => { const a = e.target.closest('[data-lead]'); if (!a) return; const x = (S.leads || []).find(q => q.id === a.dataset.lead); if (x && x.status === 'new') saveLead(x.id, {status: 'contacted'}).catch(oops); });
ACT.leadPick = k => { S.leadPick = k; render(true); };
ACT.leadEdit = id => {
  const x = S.leads.find(q => q.id === id);
  modal('<h2>' + esc(x.name) + '</h2><label class="f"><span>State</span><select id="ls">' + Object.keys(LEAD).map(k => '<option value="' + k + '"' + (k === x.status ? ' selected' : '') + '>' + LEAD[k][0] + '</option>').join('') + '</select></label><label class="f"><span>Your note (only you see it)</span><textarea id="ln" rows="4" maxlength="500" dir="auto">' + esc(x.note) + '</textarea></label><div class="err" id="le2" role="alert"></div><div class="acts"><button class="btn danger" id="ld">Delete</button><span class="grow"></span><button class="btn" data-close>Cancel</button><button class="btn primary" id="lo">Save</button></div>', (d, close) => {
    const bad = e => { $('#le2', d).textContent = e.message; };
    $('#lo', d).addEventListener('click', () => saveLead(id, {status: $('#ls', d).value, note: $('#ln', d).value}, 'Saved').then(close, bad));
    $('#ld', d).addEventListener('click', () => { close(); ask('Delete this enquiry?\n\nName, phone number and message are removed from your sheet.', 'Delete', true).then(ok => { if (ok) api('deleteLead', {id: id}).then(r => { S.leads = r.leads; S.leadsNew = r.new; toast('Deleted'); render(true); }, oops); }); });
  });
};
// a customer from an enquiry: the form is filled in, and the enquiry is closed once the key exists
ACT.leadWon = id => {
  const x = S.leads.find(q => q.id === id), before = S.customers.length;
  custForm({name: x.name, phone: x.phone, model: x.car || 'Suzuki Mehran EV'}, true);
  const t = setInterval(() => { if (S.customers.length > before) { clearInterval(t); saveLead(id, {status: 'won'}).catch(oops); } else if (!$('.modal')) clearInterval(t); }, 500);
};
ACT.csvLeads = () => saveCsv('enquiries', ['Time', 'Name', 'Phone', 'City', 'Car', 'km a month', 'Message', 'State', 'Note'], S.leads.map(x => [dt(x.t), x.name, x.phone, x.city, x.car, x.km, x.text, LEAD[x.status][0], x.note]));

// ---- the website's address, which the apps need for their links
function siteSection(s) {
  return {id: 'site', title: 'Website', w: 6, meta: () => (s.site ? 'connected' : ''), html: () => (S.ver && S.ver < 11 ? '<p class="muted">Paste the newest server script once, then enter your website address here.</p>' :
    '<p class="muted" style="margin-bottom:12px">With the address the apps can share live trips and battery passports, and customers can open their car in any browser.</p><label class="f"><span>Address of your website</span><input id="wsite" type="url" value="' + esc(s.site || '') + '" placeholder="https://ecosafar.pages.dev"></label><div class="toolbar" style="margin:0">' + btn('saveSite', 'Save', 'primary') + (s.site ? out(s.site, ic('globe') + ' Open') + '&nbsp;&nbsp;' + out(s.site + '/my/', 'My EcoSafar') : '') + '</div>')};
}
ACT.saveSite = () => { let v = $('#wsite').value.trim(); if (v && !/^https?:/i.test(v)) v = 'https://' + v; saveSettings({site: v.replace(/^http:/i, 'https:')}, 'Saved. The apps get it at their next upload.'); };

// ---- battery passport: a public page with the measured facts of one battery
function passSection(c, r) {
  return {id: 'pass', title: 'Battery passport', meta: () => (r && r.passport ? 'public' : 'off'), html: () => wait(r, () => {
    if (S.ver && S.ver < 11) return '<p class="muted">Paste the newest server script once to use battery passports.</p>';
    const url = r.passport && S.settings.site ? S.settings.site + '/passport/#' + r.passport : '';
    return '<p class="muted" style="margin-bottom:12px">A page with the measured facts of this battery, for a buyer or a workshop. No name, no car number, no places. The customer can switch it on and off as well.</p>' + (r.passport ? (url ? '<p style="margin-bottom:12px;overflow-wrap:anywhere">' + out(url, esc(url)) + '</p>' : '<p class="note">It is on. Enter your website address in Settings to get the link.</p>') : '') + '<div class="toolbar" style="margin:0">' + (r.passport ? (url ? btn('copyUrl', ic('copy') + ' Copy link', '', arg(url)) : '') + btn('passSet', 'Switch off', 'danger', arg('off')) : btn('passSet', 'Switch on', 'primary', arg('on'))) + '</div>';
  })};
}
ACT.copyUrl = u => copy(u, 'Link');
ACT.passSet = k => (k === 'on' ? Promise.resolve(true) : ask('Switch the passport off?\n\nThe link and every printed code stop working for good.', 'Switch off', true)).then(ok => { const v = S.car; if (ok) api('passport', {vehicle: v, on: k === 'on'}).then(x => { if (hist(v)) S.hist[v] = Object.assign({}, hist(v), {passport: x.passport}); toast(k === 'on' ? 'Passport is on' : 'Passport is off'); render(true); }, e => toast(needsUpdate(e))); });

// ---- on the website, when it does not know the server yet
function serverView(msg) {
  $('#root').innerHTML = '<div class="login"><div class="login-card"><div class="brandrow"><img src="' + LOGO + '" alt=""><div><div class="wordmark" style="font-size:34px"><span class="e">Eco</span><span class="s">Safar</span></div><div class="muted sm-t" style="margin-top:4px">Fleet control, owner only</div></div></div>' +
    '<h2>Connect your server</h2><p>Paste the web-app link of your Google script. It starts with script.google.com and ends in /exec. This browser remembers it.</p><form id="sf"><label class="f"><span>Server link</span><input id="su" type="url" autocomplete="off" placeholder="https://script.google.com/macros/s/…/exec"></label><button class="btn primary wide" type="submit">Connect</button><div class="err" id="sx" role="alert">' + esc(EcoApi.server() ? msg : '') + '</div></form></div></div>';
  $('#sf').addEventListener('submit', e => { e.preventDefault(); if (!EcoApi.server($('#su').value)) { $('#sx').textContent = 'That is not the link of a Google web app.'; return; } boot(); });
  $('#su').focus();
}
