/**
 * EcoSafar Fleet — receives data from the EcoSafar Drive app and stores it in
 * your Google Drive:
 *   Google Drive › EcoSafar Fleet › <vehicle> › gps_YYYY-MM-DD.csv, battery_YYYY-MM-DD.csv
 *   Google Drive › EcoSafar Fleet › EcoSafar Fleet Data (Google Sheet)
 *        tabs: Vehicles (live status of every car), Trips, Charging, Daily, Events
 * Setup steps are in SETUP.md.
 */

// Must match the "Secret key" typed in the app. Use 20+ random letters and digits.
const API_KEY = 'CHANGE-ME-to-a-long-secret';
const ROOT_NAME = 'EcoSafar Fleet';

const HEAD = {
  Vehicles: ['Vehicle', 'Customer', 'Phone', 'Last seen', 'Mode', 'BMS', 'SOC %', 'Range km', 'Today km',
    'Odometer km', 'Avg Wh/km', 'km per Ah', 'SOH %', 'Capacity Ah', 'Pack IR mΩ', 'Cell Δ mV', 'Battery °C',
    'BMS °C', 'Cycles', 'Alarms', 'Location', 'Model', 'Battery', 'App', 'Device ID'],
  Trips: ['Vehicle', 'Trip', 'Start', 'End', 'Minutes', 'km', 'kWh', 'Wh/km', 'km per Ah', 'Avg km/h', 'Max km/h',
    'SOC start', 'SOC end', 'Regen kWh', 'Max A', 'Max kW', 'Max °C', 'Hard accel.', 'Score', 'From', 'To'],
  Charging: ['Vehicle', 'Session', 'Start', 'End', 'Minutes', 'Ah', 'kWh into battery', 'SOC start', 'SOC end',
    'Max A', 'Max °C', 'Full', 'Grid kWh (est.)', 'Cost Rs (est.)'],
  Daily: ['Vehicle', 'Date', 'km', 'kWh used', 'kWh charged', 'Regen kWh', 'Wh/km', 'Driving h', 'Charging h',
    'Car on h', 'Max km/h', 'Max cell Δ mV', 'Trips'],
  Events: ['Vehicle', 'Time', 'Event', 'Detail', 'Location'],
};

function doGet() {
  return json_({ ok: true, service: 'EcoSafar Fleet' });
}

function doPost(e) {
  let body;
  try {
    body = JSON.parse(e.postData.contents);
  } catch (err) {
    return json_({ ok: false, error: 'bad json' });
  }
  if (!body || body.key !== API_KEY) return json_({ ok: false, error: 'wrong key' });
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

function store_(b, root, ss) {
  const tz = Session.getScriptTimeZone();
  const dev = b.device || {};
  const vid = clean_(dev.vehicle || dev.id || 'unknown');
  const dk = clean_(dev.id || vid); // de-duplication key: one per phone install
  const vf = folder_(root, vid);
  const props = PropertiesService.getScriptProperties();
  const res = {};
  res.gps = appendCsv_(vf, dk, 'gps', b.gps || [], 'time,lat,lon,speed_kmh,accuracy_m,trip',
    r => [ts_(r[0], tz), r[1], r[2], r[3], r[4], r[5] == null ? '' : r[5]], props, tz);
  res.samples = appendCsv_(vf, dk, 'battery', b.samples || [],
    'time,voltage_v,current_a,soc_pct,cell_min_v,cell_max_v,batt_temp_c,mos_temp_c,speed_kmh,lat,lon',
    r => [ts_(r[0], tz)].concat(r.slice(1).map(v => (v == null ? '' : v))), props, tz);
  res.trips = appendRows_(ss, 'Trips', b.trips || [], dk, props, t => {
    const mins = Math.round((t.end - t.start) / 60000);
    return [vid, t.id, ts_(t.start, tz), ts_(t.end, tz), mins, t.km, r2_(t.wh / 1000),
      t.km > 0.2 ? Math.round(t.wh / t.km) : '', t.ah > 0 ? r2_(t.km / t.ah) : '', t.avg_spd, t.max_spd,
      t.soc_start, t.soc_end, r2_((t.regen_wh || 0) / 1000), t.max_a, t.max_kw, t.max_temp, t.harsh,
      t.score == null ? '' : t.score, map_(t.start_lat, t.start_lon), map_(t.end_lat, t.end_lon)];
  });
  res.charges = appendRows_(ss, 'Charging', b.charges || [], dk, props, c => [vid, c.id, ts_(c.start, tz),
    ts_(c.end, tz), Math.round((c.end - c.start) / 60000), c.ah, r2_(c.wh / 1000), c.soc_start, c.soc_end,
    c.max_a, c.max_temp, c.full ? 'yes' : 'no', r2_((c.grid_wh || 0) / 1000), c.cost]);
  res.events = appendRows_(ss, 'Events', b.events || [], dk, props, ev => [vid, ts_(ev.t, tz), ev.type,
    ev.detail || '', map_(ev.lat, ev.lon)]);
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
  const row = [vid, v(dev.customer), dev.phone ? "'" + dev.phone : '', ts_(st.t || Date.now(), tz), v(st.mode),
    v(st.bms), v(st.soc), v(st.range_km), v(st.today_km), v(st.odo_km), v(st.wh_km), v(st.km_ah), v(st.soh),
    v(st.capacity_ah), v(st.ir_mohm), v(st.delta_mv), v(st.batt_temp), v(st.mos_temp), v(st.cycles), v(st.alarms),
    map_(st.lat, st.lon), v(dev.model), v(dev.battery), v(dev.app), v(dev.id)];
  const n = Math.max(0, sh.getLastRow() - 1);
  const ids = n ? sh.getRange(2, 1, n, 1).getValues().map(r => String(r[0])) : [];
  const i = ids.indexOf(vid);
  if (i >= 0) sh.getRange(i + 2, 1, 1, row.length).setValues([row]);
  else sh.appendRow(row);
}

// ---------------- helpers ----------------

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

function day_(v, tz) {
  return v instanceof Date ? Utilities.formatDate(v, tz, 'yyyy-MM-dd') : String(v);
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
