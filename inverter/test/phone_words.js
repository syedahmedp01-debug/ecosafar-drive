// What the page gives the phone app to say by itself, in both languages, for PhoneTest.kt.   node inverter/test/phone_words.js <folder>
const fs = require('fs'), path = require('path'), vm = require('vm');
const html = fs.readFileSync(path.join(__dirname, '../android/app/src/main/assets/index.html'), 'utf8'), code = html.slice(html.lastIndexOf('<script>') + 8, html.lastIndexOf('</script>'));
const nothing = () => {}, style = {setProperty: nothing};
for (const lang of ['en', 'ur']) {
  const w = {document: {addEventListener: nothing, documentElement: {style}, querySelector: () => null}, addEventListener: nothing, navigator: {language: lang}, localStorage: {getItem: () => null, setItem: nothing}, location: {search: '', hash: ''}, setTimeout: nothing, console};
  w.window = w;
  const [words, missing] = JSON.parse(vm.runInNewContext(`${code}\n;speak(chosenLang()); JSON.stringify([phoneWords(), urdu ? [...urdu.missing] : []])`, w));
  if (missing.length) { console.log('no Urdu for', missing); process.exit(1); }
  fs.writeFileSync(path.join(process.argv[2], `words-${lang}.json`), JSON.stringify(words));
}
