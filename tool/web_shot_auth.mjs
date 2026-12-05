// Chụp web không qua web_shot.mjs: trang CHƯA đăng nhập (đăng nhập, đăng ký, /join/…, /reset/…), hoặc đăng nhập có mã 2 lớp.
// node tool/web_shot_auth.mjs <out.png> [path=/app] [width] [height] [theme] [js]
// Đăng nhập trước khi chụp: NEO_EMAIL=root@neo.test NEO_TOTP=<bí mật base32> (mật khẩu matkhau123).
import crypto from 'node:crypto';
import { chromium } from '/opt/npm-tools/node_modules/playwright/index.mjs';
const [out, path = '/app', w = '1400', h = '900', theme = 'dark', js = ''] = process.argv.slice(2);
const base = process.env.NEO_SERVER || 'http://127.0.0.1:4015';
const totp = (s) => { const B = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'; let bits = 0, v = 0; const o = [];
  for (const ch of s) { v = (v << 5) | B.indexOf(ch); bits += 5; if (bits >= 8) { o.push((v >>> (bits - 8)) & 255); bits -= 8; } }
  const b = Buffer.alloc(8); b.writeBigUInt64BE(BigInt(Math.floor(Date.now() / 30000)));
  const hm = crypto.createHmac('sha1', Buffer.from(o)).update(b).digest(); const off = hm[hm.length - 1] & 15;
  return ((hm.readUInt32BE(off) & 0x7fffffff) % 1000000).toString().padStart(6, '0'); };
const b = await chromium.launch();
const p = await b.newPage({ viewport: { width: +w, height: +h } });
await p.goto(base + '/app');
await p.evaluate(async ([t, e, code]) => {
  localStorage.setItem('bex-theme', t); localStorage.setItem('bex-browser-note', '1');
  if (!e) return;
  const H = { 'Content-Type': 'application/json', 'X-Bex': '1' };
  await fetch('/api/login', { method: 'POST', headers: H, body: JSON.stringify({ email: e, password: 'matkhau123' }) });
  if (code) await fetch('/api/login/otp', { method: 'POST', headers: H, body: JSON.stringify({ code }) });
}, [theme, process.env.NEO_EMAIL || '', process.env.NEO_TOTP ? totp(process.env.NEO_TOTP) : '']);
await p.goto(base + path); await p.waitForTimeout(2000);
await p.evaluate(() => document.querySelector('.bnote')?.remove());
if (js) { await p.evaluate(js); await p.waitForTimeout(1200); }
await p.screenshot({ path: out });
await b.close();
