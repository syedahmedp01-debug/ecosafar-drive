/**
 * EcoSafar Fleet server (Google Apps Script web app, runs in the owner's Google account).
 *
 *  Customer phones (EcoSafar Drive) send their data here whenever they have internet.
 *  The owner's phone (EcoSafar Admin) reads it back: every car, live status, map,
 *  trips with GPS routes, charging, alerts.
 *
 *  Storage, all in the owner's Google Drive:
 *    EcoSafar Fleet / <vehicle> / gps_YYYY-MM-DD.csv, battery_YYYY-MM-DD.csv
 *    EcoSafar Fleet / EcoSafar Fleet Data (Google Sheet): Vehicles, Trips, Charging, Daily, Events
 *
 * Setup steps are in SETUP.md. The only line to fill in is UPLOAD_KEY below.
 */

// Shared with the customer app (it is built into the app). 20+ random letters and digits.
const UPLOAD_KEY = 'CHANGE-ME-to-a-long-secret';
const ROOT_NAME = 'EcoSafar Fleet';
const VERSION = 2;

const HEAD = {
  Vehicles: ['Vehicle', 'Customer', 'Phone', 'Last seen', 'Mode', 'BMS', 'SOC %', 'Range km', 'Today km',
    'Odometer km', 'Avg Wh/km', 'km per Ah', 'SOH %', 'Capacity Ah', 'Pack IR mΩ', 'Cell Δ mV', 'Battery °C',
    'BMS °C', 'Cycles', 'Alarms', 'Location', 'Model', 'Battery', 'App', 'Device ID', 'Raw'],
  Trips: ['Vehicle', 'Trip', 'Start', 'End', 'Minutes', 'km', 'kWh', 'Wh/km', 'km per Ah', 'Avg km/h', 'Max km/h',
    'SOC start', 'SOC end', 'Regen kWh', 'Max A', 'Max kW', 'Max °C', 'Hard accel.', 'Score', 'From', 'To', 'Raw'],
  Charging: ['Vehicle', 'Session', 'Start', 'End', 'Minutes', 'Ah', 'kWh into battery', 'SOC start', 'SOC end',
    'Max A', 'Max °C', 'Full', 'Grid kWh (est.)', 'Cost Rs (est.)', 'Raw'],
  Daily: ['Vehicle', 'Date', 'km', 'kWh used', 'kWh charged', 'Regen kWh', 'Wh/km', 'Driving h', 'Charging h',
    'Car on h', 'Max km/h', 'Max cell Δ mV', 'Trips'],
  Events: ['Vehicle', 'Time', 'Event', 'Detail', 'Location', 'Raw'],
};

function doGet() {
  return json_({ ok: true, service: 'EcoSafar Fleet', version: VERSION });
}

function doPost(e) {
  let body;
  try {
    body = JSON.parse(e.postData.contents);
  } catch (err) {
    return json_({ ok: false, error: 'bad json' });
  }
  if (body && body.action) return json_(admin_(body)); // EcoSafar Admin app
  if (!body || body.key !== UPLOAD_KEY) return json_({ ok: false, error: 'wrong key' });
  if (body.z) {
    try {
      const blob = Utilities.newBlob(Utilities.base64Decode(body.z), 'application/x-gzip');
      body = JSON.parse(Utilities.ungzip(blob).getDataAsString());
    } catch (err) {
      return json_({ ok: false, error: 'bad payload' });
    }
  }
  const lock = LockService.getScriptLock();
  if (!lock.tryLock(30000)) return json_({ ok: false, error: 'busy, retry later' });
  try {
    const root = folder_(DriveApp.getRootFolder(), ROOT_NAME);
    const ss = book_(root);
    if (body.ping) {
      if (body.device) upsertVehicle_(ss, body.device, {});
      return json_({ ok: true, folder: root.getUrl(), sheet: ss.getUrl() });
    }
    return json_(Object.assign({ ok: true }, store_(body, root, ss)));
  } catch (err) {
    return json_({ ok: false, error: String(err) });
  } finally {
    lock.releaseLock();
  }
}

// ======================================================================= uploads

function store_(b, root, ss) {
  const tz = Session.getScriptTimeZone();
  const dev = b.device || {};
  const vid = clean_(dev.vehicle || dev.id || 'unknown');
  const dk = clean_(dev.id || vid); // de-duplication key: one per phone install
  const vf = folder_(root, vid);
  const props = PropertiesService.getScriptProperties();
  const res = {};
  res.gps = appendCsv_(vf, dk, 'gps', b.gps || [], 'time,lat,lon,speed_kmh,accuracy_m,trip,t_ms',
    r => [ts_(r[0], tz), r[1], r[2], r[3], r[4], r[5] == null ? '' : r[5], r[0]], props, tz);
  res.samples = appendCsv_(vf, dk, 'battery', b.samples || [],
    'time,voltage_v,current_a,soc_pct,cell_min_v,cell_max_v,batt_temp_c,mos_temp_c,speed_kmh,lat,lon',
    r => [ts_(r[0], tz)].concat(r.slice(1).map(v => (v == null ? '' : v))), props, tz);
  res.trips = appendRows_(ss, 'Trips', b.trips || [], dk, props, t => {
    const mins = Math.round((t.end - t.start) / 60000);
    return [vid, t.id, ts_(t.start, tz), ts_(t.end, tz), mins, t.km, r2_(t.wh / 1000),
      t.km > 0.2 ? Math.round(t.wh / t.km) : '', t.ah > 0 ? r2_(t.km / t.ah) : '', t.avg_spd, t.max_spd,
      t.soc_start, t.soc_end, r2_((t.regen_wh || 0) / 1000), t.max_a, t.max_kw, t.max_temp, t.harsh,
      t.score == null ? '' : t.score, map_(t.start_lat, t.start_lon), map_(t.end_lat, t.end_lon),
      JSON.stringify(t)];
  });
  res.charges = appendRows_(ss, 'Charging', b.charges || [], dk, props, c => [vid, c.id, ts_(c.start, tz),
    ts_(c.end, tz), Math.round((c.end - c.start) / 60000), c.ah, r2_(c.wh / 1000), c.soc_start, c.soc_end,
    c.max_a, c.max_temp, c.full ? 'yes' : 'no', r2_((c.grid_wh || 0) / 1000), c.cost, JSON.stringify(c)]);
  res.events = appendRows_(ss, 'Events', b.events || [], dk, props, ev => [vid, ts_(ev.t, tz), ev.type,
    ev.detail || '', map_(ev.lat, ev.lon), JSON.stringify(ev)]);
  upsertDaily_(ss, vid, b.daily || [], tz);
  upsertVehicle_(ss, dev, b.status || {});
  return res;
}

/** Appends rows to one CSV text file per day. Skips rows already stored. */
function appendCsv_(vf, dk, name, rows, header, map, props, tz) {
  if (!rows.length) return 0;
  const k = dk + ':' + name + ':last';
  const last = Number(props.getProperty(k) || 0);
  const byDay = {};
  let max = last;
  let n = 0;
  rows.forEach(r => {
    if (!r || Number(r[0]) <= last) return;
    const day = Utilities.formatDate(new Date(Number(r[0])), tz, 'yyyy-MM-dd');
    (byDay[day] = byDay[day] || []).push(map(r).join(','));
    max = Math.max(max, Number(r[0]));
    n++;
  });
  Object.keys(byDay).forEach(day => {
    const fname = name + '_' + day + '.csv';
    const text = byDay[day].join('\n') + '\n';
    const it = vf.getFilesByName(fname);
    if (it.hasNext()) {
      const f = it.next();
      f.setContent(f.getBlob().getDataAsString() + text);
    } else {
      vf.createFile(fname, header + '\n' + text, MimeType.CSV);
    }
  });
  props.setProperty(k, String(max));
  return n;
}

/** Appends sheet rows for items with an increasing id. Skips ids already stored. */
function appendRows_(ss, tab, items, dk, props, map) {
  if (!items.length) return 0;
  const sh = tab_(ss, tab);
  const k = dk + ':' + tab + ':last';
  const last = Number(props.getProperty(k) || 0);
  const rows = [];
  let max = last;
  items.forEach(it => {
    if (Number(it.id) <= last) return;
    rows.push(map(it));
    max = Math.max(max, Number(it.id));
  });
  if (rows.length) sh.getRange(sh.getLastRow() + 1, 1, rows.length, rows[0].length).setValues(rows);
  props.setProperty(k, String(max));
  return rows.length;
}

function upsertDaily_(ss, vid, days, tz) {
  if (!days.length) return;
  const sh = tab_(ss, 'Daily');
  const n = Math.max(0, sh.getLastRow() - 1);
  const keys = n ? sh.getRange(2, 1, n, 2).getValues().map(r => r[0] + '|' + day_(r[1], tz)) : [];
  days.forEach(d => {
    const row = [vid, d.day, d.km, d.kwh_out, d.kwh_in, d.kwh_regen,
      d.km > 0.5 ? Math.round(d.kwh_out * 1000 / d.km) : '', d.drive_h, d.charge_h, d.on_h, d.max_spd,
      d.max_delta, d.trips];
    const i = keys.indexOf(vid + '|' + d.day);
    if (i >= 0) {
      sh.getRange(i + 2, 1, 1, row.length).setValues([row]);
    } else {
      sh.appendRow(row);
      keys.push(vid + '|' + d.day);
    }
  });
}

function upsertVehicle_(ss, dev, st) {
  const sh = tab_(ss, 'Vehicles');
  const tz = Session.getScriptTimeZone();
  const vid = clean_(dev.vehicle || dev.id || 'unknown');
  const v = x => (x == null ? '' : x);
  const seen = st.t || Date.now();
  const row = [vid, v(dev.customer), dev.phone ? "'" + dev.phone : '', ts_(seen, tz), v(st.mode),
    v(st.bms), v(st.soc), v(st.range_km), v(st.today_km), v(st.odo_km), v(st.wh_km), v(st.km_ah), v(st.soh),
    v(st.capacity_ah), v(st.ir_mohm), v(st.delta_mv), v(st.batt_temp), v(st.mos_temp), v(st.cycles), v(st.alarms),
    map_(st.lat, st.lon), v(dev.model), v(dev.battery), v(dev.app), v(dev.id),
    JSON.stringify({ device: dev, status: st, seen: seen })];
  const n = Math.max(0, sh.getLastRow() - 1);
  const ids = n ? sh.getRange(2, 1, n, 1).getValues().map(r => String(r[0])) : [];
  const i = ids.indexOf(vid);
  if (i >= 0) {
    // keep the last known location when this update has none (phone without GPS fix)
    if (st.lat == null) {
      const old = parse_(sh.getRange(i + 2, HEAD.Vehicles.length).getValues()[0][0]);
      const os = (old && old.status) || {};
      if (os.lat != null) {
        st.lat = os.lat;
        st.lon = os.lon;
        st.gps_t = os.gps_t;
        row[20] = map_(st.lat, st.lon);
        row[row.length - 1] = JSON.stringify({ device: dev, status: st, seen: seen });
      }
    }
    sh.getRange(i + 2, 1, 1, row.length).setValues([row]);
  } else {
    sh.appendRow(row);
  }
}

// ======================================================================= owner app (EcoSafar Admin)

/**
 * The owner's password is created once from the Admin app (the first time it connects) and can
 * never be changed or read back. Only a salted SHA-256 is stored. Too many wrong tries lock the
 * server for 30 minutes.
 */
function admin_(b) {
  const props = PropertiesService.getScriptProperties();
  const hash = props.getProperty('ADMIN_HASH');
  if (b.action === 'hello') return { ok: true, version: VERSION, hasPassword: !!hash };
  if (b.action === 'setup') {
    const lock = LockService.getScriptLock();
    if (!lock.tryLock(10000)) return { ok: false, error: 'busy, retry later' };
    try {
      if (props.getProperty('ADMIN_HASH')) return { ok: false, error: 'The owner password is already set' };
      const pw = String(b.password || '');
      if (pw.length < 8) return { ok: false, error: 'Use at least 8 characters' };
      const salt = Utilities.getUuid();
      props.setProperty('ADMIN_SALT', salt);
      props.setProperty('ADMIN_HASH', sha_(salt + pw));
      return { ok: true };
    } finally {
      lock.releaseLock();
    }
  }
  if (!hash) return { ok: false, error: 'no password', needSetup: true };
  const until = Number(props.getProperty('ADMIN_LOCK_UNTIL') || 0);
  if (Date.now() < until) return { ok: false, error: 'Too many wrong passwords. Try again in 30 minutes.' };
  if (sha_(props.getProperty('ADMIN_SALT') + String(b.password || '')) !== hash) {
    const fails = Number(props.getProperty('ADMIN_FAILS') || 0) + 1;
    props.setProperty('ADMIN_FAILS', String(fails));
    if (fails >= 8) {
      props.setProperty('ADMIN_LOCK_UNTIL', String(Date.now() + 30 * 60000));
      props.setProperty('ADMIN_FAILS', '0');
    }
    return { ok: false, error: 'wrong password' };
  }
  if (props.getProperty('ADMIN_FAILS') !== '0') props.setProperty('ADMIN_FAILS', '0');
  const root = folder_(DriveApp.getRootFolder(), ROOT_NAME);
  const ss = book_(root);
  const tz = Session.getScriptTimeZone();
  switch (b.action) {
    case 'login':
      return { ok: true, sheet: ss.getUrl(), folder: root.getUrl() };
    case 'fleet':
      return { ok: true, now: Date.now(), vehicles: vehicles_(ss), alerts: events_(ss, null, 80, true, tz) };
    case 'vehicle': {
      const vid = String(b.vehicle || '');
      const v = vehicles_(ss).filter(x => x.vehicle === vid)[0] || null;
      return {
        ok: true, now: Date.now(), vehicle: v,
        daily: daily_(ss, vid, tz),
        trips: raws_(ss, 'Trips', vid, 150),
        charges: raws_(ss, 'Charging', vid, 80),
        events: events_(ss, vid, 150, false, tz),
      };
    }
    case 'track':
      return { ok: true, points: track_(root, String(b.vehicle || ''), b, tz) };
    default:
      return { ok: false, error: 'unknown action' };
  }
}

function vehicles_(ss) {
  const sh = tab_(ss, 'Vehicles');
  const n = sh.getLastRow() - 1;
  if (n < 1) return [];
  const w = HEAD.Vehicles.length;
  return sh.getRange(2, 1, n, w).getValues().map(r => {
    const raw = parse_(r[w - 1]) || {};
    return { vehicle: String(r[0]), device: raw.device || {}, status: raw.status || {}, seen: raw.seen || 0 };
  });
}

/** Rows of a tab for one vehicle (newest first), from the Raw column. */
function raws_(ss, tab, vid, limit) {
  const sh = tab_(ss, tab);
  const n = sh.getLastRow() - 1;
  if (n < 1) return [];
  const w = HEAD[tab].length;
  const out = [];
  const rows = sh.getRange(2, 1, n, w).getValues();
  for (let i = rows.length - 1; i >= 0 && out.length < limit; i--) {
    if (String(rows[i][0]) !== vid) continue;
    const o = parse_(rows[i][w - 1]);
    if (o) out.push(o);
  }
  return out;
}

function events_(ss, vid, limit, alertsOnly, tz) {
  const sh = tab_(ss, 'Events');
  const n = sh.getLastRow() - 1;
  if (n < 1) return [];
  const w = HEAD.Events.length;
  const important = ['alert', 'app_crash', 'app_error', 'bms_setting', 'bms_disconnected'];
  const out = [];
  const rows = sh.getRange(2, 1, n, w).getValues();
  for (let i = rows.length - 1; i >= 0 && out.length < limit; i--) {
    const r = rows[i];
    if (vid && String(r[0]) !== vid) continue;
    const o = parse_(r[w - 1]) || { type: String(r[2]), detail: String(r[3]) };
    if (alertsOnly && important.indexOf(o.type) < 0) continue;
    o.vehicle = String(r[0]);
    if (o.t == null) o.t = ms_(r[1], tz);
    out.push(o);
  }
  return out;
}

function daily_(ss, vid, tz) {
  const sh = tab_(ss, 'Daily');
  const n = sh.getLastRow() - 1;
  if (n < 1) return [];
  const rows = sh.getRange(2, 1, n, HEAD.Daily.length).getValues();
  return rows.filter(r => String(r[0]) === vid).map(r => ({
    day: day_(r[1], tz), km: num_(r[2]), kwh_out: num_(r[3]), kwh_in: num_(r[4]), kwh_regen: num_(r[5]),
    drive_h: num_(r[7]), charge_h: num_(r[8]), on_h: num_(r[9]), max_spd: num_(r[10]), max_delta: num_(r[11]),
    trips: num_(r[12]),
  })).sort((a, b) => (a.day < b.day ? 1 : -1)).slice(0, 120);
}

/** GPS points [t_ms, lat, lon, km/h] for one trip (b.trip with b.start/b.end) or one day (b.day). */
function track_(root, vid, b, tz) {
  const vf = folder_(root, clean_(vid));
  const days = [];
  if (b.day) {
    days.push(String(b.day));
  } else {
    const s = Number(b.start), e = Number(b.end || b.start);
    for (let t = s; t <= e + 86400000; t += 86400000) {
      const d = Utilities.formatDate(new Date(Math.min(t, e)), tz, 'yyyy-MM-dd');
      if (days.indexOf(d) < 0) days.push(d);
    }
  }
  const out = [];
  days.forEach(d => {
    const it = vf.getFilesByName('gps_' + d + '.csv');
    if (!it.hasNext()) return;
    const lines = it.next().getBlob().getDataAsString().split('\n');
    for (let i = 1; i < lines.length; i++) {
      const c = lines[i].split(',');
      if (c.length < 3) continue;
      if (b.trip != null && String(c[5]) !== String(b.trip)) continue;
      const t = c.length > 6 && c[6] ? Number(c[6]) : ms_(c[0], tz);
      out.push([t, Number(c[1]), Number(c[2]), Number(c[3]) || 0]);
    }
  });
  // at most ~2500 points: enough for a smooth route on a phone
  const step = Math.max(1, Math.ceil(out.length / 2500));
  return out.filter((p, i) => i % step === 0 || i === out.length - 1);
}

// ======================================================================= helpers

function book_(root) {
  const props = PropertiesService.getScriptProperties();
  const id = props.getProperty('SHEET_ID');
  if (id) {
    try {
      return SpreadsheetApp.openById(id);
    } catch (e) {
      // deleted: make a new one
    }
  }
  const ss = SpreadsheetApp.create('EcoSafar Fleet Data');
  DriveApp.getFileById(ss.getId()).moveTo(root);
  const first = ss.getSheets()[0];
  Object.keys(HEAD).forEach(name => tab_(ss, name));
  ss.deleteSheet(first);
  props.setProperty('SHEET_ID', ss.getId());
  return ss;
}

function tab_(ss, name) {
  let sh = ss.getSheetByName(name);
  if (sh) return sh;
  const head = HEAD[name];
  sh = ss.insertSheet(name);
  sh.getRange(1, 1, 1, head.length).setValues([head]).setFontWeight('bold')
    .setBackground('#0b161d').setFontColor('#ffffff');
  sh.setFrozenRows(1);
  if (head[head.length - 1] === 'Raw') sh.hideColumns(head.length);
  if (name === 'Daily') sh.getRange('B:B').setNumberFormat('@');
  if (name === 'Vehicles') {
    const rules = sh.getConditionalFormatRules();
    rules.push(SpreadsheetApp.newConditionalFormatRule().whenNumberLessThan(20).setBackground('#ffd6d6')
      .setRanges([sh.getRange('G2:G')]).build());
    rules.push(SpreadsheetApp.newConditionalFormatRule().whenFormulaSatisfied('=LEN($T2)>0')
      .setFontColor('#c00000').setBold(true).setRanges([sh.getRange('T2:T')]).build());
    rules.push(SpreadsheetApp.newConditionalFormatRule().whenNumberLessThan(85).setBackground('#fff1cc')
      .setRanges([sh.getRange('M2:M')]).build());
    sh.setConditionalFormatRules(rules);
  }
  return sh;
}

function folder_(parent, name) {
  const it = parent.getFoldersByName(name);
  return it.hasNext() ? it.next() : parent.createFolder(name);
}

function clean_(s) {
  return String(s).replace(/[\\/:*?"<>|#]/g, '-').trim().slice(0, 60) || 'unknown';
}

function ts_(ms, tz) {
  return Utilities.formatDate(new Date(Number(ms)), tz, 'yyyy-MM-dd HH:mm:ss');
}

function ms_(v, tz) {
  if (v instanceof Date) return v.getTime();
  const s = String(v);
  try {
    return Utilities.parseDate(s, tz, 'yyyy-MM-dd HH:mm:ss').getTime();
  } catch (e) {
    return 0;
  }
}

function day_(v, tz) {
  return v instanceof Date ? Utilities.formatDate(v, tz, 'yyyy-MM-dd') : String(v);
}

function num_(v) {
  return v === '' || v == null ? 0 : Number(v);
}

function parse_(s) {
  try {
    return s ? JSON.parse(String(s)) : null;
  } catch (e) {
    return null;
  }
}

function sha_(s) {
  return Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, s, Utilities.Charset.UTF_8)
    .map(b => ('0' + (b & 0xff).toString(16)).slice(-2)).join('');
}

function map_(lat, lon) {
  if (lat == null || lon == null || lat === '' || lon === '') return '';
  return '=HYPERLINK("https://maps.google.com/?q=' + lat + ',' + lon + '","map")';
}

function r2_(x) {
  return Math.round(Number(x || 0) * 100) / 100;
}

function json_(o) {
  return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON);
}
