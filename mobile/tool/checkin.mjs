// Drives the public check-in flow up to the camera step with Chromium's fake camera: shows that the scanner starts
// under the server's Content-Security-Policy (vendored zxing, no CDN). Screenshots → ./shots/checkin-*.png
import { chromium } from 'playwright-core';
import fs from 'node:fs';

const ids = JSON.parse(fs.readFileSync('seed.json', 'utf8'));
const ORIGIN = 'http://127.0.0.1:8080';
fs.mkdirSync('./shots', { recursive: true });
const browser = await chromium.launch({ args: ['--no-sandbox', '--enable-unsafe-swiftshader', '--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream'] });
const context = await browser.newContext({ viewport: { width: 412, height: 892 }, locale: 'tr-TR', hasTouch: true,
  permissions: ['camera', 'geolocation'], geolocation: { latitude: 39.95, longitude: 32.6 } });
const page = await context.newPage();
page.on('pageerror', e => console.log('pageerror:', e.message.slice(0, 400)));
page.on('console', m => { if (m.type() === 'error' || m.type() === 'warning') console.log(`[${m.type()}]`, m.text().slice(0, 500)); });
page.on('requestfailed', q => console.log('request failed:', q.url().slice(0, 140), q.failure()?.errorText ?? ''));
page.on('response', q => { if (q.status() >= 400) console.log('HTTP', q.status(), q.url().replace(ORIGIN, '').slice(0, 120)); });
page.on('request', q => { if (!q.url().startsWith(ORIGIN) && !q.url().startsWith('blob:') && !q.url().startsWith('data:')) console.log('EXTERNAL REQUEST:', q.url().slice(0, 160)); });

await page.goto(`${ORIGIN}/app/#/c/${ids.openCode}`, { waitUntil: 'load' });
await page.waitForSelector('flt-glass-pane, flutter-view', { timeout: 40000 });
await page.waitForTimeout(3500);
await page.mouse.click(206, 440);
await page.keyboard.type('20260012', { delay: 40 });
await page.keyboard.press('Enter');
await page.waitForTimeout(2500);
await page.screenshot({ path: './shots/checkin-1-intro.png' });
// The intro's primary button sits in the lower half of the card; try the usual spots until the camera starts.
for (const y of [560, 600, 640, 520, 680, 720]) {
  await page.mouse.click(206, y);
  await page.waitForTimeout(1500);
  if (await page.evaluate(() => !!document.querySelector('video'))) break;
}
await page.waitForTimeout(5000);
await page.screenshot({ path: './shots/checkin-2-kamera.png' });
console.log('video element:', await page.evaluate(() => { const v = document.querySelector('video'); return v ? `${v.videoWidth}x${v.videoHeight} paused=${v.paused}` : 'none'; }));
console.log('zxing script:', await page.evaluate(() => [...document.scripts].map(s => s.src).filter(s => /zxing/i.test(s)).join(', ') || 'none'));
await browser.close();
