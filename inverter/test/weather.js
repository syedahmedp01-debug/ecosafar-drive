// The two weather services the app asks, played here: answers in the form of Open-Meteo and of MET Norway for any place, clear days and cloudy ones in turn.
//   const sky = require('./weather'); sky.answer(url) -> {status, text}; sky.asked: every address that was asked for; sky.down = true: Open-Meteo is too busy
const fs = require('fs'), path = require('path'), vm = require('vm');
const A = vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../app/js/46-sky.js'), 'utf8') + '\n;({sunAt, clearSky})', {Math, Date, Array, Object, Number});
const asked = [], cloudsOf = t => [4, 8, 55, 6, 88, 10, 30][Math.floor((t + 18000) / 86400) % 7];
function light(t, lat, lon) {  // the hour that begins at t
  const c = cloudsOf(t) / 100, up = Math.max(0, A.sunAt(t + 1800, lat, lon)[2]), s = A.clearSky(up), beam = s[1] * .9 * Math.pow(1 - c, 1.6), rest = Math.min(s[2] * (1 + 2.2 * c) * (1 - .35 * c * c), s[0] * .8);
  return [beam * up + rest, beam, rest];
}
function meteo(q) {
  const lat = +q.get('latitude'), lon = +q.get('longitude'), day = Math.floor(Date.now() / 864e5) * 86400, from = day - q.get('past_days') * 86400, to = day + q.get('forecast_days') * 86400;
  const h = {time: []}, names = q.get('hourly').split(','), values = {shortwave_radiation: l => l[0], direct_normal_irradiance: l => l[1], diffuse_radiation: l => l[2], temperature_2m: () => 19, cloud_cover: (l, t) => cloudsOf(t), precipitation: (l, t) => (cloudsOf(t) > 80 ? .4 : 0)};
  names.forEach(n => { h[n] = []; });
  for (let t = from; t < to; t += 3600) { const l = light(t - 3600, lat, lon); h.time.push(t); names.forEach(n => h[n].push(Math.round(values[n](l, t - 3600) * 10) / 10)); }  // its light is the average of the hour before
  return {latitude: lat, longitude: lon, utc_offset_seconds: 0, hourly: h};
}
function norway() {
  const now = Math.floor(Date.now() / 3600e3) * 3600, list = [];
  for (let t = now; t < now + 9 * 86400; t += t < now + 60 * 3600 ? 3600 : 21600) {
    const c = cloudsOf(t), data = {instant: {details: {air_temperature: 19, cloud_area_fraction: c}}};
    data[t < now + 60 * 3600 ? 'next_1_hours' : 'next_6_hours'] = {details: {precipitation_amount: c > 80 ? .4 : 0}};
    list.push({time: new Date(t * 1000).toISOString(), data});
  }
  return {properties: {timeseries: list}};
}
const me = module.exports = {
  asked, down: false, hosts: /^https:\/\/(api\.open-meteo\.com|api\.met\.no)\//,
  answer(url) {
    const u = new URL(url);
    asked.push(url);
    if (u.hostname === 'api.met.no') return {status: 200, text: JSON.stringify(norway())};
    return me.down ? {status: 429, text: '{"error":true}'} : {status: 200, text: JSON.stringify(meteo(u.searchParams))};
  }
};
