module.exports = (t, x) => {
  const ur = x.lang === 'ur';
  return `<header class="top plain"><a class="brand" href="./">${x.mark}<span dir="ltr"><b>Eco</b><i>Safar</i></span></a><a class="lang" href="${ur ? '../privacy.html' : 'ur/privacy.html'}" lang="${ur ? 'en' : 'ur'}">${t('other_lang')}</a></header>
<main class="text"><h1>${t('p_title')}</h1>${t('p_body').map(p => `<h2>${p[0]}</h2><p>${p[1].replace('{phone}', `<bdi dir="ltr">${x.phone_show}</bdi>`)}</p>`).join('')}<p><a href="./">${t('p_back')}</a></p></main>`;
};
