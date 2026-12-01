// Walks through the app as a real signed-in person and writes screenshots to ./shots; prints console errors per page.
// Usage (in the pw container, serve.mjs running, seed.json present):
//   node shots.mjs [--role staff|student|public|all] [--size phone|desk] [--dark] [--only name,name] [--scale 1] [--verbose]
import { chromium } from 'playwright-core';
import fs from 'node:fs';

const arg = (name, fallback) => {
  const i = process.argv.indexOf(`--${name}`);
  if (i < 0) return fallback;
  const v = process.argv[i + 1];
  return v === undefined || v.startsWith('--') ? true : v;
};
const role = arg('role', 'all');
const size = arg('size', 'phone');
const dark = arg('dark', false) === true;
const only = typeof arg('only', null) === 'string' ? arg('only').split(',') : null;
const scale = Number(arg('scale', 1));
const verbose = arg('verbose', false) === true;
const ids = JSON.parse(fs.readFileSync('seed.json', 'utf8'));
const ORIGIN = 'http://127.0.0.1:8080';
const out = './shots';
fs.mkdirSync(out, { recursive: true });

const c = ids.courseId;
const TOURS = {
  public: [
    ['giris-kod', '/'], ['giris', '/login'], ['yoklama-akisi', `/c/${ids.openCode}`],
  ],
  staff: [
    ['dersler', '/t'], ['ders', `/t/courses/${c}`], ['ders-ogrenci', `/t/courses/${c}/students/${ids.studentPersonId}`],
    ['ogrenme', `/t/courses/${c}/learning`], ['derslikler', '/t/classrooms'], ['oturum-yeni', `/t/sessions/new?courseId=${c}`],
    ['oturum-acik', `/t/sessions/${ids.openSession}`], ['oturum-kapali', `/t/sessions/${ids.closedSession}`],
    ['projeksiyon', `/t/sessions/${ids.openSession}/display`], ['kalibrasyon', `/t/sessions/${ids.openSession}/calibrate`],
    ['sinav', `/t/exams/${ids.examId}`], ['sinav-duzenle', `/t/exams/${ids.examId}/edit`], ['sinav-giris', `/t/exams/${ids.examId}/entry`],
    ['sinav-kagitlar', `/t/exams/${ids.examId}/sheets`], ['sinav-yeni', `/t/exams/new?courseId=${c}`], ['kisiler', '/t/admin/people'],
    ['agent', '/agent'], ['agent-yardim', '/agent/help'], ['hesap', '/account'],
    ['havuz', `/courses/${c}/pool`], ['havuz-bolum', `/courses/${c}/pool/chapters/${ids.chapters[0]}`],
    ['havuz-soru', `/courses/${c}/pool/questions/${ids.questionIds[0]}`], ['havuz-inceleme', `/courses/${c}/pool/staff/review`],
    ['havuz-ogrenciler', `/courses/${c}/pool/staff/students`], ['havuz-ogrenci', `/courses/${c}/pool/staff/students/${ids.studentPersonId}`],
    ['havuz-bolumler', `/courses/${c}/pool/staff/chapters`], ['havuz-bildirimler', `/courses/${c}/pool/staff/flags`],
    ['havuz-sinavlar', `/courses/${c}/pool/staff/exams`], ['havuz-sinav', `/courses/${c}/pool/staff/exams/${ids.poolExamId}`],
    ['havuz-baski', `/courses/${c}/pool/staff/exams/${ids.poolExamId}/print/1`],
  ],
  student: [
    ['derslerim', '/courses'], ['dersim', `/courses/${c}`], ['sonucum', `/courses/${c}/results/${ids.examId}`],
    ['havuz', `/courses/${c}/pool`], ['havuz-bolum', `/courses/${c}/pool/chapters/${ids.chapters[0]}`],
    ['havuz-bolum-sorular', `/courses/${c}/pool/chapters/${ids.chapters[0]}?tab=questions`],
    ['havuz-soru-cevapli', `/courses/${c}/pool/questions/${ids.questionIds[0]}`], ['havuz-soru-yeni', `/courses/${c}/pool/questions/${ids.questionIds[2]}`],
    ['havuz-soru-yaz', `/courses/${c}/pool/chapters/${ids.chapters[1]}/new`], ['havuz-benim', `/courses/${c}/pool/mine`],
    ['agent', '/agent'], ['hesap', '/account'],
  ],
};
const LOGIN = { staff: ['admin', 'admin123'], student: ['ogrenci1', 'ogrenci123'] };

const browser = await chromium.launch({ args: ['--no-sandbox', '--enable-unsafe-swiftshader', '--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream'] });
let failures = 0;

for (const r of role === 'all' ? ['public', 'staff', 'student'] : [role]) {
  const context = await browser.newContext({
    viewport: size === 'desk' ? { width: 1360, height: 860 } : { width: 412, height: 892 },
    deviceScaleFactor: scale, colorScheme: dark ? 'dark' : 'light', locale: 'tr-TR', timezoneId: 'Europe/Istanbul',
    hasTouch: size !== 'desk', permissions: ['camera', 'geolocation', 'clipboard-read', 'clipboard-write'],
    geolocation: { latitude: 39.95, longitude: 32.6 },
  });
  if (LOGIN[r]) {
    // Sign in through the API; the browser context shares the cookies.
    await context.request.get(`${ORIGIN}/api/auth/csrf`);
    const xsrf = (await context.cookies(ORIGIN)).find(k => k.name === 'XSRF-TOKEN')?.value;
    const res = await context.request.post(`${ORIGIN}/api/auth/login`, { data: { username: LOGIN[r][0], password: LOGIN[r][1] }, headers: { 'X-XSRF-TOKEN': xsrf } });
    if (!res.ok()) throw new Error(`login ${r}: ${res.status()}`);
  }
  const page = await context.newPage();
  let errors = [];
  page.on('pageerror', e => errors.push(`pageerror: ${e.message.slice(0, 400)}`));
  page.on('console', m => {
    if (verbose) console.log(`  [${m.type()}]`, m.text().slice(0, 2000));
    if (m.type() === 'error') errors.push(m.text().slice(0, 600));
  });
  page.on('requestfailed', q => errors.push(`request failed: ${q.url().slice(0, 140)} ${q.failure()?.errorText ?? ''}`));
  page.on('response', q => { if (q.status() >= 400 && !q.url().includes('/api/auth/me')) errors.push(`HTTP ${q.status()} ${q.request().method()} ${q.url().replace(ORIGIN, '').slice(0, 140)}`); });

  await page.goto(`${ORIGIN}/app/`, { waitUntil: 'load' });
  await page.waitForSelector('flt-glass-pane, flutter-view', { timeout: 40000 });
  await page.waitForTimeout(2500);

  for (const [name, route] of TOURS[r]) {
    if (only && !only.includes(name)) continue;
    errors = [];
    await page.evaluate(h => { window.location.hash = h; }, `#${route}`);
    await page.waitForTimeout(2600);
    const file = `${out}/${size}${dark ? '-koyu' : ''}-${r}-${name}.png`;
    await page.screenshot({ path: file });
    console.log(errors.length ? '✗' : '✓', `${r}/${name}`, route);
    for (const e of [...new Set(errors)].slice(0, 6)) console.log('    ', e);
    if (errors.length) failures++;
  }
  await context.close();
}
await browser.close();
console.log(failures ? `${failures} page(s) with errors` : 'no errors');
