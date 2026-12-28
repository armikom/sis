// Student view end to end in a real browser: web client (server's own pages), then the Flutter client.
//   SCRIPT=view-as.mjs tool/preview.sh        screenshots → build/shots/view-as-*.png
import { chromium } from 'playwright-core';
import fs from 'node:fs';

const ids = JSON.parse(fs.readFileSync('seed.json', 'utf8'));
const c = ids.courseId, p = ids.studentPersonId;
fs.mkdirSync('./shots', { recursive: true });
const browser = await chromium.launch({ args: ['--no-sandbox', '--enable-unsafe-swiftshader'] });
const check = (ok, what) => { console.log(ok ? '✓' : '✗', what); if (!ok) process.exitCode = 1; };

async function signedIn(origin, viewport) {
  const context = await browser.newContext({ viewport, locale: 'tr-TR', timezoneId: 'Europe/Istanbul' });
  await context.request.get(`${origin}/api/auth/csrf`);
  const xsrf = (await context.cookies(origin)).find(k => k.name === 'XSRF-TOKEN')?.value;
  const res = await context.request.post(`${origin}/api/auth/login`,
    { data: { username: 'admin', password: 'admin123' }, headers: { 'X-XSRF-TOKEN': xsrf } });
  if (!res.ok()) throw new Error(`login: ${res.status()}`);
  return context;
}

{
  const O = 'http://app:8080';
  const context = await signedIn(O, { width: 1280, height: 800 });
  const page = await context.newPage();
  page.on('pageerror', e => check(false, `pageerror ${e.message}`));
  await page.goto(`${O}/t/courses/${c}/students/${p}`);
  const start = page.getByRole('button', { name: 'Öğrenci olarak gör' });
  await start.waitFor();
  await page.screenshot({ path: 'shots/view-as-web-1.png' });
  await start.click();
  await page.waitForURL(`${O}/courses/${c}`);
  const back = page.getByRole('button', { name: 'Hesabıma dön' });
  await back.waitFor();
  await page.waitForTimeout(800);
  await page.screenshot({ path: 'shots/view-as-web-2.png' });
  await page.goto(`${O}/courses/${c}/results/${ids.examId}`);
  await back.waitFor();
  await page.waitForTimeout(800);
  await page.screenshot({ path: 'shots/view-as-web-3.png' });
  await page.goto(`${O}/courses/${c}/pool/questions/${ids.questionIds[2]}`);
  await back.waitFor();
  await page.waitForTimeout(800);
  await page.screenshot({ path: 'shots/view-as-web-4.png' });
  await page.goto(`${O}/t`);
  await page.waitForURL(`${O}/courses`);
  check(true, 'web: staff area closed in student view');
  await back.click();
  await page.waitForURL(`${O}/t/courses/${c}/students/${p}`);
  await start.waitFor();
  check(await back.count() === 0, 'web: back in the staff account');
  await context.close();
}

{
  const O = 'http://127.0.0.1:8080';
  const context = await signedIn(O, { width: 412, height: 892 });
  const page = await context.newPage();
  page.on('pageerror', e => check(false, `pageerror ${e.message}`));
  await page.goto(`${O}/app/#/t/courses/${c}/students/${p}`);
  await page.waitForSelector('flt-glass-pane, flutter-view', { timeout: 40000 });
  await page.waitForTimeout(4000);
  await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
  const start = page.getByRole('button', { name: 'Öğrenci olarak gör' });
  await start.waitFor();
  await page.screenshot({ path: 'shots/view-as-app-1.png' });
  await start.click();
  const back = page.getByRole('button', { name: 'Hesabıma dön' });
  await back.waitFor();
  await page.waitForTimeout(2000);
  check(page.url().endsWith(`#/courses/${c}`), `app: student page ${page.url()}`);
  await page.screenshot({ path: 'shots/view-as-app-2.png' });
  await back.click();
  await start.waitFor();
  await page.waitForTimeout(1500);
  check(page.url().endsWith(`#/t/courses/${c}/students/${p}`), `app: back ${page.url()}`);
  await page.screenshot({ path: 'shots/view-as-app-3.png' });
}
await browser.close();
