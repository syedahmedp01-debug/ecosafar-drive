// ------------------------------------------------------------------ customers, keys and their phones
const phonesOf = v => S.phones.filter(p => norm(p.vehicle) === norm(v) && p.status !== 'pending');
const byCar = v => S.customers.find(c => c.vehicle === v) || {};
function waKey(c) {
  return 'https://wa.me/' + waNum(c.phone) + '?text=' + encodeURIComponent('Assalam o Alaikum ' + c.name + '!\n\nYour EcoSafar Drive registration:\nCar number: ' + c.vehicle + '\nKey: ' + c.key + '\n\nInstall the app: ' + DRIVE_APK + '\nOpen it, tap "Start setup" and enter the car number and the key.\n\nEcoSafar');
}
VIEWS.customers = () => {
  const p = pending(), defs = [];
  if (p.length) defs.push({id: 'wait', title: 'Waiting for you to activate', html: () => p.map(x => '<div class="pend"><div class="code">' + esc(x.code) + '</div><div class="grow"><b>' + esc(x.name || 'Unknown') + '</b>, ' + esc(x.phone) + (x.asked ? ', asked for <b>' + esc(x.asked) + '</b>' : '') + '<div class="faint sm-t">' + esc(x.model || '') + ' ' + ago(x.requested) + '</div></div>' + btn('activate', 'Activate', 'primary', arg(x.id)) + btn('reject', 'Reject', 'danger', arg(x.id)) + '</div>').join('')});
  defs.push({id: 'book', title: 'Customers and keys', flush: true, html: customerTable});
  return {
    title: 'Customers', sub: many(S.customers.length, 'customer') + ', ' + many(S.phones.filter(x => x.status === 'active').length, 'registered phone'), key: 'customers' + p.length,
    head: '<div class="toolbar"><input id="cq" type="search" aria-label="Search customers" placeholder="Search car, name or phone" style="max-width:320px"><span class="grow"></span>' + btn('messageAll', ic('send') + ' Message all') + btn('addCustomer', ic('plus') + ' Add customer', 'primary') + '</div>',
    defs: defs
  };
};
document.addEventListener('input', e => { if (e.target.id === 'cq') { S.custQuery = e.target.value; render(true); } });
function customerTable() {
  const q = S.custQuery.trim().toLowerCase(), list = S.customers.filter(c => !q || (c.vehicle + ' ' + c.name + ' ' + c.phone).toLowerCase().indexOf(q) >= 0);
  if (!list.length) return emptyBox('people', S.customers.length ? 'No match.' : 'No customers yet. "Add customer" gives you a key to send on WhatsApp.');
  return '<div class="tw" style="max-height:none"><table><thead><tr><th>Car</th><th>Customer</th><th>Battery</th><th>Key</th><th>Phones</th><th></th></tr></thead><tbody>' + list.map(c => {
    const ph = phonesOf(c.vehicle), act = ph.filter(x => x.status === 'active').length, open = S.custOpen === c.vehicle;
    return '<tr class="click" tabindex="0" aria-expanded="' + open + '" data-do="customer" ' + arg(c.vehicle) + '><td class="nw"><b>' + esc(c.vehicle) + '</b>' + (c.status === 'disabled' ? ' <span class="pill p-bad">off</span>' : '') + '</td><td>' + esc(c.name) + '<div class="faint sm-t">' + esc(c.phone) + '</div></td><td class="nw">' + esc(c.cells) + 'S ' + esc(c.ah) + ' Ah<div class="faint sm-t">' + esc(c.model || '') + '</div></td><td><span class="key nw">' + esc(c.key) + '</span></td><td>' + (act ? '<span class="pill p-park">' + many(act, 'phone') + '</span>' : '<span class="pill p-warn">Not registered</span>') + '</td><td class="r nw">' + btn('copyKey', ic('copy'), 'sm', arg(c.key) + ' aria-label="Copy key"') + ' <a class="btn sm" target="_blank" rel="noopener" href="' + esc(waKey(c)) + '">' + ic('send') + ' WhatsApp</a></td></tr>' +
      (open ? '<tr class="sub-row"><td colspan="6">' + custDetail(c, ph) + '</td></tr>' : '');
  }).join('') + '</tbody></table></div><p class="note" style="padding:0 18px 16px">The customer types the car number and the key in EcoSafar Drive. Only registered phones can send data. A customer who can\'t taps "Ask EcoSafar to activate" and shows up here with a 4-digit code.</p>';
}
function custDetail(c, ph) {
  const v = arg(c.vehicle), has = S.cars.some(x => x.vehicle === c.vehicle);
  return '<div class="two" style="padding:8px 0"><div>' + kv('Converted', esc(c.date || '—')) + kv('Price', c.cost ? 'Rs ' + Number(c.cost).toLocaleString('en-PK') : '—') + kv('Added', dt(c.created)) + '<div class="toolbar" style="margin:12px 0 0">' + (has ? btn('open', ic('car') + ' Open car', 'sm primary', v) : '') + btn('editCustomer', 'Edit', 'sm', v) + btn('newKey', ic('key') + ' New key', 'sm', v) + btn('custOff', c.status === 'disabled' ? 'Switch on' : 'Switch off', 'sm', v) + btn('deleteCar', ic('trash') + ' Delete', 'sm danger', v) + '</div></div><div><b>Phones</b>' +
    (ph.length ? ph.map(p => '<div class="phone"><div class="grow"><b>' + esc(p.name || 'Phone') + '</b>' + (p.model ? ', ' + esc(p.model) : '') + '<div class="faint sm-t">' + (p.status === 'blocked' ? 'Blocked' : p.via === 'owner' ? 'Activated by you' : 'Registered with key') + (p.app ? ', app ' + esc(p.app) : '') + (p.seen ? ', heard ' + ago(p.seen) : '') + '</div></div>' + (p.status === 'blocked' ? btn('phAllow', 'Allow', 'sm', arg(p.id)) : btn('phBlock', 'Block', 'sm', arg(p.id))) + btn('phDelete', 'Delete', 'sm danger', arg(p.id)) + '</div>').join('') : '<div class="faint">No phone registered yet. Send the key on WhatsApp.</div>') + '</div></div>';
}
ACT.customer = v => { S.custOpen = S.custOpen === v ? null : v; render(true); };
ACT.copyKey = k => copy(k, 'Key');
ACT.addCustomer = () => custForm(null);
ACT.editCustomer = v => custForm(byCar(v));
ACT.newKey = v => ask('Make a new key for ' + v + '?\n\nThe old key stops working for new phones. Phones already registered keep working.', 'Make new key').then(ok => { if (ok) api('resetKey', {vehicle: v}).then(r => bookThen(r, 'New key made'), oops); });
ACT.custOff = v => {
  const c = byCar(v), off = c.status !== 'disabled';
  (off ? ask('Switch off ' + v + '?\n\nNew phones can no longer register with its key. Registered phones keep working (block them to stop them).', 'Switch off', true) : Promise.resolve(true))
    .then(ok => { if (ok) api('saveCustomer', {edit: true, customer: Object.assign({}, c, {status: off ? 'disabled' : 'active'})}).then(r => bookThen(r, off ? 'Customer switched off' : 'Customer switched on'), oops); });
};
ACT.reject = id => ask('Reject this phone?\n\nIt will be blocked.', 'Reject', true).then(ok => { if (ok) api('block', {device: id}).then(r => bookThen(r, 'Phone blocked'), oops); });
ACT.deleteCar = v => modal('<h2>Delete ' + esc(v) + '?</h2><p class="muted" style="margin-bottom:14px">Removes the customer, the key, all phones and the car from the fleet. This cannot be undone here.</p><label class="chk"><input type="checkbox" id="dd"> Also delete its trips, charges and events. Its Drive folder goes to the trash, where Google keeps it for 30 days.</label><label class="f"><span>Type <b>' + esc(v) + '</b> to confirm</span><input id="dc" autocomplete="off"></label><div class="err" id="de" role="alert"></div><div class="acts"><button class="btn" data-close>Cancel</button><button class="btn danger" id="dg" disabled>Delete car</button></div>', (d, close) => {
  const b = $('#dg', d);
  $('#dc', d).addEventListener('input', e => { b.disabled = norm(e.target.value) !== norm(v); });
  b.addEventListener('click', () => {
    b.disabled = true;
    api('deleteCar', {vehicle: v, confirm: $('#dc', d).value, data: $('#dd', d).checked}).then(r => { close(); S.cars = S.cars.filter(c => c.vehicle !== v); delete S.hist[v]; if (S.car === v) S.car = null; bookThen(r, v + ' deleted'); }, e => { b.disabled = false; $('#de', d).textContent = needsUpdate(e); });
  });
});
function nextNumber() { let max = 0; S.customers.forEach(c => { const m = /^ES-?(\d+)$/i.exec(c.vehicle); if (m) max = Math.max(max, +m[1]); }); return 'ES-' + pad(max + 1); }
function custForm(c) {
  const edit = !!c; c = c || {};
  const fld = (id, label, val, type) => '<label class="f"><span>' + label + '</span><input id="' + id + '" type="' + (type || 'text') + '" value="' + esc(val == null ? '' : val) + '"' + (id === 'fv' && edit ? ' disabled' : '') + '></label>';
  modal('<h2>' + (edit ? 'Edit ' + esc(c.vehicle) : 'Add customer') + '</h2><p class="muted" style="margin:0 0 16px">' + (edit ? 'The key stays the same.' : 'The server makes a key like K7M4-Q2XP for this customer.') + '</p><div class="row2">' + fld('fv', 'Car number', edit ? c.vehicle : nextNumber()) + fld('fn', 'Customer name', c.name) + fld('fp', 'Phone (WhatsApp)', c.phone, 'tel') + fld('fm', 'Car model', c.model || 'Suzuki Mehran EV') + fld('fc', 'Cells in series', c.cells || 24, 'number') + fld('fa', 'Cell capacity (Ah)', c.ah || 305, 'number') + fld('fd', 'Conversion date', c.date || ymd(new Date()), 'date') + fld('fk', 'Conversion price (Rs)', c.cost || '', 'number') + '</div><div class="err" id="fe" role="alert"></div><div class="acts"><button class="btn" data-close>Cancel</button><button class="btn primary" id="fs">' + (edit ? 'Save' : 'Save and make key') + '</button></div>',
    (d, close) => $('#fs', d).addEventListener('click', () => {
      const g = id => $('#' + id, d).value.trim(), data = {vehicle: g('fv'), name: g('fn'), phone: g('fp'), model: g('fm'), cells: +g('fc') || 24, ah: +g('fa') || 305, date: g('fd'), cost: +g('fk') || 0};
      if (edit) data.status = c.status;
      if (!data.vehicle || !data.name) { $('#fe', d).textContent = 'Car number and name are needed.'; return; }
      $('#fs', d).disabled = true;
      api('saveCustomer', {customer: data, edit: edit}).then(r => {
        takeBook(r); close(); render(true);
        if (edit) { toast('Saved'); return; }
        const made = S.customers.find(x => norm(x.vehicle) === norm(data.vehicle)); if (made) keyDialog(made);
      }, e => { $('#fs', d).disabled = false; $('#fe', d).textContent = e.message; });
    }));
}
function keyDialog(c) {
  modal('<h2>' + esc(c.vehicle) + ' is ready</h2><p class="muted">Send this key to ' + esc(c.name) + '. They enter it with the car number in EcoSafar Drive.</p><div class="key" style="font-size:42px;text-align:center;margin:20px 0">' + esc(c.key) + '</div><div class="acts"><button class="btn" id="kc">' + ic('copy') + ' Copy key</button><a class="btn primary" target="_blank" rel="noopener" href="' + esc(waKey(c)) + '">' + ic('send') + ' WhatsApp</a><button class="btn" data-close>Done</button></div>', d => $('#kc', d).addEventListener('click', () => copy(c.key, 'Key')));
}
ACT.activate = id => {
  const p = S.phones.find(x => x.id === id), guess = S.customers.filter(c => norm(c.vehicle) === norm(p.asked) || (p.phone && waNum(c.phone) === waNum(p.phone))), others = S.customers.filter(c => guess.indexOf(c) < 0), opt = c => '<option value="' + esc(c.vehicle) + '">' + esc(c.vehicle + ', ' + c.name + ', ' + c.phone) + '</option>';
  if (!S.customers.length) { toast('Add the customer first, then activate the phone'); return; }
  modal('<h2>Activate phone ' + esc(p.code) + '</h2><p class="muted" style="margin:0 0 16px">' + esc(p.name) + ', ' + esc(p.phone) + (p.asked ? ', asked for ' + esc(p.asked) : '') + '</p><label class="f"><span>Which car is this phone for?</span><select id="av">' + (guess.length ? '<optgroup label="Best match">' + guess.map(opt).join('') + '</optgroup>' : '') + '<optgroup label="All customers">' + others.map(opt).join('') + '</optgroup></select></label><div class="err" id="ae" role="alert"></div><div class="acts"><button class="btn" data-close>Cancel</button><button class="btn primary" id="ago">Activate</button></div>', (d, close) => {
    $('#ago', d).addEventListener('click', () => { const v = $('#av', d).value; $('#ago', d).disabled = true; api('activate', {device: p.id, vehicle: v}).then(r => { close(); bookThen(r, 'Activated for ' + v + '. The phone continues by itself.'); }, e => { $('#ago', d).disabled = false; $('#ae', d).textContent = e.message; }); });
  });
};
