// The home page. t(key, values) gives the text in the page's language, x is the site's data (web/site.json).
// The figures the page starts with stand in its text already, for search engines and browsers without scripts. They are worked out
// with the constants of assets/site.js, which works them out again when somebody moves a slider.
const fs = require('fs'), C = Object.fromEntries(Array.from(fs.readFileSync(require('path').join(__dirname, '../assets/site.js'), 'utf8').matchAll(/\b(WH_KM|LOSS|CO2_L|CO2_KWH) = ([\d.]+)/g), m => [m[1], +m[2]]));
const num = v => Math.round(v).toLocaleString('en-US');
const cost = (km, x) => { const kwh = km * C.WH_KM / 1000 / C.LOSS, petrol = km / 14 * x.petrol, power = kwh * x.unit; return { petrol, power, keep: petrol - power, co2: km / 14 * C.CO2_L - kwh * C.CO2_KWH }; };

module.exports = (t, x) => {
  const d200 = cost(200, x), month = cost(1500, x), d100 = cost(100, x);
  const ur = x.lang === 'ur', up = ur ? '../' : '', wa = 'https://wa.me/' + x.phone.replace(/\D/g, ''), tel = x.phone_show;
  const li = list => '<ul>' + list.map(i => `<li>${i}</li>`).join('') + '</ul>';
  return `<header class="top" id="top">
  <a class="brand" href="${up || './'}${ur ? 'ur/' : ''}" aria-label="EcoSafar">${x.mark}<span dir="ltr"><b>Eco</b><i>Safar</i></span></a>
  <nav id="nav" aria-label="${t('menu')}"><a href="#savings">${t('nav_save')}</a><a href="#range">${t('nav_range')}</a><a href="#change">${t('nav_change')}</a><a href="#app">${t('nav_app')}</a><a href="#questions">${t('nav_ask')}</a></nav>
  <span class="trip" id="trip" aria-hidden="true"><i><u></u></i><b dir="ltr"></b></span>
  <a class="lang" href="${ur ? '../' : 'ur/'}" lang="${ur ? 'en' : 'ur'}" hreflang="${ur ? 'en' : 'ur'}">${t('other_lang')}</a>
  <a class="my" href="${up}my/">${t('my')}</a>
</header>
<main>
<section class="hero">
  <div class="say"><h1>${t('h1')}</h1><p>${t('lead')}</p>
    <p class="go"><a class="btn green" href="#ask">${t('cta_ask')}</a><a class="btn line" href="#savings">${t('cta_save')}</a></p></div>
  <div class="stage" id="stage" dir="ltr">
    <canvas id="scene" role="img" aria-label="${t('drag_label')}"></canvas>
    <div class="meter pump" dir="auto"><span>${t('at_pump')}</span><b dir="ltr"><small>Rs</small> <em id="mp">${num(d200.petrol)}</em></b></div>
    <div class="meter home" dir="auto"><span>${t('at_home')}</span><b dir="ltr"><small>Rs</small> <em id="mh">${num(d200.power)}</em></b></div>
    <div class="cut" id="cut"><i><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l-6 6 6 6M15 6l6 6-6 6"/></svg></i><span dir="auto">${t('drag')}</span></div>
    <input id="wipe" type="range" min="0" max="100" value="50" aria-label="${t('drag_label')}">
  </div>
</section>

<section class="save" id="savings">
  <div class="sum" aria-live="polite">
    <h2>${t('save_h')}</h2>
    <p class="big"><span class="rs">${t('rs')}</span> <strong id="keep" dir="ltr">${num(month.keep)}</strong> <span>${t('save_month')}</span></p>
    <div class="bars"><span>${t('petrol')}</span><i><u class="p" id="bp" style="width:100%"></u></i><b id="vp" dir="ltr">Rs ${num(month.petrol)}</b><span>${t('electric')}</span><i><u class="e" id="be" style="width:${(month.power / month.petrol * 100).toFixed(1)}%"></u></i><b id="ve" dir="ltr">Rs ${num(month.power)}</b></div>
    <dl><div><dt>${t('in_year')}</dt><dd><span id="y1" dir="ltr">Rs ${num(month.keep * 12)}</span></dd></div><div><dt>${t('in_five')}</dt><dd><span id="y5" dir="ltr">Rs ${num(month.keep * 60)}</span></dd></div><div><dt>${t('co2_year')}</dt><dd><span id="co2" dir="ltr">${num(month.co2 * 12)}</span> <small>${t('kg')}</small></dd></div></dl>
    <p id="back" class="back"></p>
  </div>
  <form id="calc">
    <p>${t('save_p')}</p>
    <label class="wide" for="km"><span>${t('km_month')}</span><output id="okm" dir="ltr">1,500 km</output></label><input id="km" type="range" min="300" max="6000" step="100" value="1500">
    <div class="three"><label for="pl">${t('petrol_l')}<input id="pl" type="number" min="1" step="1" inputmode="decimal" value="${x.petrol}"></label><label for="kl">${t('km_l')}<input id="kl" type="number" min="1" step="0.5" inputmode="decimal" value="14"></label><label for="un">${t('unit')}<input id="un" type="number" min="0" step="1" inputmode="decimal" value="${x.unit}"></label></div>
    <fieldset class="seg"><legend>${t('solar')}</legend>${[0, 1, 2].map(i => `<label><input type="radio" name="solar" value="${i / 2}"${i ? '' : ' checked'}><span>${t('solar_' + i)}</span></label>`).join('')}</fieldset>
    <label for="quote">${t('quote')} <small>${t('quote_hint')}</small><input id="quote" type="number" min="0" step="10000" inputmode="numeric"></label>
    <p class="note"><span id="src">${t('save_src', { petrol: x.petrol, date: ur ? x.petrol_date_ur : x.petrol_date })} </span>${t('save_note')}</p>
  </form>
</section>

<section class="range" id="range">
  <div class="head"><h2>${t('range_h')}</h2><p>${t('range_p')}</p>
    <p class="big" aria-live="polite"><span>${t('about')}</span> <strong id="far" dir="ltr">200</strong> <span>${t('km')}</span></p><p id="round"></p></div>
  <div class="how"><fieldset class="seg"><legend>${t('how_fast')}</legend>${['city', 50, 60, 70, 80, 90].map((v, i) => `<label><input type="radio" name="speed" value="${v}"${i ? '' : ' checked'}><span>${v === 'city' ? t('city') : `<bdi dir="ltr">${v}</bdi> ${t('kmh')}`}</span></label>`).join('')}</fieldset>
    <fieldset class="seg"><legend>${t('people')}</legend>${[1, 2, 3, 4].map((v, i) => `<label><input type="radio" name="crew" value="${v}"${i ? '' : ' checked'}><span>${v}</span></label>`).join('')}</fieldset></div>
  <div class="roads" id="roads" dir="ltr">${x.roads.map((r, i) => `<div class="road ${r.kind}" data-r="${i}"><div class="shield">${r.no}</div><div class="way"><i></i><u></u>${r.stops.map(s => `<span class="town" style="--at:${(s[2] / 300 * 100).toFixed(1)}%" data-km="${s[2]}"><b>${ur ? s[1] : s[0]}</b><em>${s[2]}</em></span>`).join('')}</div></div>`).join('')}</div>
  <p class="note">${t('range_note')} ${t('osm')}.</p>
</section>

<section class="change" id="change">
  <h2>${t('change_h')}</h2>
  <div class="cols"><div class="out"><h3>${t('goes')}</h3>${li(t('goes_l'))}</div><div class="in"><h3>${t('comes')}</h3>${li(t('comes_l'))}</div><div class="same"><h3>${t('stays')}</h3>${li(t('stays_l'))}</div></div>
</section>

<section class="app" id="app">
  <div class="words"><h2>${t('app_h')}</h2><p>${t('app_p')}</p>
    <dl>${[1, 2, 3].map(i => `<dt>${t('app_' + i)}</dt><dd>${t('app_' + i + 'p')}</dd>`).join('')}</dl>
    <p class="go"><a class="btn green" href="${up}my/?demo${ur ? '&amp;lang=ur' : ''}">${t('demo_open')}</a><a class="btn line" href="${x.apk}">${t('apk')}</a></p></div>
  <figure><div class="phone"><iframe id="demo" title="My EcoSafar, demo" data-src="${up}my/?demo&amp;frame${ur ? '&amp;lang=ur' : ''}" loading="lazy"></iframe></div><figcaption>${t('demo_note')}</figcaption></figure>
</section>

<section class="pass" id="passport">
  <a class="card" href="${up}passport/?demo${ur ? '&amp;lang=ur' : ''}" aria-label="${t('pass_open')}"><span class="qr">${x.qr}</span><span class="scan">${t('pass_scan')}</span></a>
  <div><h2>${t('pass_h')}</h2><p>${t('pass_p')}</p><p class="go"><a class="btn deep" href="${up}passport/?demo${ur ? '&amp;lang=ur' : ''}">${t('pass_open')}</a></p></div>
</section>

<section class="faq" id="questions"><h2>${t('faq_h')}</h2><div>${t('faq').map((q, i) => `<details${i ? '' : ' open'}><summary>${q[0]}</summary><p>${q[1]}</p></details>`).join('')}</div></section>

<section class="ask" id="ask">
  <div><h2>${t('ask_h')}</h2><p>${t('ask_p')}</p>
    <p class="go"><a class="btn deep" id="wa" href="${wa}?text=${encodeURIComponent(t('wa_text'))}" rel="noopener">${t('whatsapp')}</a><a class="btn line" href="tel:${x.phone}">${t('call', { n: `<bdi dir="ltr">${tel}</bdi>` })}</a></p>
    <p class="odo" id="odo">${t('odo', { km: 100, p: num(d100.petrol), e: num(d100.power) })}</p></div>
  <form id="lead" novalidate>
    <div class="two"><label for="ln">${t('f_name')}<input id="ln" name="name" autocomplete="name" maxlength="60" required></label><label for="lp">${t('f_phone')}<input id="lp" name="phone" type="tel" autocomplete="tel" inputmode="tel" maxlength="25" dir="ltr" required></label></div>
    <div class="two"><label for="lc">${t('f_city')}<input id="lc" name="city" autocomplete="address-level2" maxlength="40"></label><label for="lm">${t('f_car')}<input id="lm" name="car" maxlength="60" placeholder="${t('f_car_ph')}"></label></div>
    <label for="lt">${t('f_text')}<textarea id="lt" name="text" rows="3" maxlength="500"></textarea></label>
    <label class="hp" aria-hidden="true">Website<input name="hp" tabindex="-1" autocomplete="off"></label>
    <button class="btn deep" type="submit">${t('f_send')}</button><p class="note">${t('f_privacy')}</p><p id="said" role="status"></p>
  </form>
</section>
</main>
<footer><a class="brand" href="#top">${x.mark}<span dir="ltr"><b>Eco</b><i>Safar</i></span></a><p>${t('foot')}</p><p class="links"><a href="${ur ? 'privacy.html' : 'privacy.html'}">${t('privacy')}</a><a href="${up}my/">${t('my')}</a><a href="${up}fleet/">${t('fleet')}</a></p></footer>`;
};
