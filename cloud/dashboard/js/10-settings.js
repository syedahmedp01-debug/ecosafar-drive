// ------------------------------------------------------------------ settings
VIEWS.settings = () => {
  const s = S.settings || {};
  if (!S.ai && !S.aiAsked) { S.aiAsked = 1; api('aiStatus').then(r => { S.ai = r; render(true); }, e => { S.ai = {old: /unknown action/i.test(e.message), err: e.message}; render(true); }); }
  return {
    title: 'Settings', sub: 'For all cars',
    defs: [
      {id: 'price', title: 'Prices for the savings', w: 6, html: () => '<div class="row2"><label class="f"><span>Petrol, Rs per litre</span><input id="pp" type="number" value="' + esc(s.petrol) + '" placeholder="each car keeps its own"></label><label class="f"><span>Electricity, Rs per unit</span><input id="pk" type="number" value="' + esc(s.kwh) + '" placeholder="each car keeps its own"></label></div><label class="f"><span>EcoSafar support number, shown in the customer app</span><input id="ps2" type="tel" value="' + esc(s.support || '') + '" placeholder="each car keeps its own"></label>' + btn('savePrices', 'Save for all cars', 'primary') + '<p class="note">' + basis() + '</p>'},
      siteSection(s),
      {id: 'ai', title: 'AI analysis', w: 6, meta: () => (S.ai && S.ai.set ? (S.ai.internet === false ? 'not allowed yet' : 'key saved') : ''), html: () => {
        const a = S.ai;
        if (!a) return loading();
        if (a.old) return '<p class="muted">Your server script is older than this feature. Paste the newest script once, then add the key here.</p>';
        if (a.err) return '<p class="muted">' + esc(a.err) + '</p>';
        return (a.set && a.internet === false ? allowBox(a) : '') + '<p class="muted" style="margin-bottom:14px">' + (a.set ? 'A Google AI Studio key is saved on your server. ' : 'Add a Google AI Studio key to get an analysis of each car. The free tier is enough. ') + 'It goes straight to your own server, is never shown again and is not kept in this browser. On the free tier Google may use what is sent to improve its products, and people may read it. So only battery, trip and charging numbers are sent: no name, phone number, car number, place or trip time.</p><p style="margin-bottom:14px">' + out('https://aistudio.google.com/apikey', 'Get a key from Google AI Studio') + '</p><label class="f"><span>' + (a.set ? 'Replace the key' : 'Google AI Studio key') + '</span><input id="ak" type="password" autocomplete="off"></label><div class="toolbar" style="margin:0">' + btn('saveKey', 'Save key', 'primary') + (a.set ? btn('dropKey', 'Remove key', 'danger') : '') + '</div>';
      }},
      {id: 'data', title: 'Your data in Google Drive', w: 6, html: () => (S.sheet ? '<p>' + out(S.sheet, ic('sheet') + ' EcoSafar Fleet Data') + '<br><span class="muted sm-t">Every car, trip, charge, day, event, customer and phone</span></p>' : '') + (S.folder ? '<p style="margin-top:12px">' + out(S.folder, ic('folder') + ' EcoSafar Fleet folder') + '<br><span class="muted sm-t">Daily GPS and battery files for each car</span></p>' : '') + '<p class="note">Phones record all the time, even without internet, and send everything every 3 minutes while the car is used and every 15 minutes when parked. While this page is open, connected cars also send their position and battery every few seconds. A car is offline after 20 minutes of silence.</p>'},
      {id: 'box', title: 'EcoSafar box in the car', w: 6, html: () => '<p class="muted" style="margin-bottom:12px">For later, when the EcoSafar box (ESP32) is fitted. It is not built yet, so this changes nothing in the apps today.</p><div class="seg">' + ['off', 'optional', 'required'].map(k => '<button type="button" class="' + (s.esp === k ? 'on' : '') + '" data-do="box" ' + arg(k) + '>' + k.charAt(0).toUpperCase() + k.slice(1) + '</button>').join('') + '</div>'},
      {id: 'pc', title: 'This computer', html: () => '<p class="muted" style="margin-bottom:12px">' + (S.remember ? 'The password is remembered on this computer.' : 'The password is not saved on this computer.') + ' Hidden sections and the light or dark look are remembered here too.</p><div class="toolbar" style="margin:0">' + btn('theme', ic('sun') + ' Light or dark') + btn('resetUi', 'Show every section again') + btn('logout', ic('out') + ' Sign out', 'danger') + '</div>'}
    ]
  };
};
const saveSettings = (x, msg) => api('settings', {settings: x}).then(r => { takeBook(r); if (document.activeElement) document.activeElement.blur(); toast(msg); render(true); }, oops);
ACT.savePrices = () => saveSettings({petrol: $('#pp').value.trim(), kwh: $('#pk').value.trim(), support: $('#ps2').value.trim()}, 'Saved. All cars update at their next upload.');
ACT.box = k => { if (k === S.settings.esp) return; (k === 'off' ? Promise.resolve(true) : ask('EcoSafar box: ' + k + '?\n\nThe box is not built yet, so this changes nothing today. Every car will follow it once the box arrives.', 'Save')).then(ok => { if (ok) saveSettings({esp: k}, 'Saved. All cars follow it at their next upload.'); }); };
const setKey = (k, msg) => api('aiKey', {key: k}).then(r => { const e = $('#ak'); if (e) { e.value = ''; e.blur(); } S.ai = r; AI.data = {}; toast(msg); render(true); }, oops);
ACT.saveKey = () => { const k = $('#ak').value.trim(); if (!k) { toast('Paste the key first'); return; } setKey(k, 'Key saved on your server'); };
ACT.dropKey = () => ask('Remove the Google AI Studio key?\n\nThe AI analysis stops until you add a key again.', 'Remove', true).then(ok => { if (ok) setKey('', 'Key removed'); });
ACT.resetUi = () => { UI.hidden = {}; UI.shut = {}; saveUI(); toast('Every section is shown again'); render(); };
