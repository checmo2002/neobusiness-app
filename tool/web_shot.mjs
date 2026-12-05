// Chụp web (bản tham chiếu) để so với app: node tool/web_shot.mjs <email> <out.png> [view] [width] [height] [theme] [js]
// view: data-view của web (home, chat, tasks, att, calendar, drive, people, …). js: đoạn JS chạy thêm trước khi chụp (bấm nút…).
import { chromium } from '/opt/npm-tools/node_modules/playwright/index.mjs';
const [email, out, view = 'home', w = '1400', h = '900', theme = 'dark', js = ''] = process.argv.slice(2);
const base = process.env.NEO_SERVER || 'http://127.0.0.1:4015';
const b = await chromium.launch();
const p = await b.newPage({ viewport: { width: +w, height: +h } });
await p.goto(base + '/app');
await p.evaluate(async ([e, t]) => {
  await fetch('/api/login', { method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Bex': '1' }, body: JSON.stringify({ email: e, password: 'matkhau123' }) });
  localStorage.setItem('bex-theme', t); localStorage.setItem('bex-browser-note', '1');
}, [email, theme]);
await p.goto(base + '/app'); await p.waitForTimeout(2000);
await p.evaluate(() => document.querySelector('.bnote')?.remove());
if (view !== 'home') { await p.evaluate((v) => document.querySelector(`[data-view="${v}"]`)?.click(), view); await p.waitForTimeout(1200); }
if (js) { await p.evaluate(js); await p.waitForTimeout(1000); }
await p.screenshot({ path: out });
await b.close();
