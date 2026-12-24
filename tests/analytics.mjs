// The site worker counts visitors by device and contact clicks by kind. Storage is faked; nothing real is contacted.
import assert from 'node:assert/strict';
import fs from 'node:fs';
const src = fs.readFileSync(new URL('../workers/brightsite-upload/index.js', import.meta.url), 'utf8');
const { default: worker } = await import('data:text/javascript;base64,' + Buffer.from(src).toString('base64'));
const store = new Map([['live/shop', '{}'], ['shop/site/index.html', '<html><head></head><body>Hi</body></html>']]);
const etags = new Map(); let n = 0; const later = () => new Promise(r => setTimeout(r, 5));
const wrap = (v, etag) => v == null ? null : { etag, text: async () => v, json: async () => JSON.parse(v), body: v, httpMetadata: {} };
const env = { MEDIA: { get: async k => { await later(); return wrap(store.get(k), etags.get(k)); }, head: async k => store.has(k) ? {} : null, put: async (k, v, o = {}) => {
  await later(); const c = o.onlyIf || {};
  if (c.etagMatches && c.etagMatches !== etags.get(k)) return null;
  if (c.etagDoesNotMatch === '*' && store.has(k)) return null;
  store.set(k, v); etags.set(k, String(++n)); return {};
} } };
const host = src.match(/WORKER_HOST = '([^']+)'/)[1];
const hit = async (ua, ip, path = '/site/shop/', body) => {
  const jobs = [];
  const req = new Request(`https://${host}${path}`, { method: body ? 'POST' : 'GET', body, headers: { 'User-Agent': ua, 'CF-Connecting-IP': ip } });
  // Like Cloudflare: the body can't be read once the response has gone.
  let replied = false; const read = req.text.bind(req); req.text = async () => { await later(); if (replied) throw new Error('body gone'); return read(); };
  const r = await worker.fetch(req, env, { waitUntil: p => jobs.push(p) });
  replied = true; await Promise.all(jobs); return r;
};
const iphone = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605 Mobile/15E148 Safari/604.1', android = 'Mozilla/5.0 (Linux; Android 15; Pixel 9) Chrome/130 Mobile Safari/537.36';
const mac = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) Chrome/130 Safari/537.36', win = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/130 Safari/537.36';
assert.equal((await hit(iphone, '1.1.1.1')).status, 200);
await hit(iphone, '1.1.1.1'); await hit(android, '2.2.2.2'); await hit(mac, '3.3.3.3'); await hit(win, '4.4.4.4'); await hit(win, '4.4.4.4'); await hit('Googlebot/2.1', '5.5.5.5');
for (const k of ['email', 'email', 'phone', 'rubbish']) await hit(iphone, '1.1.1.1', '/track/shop', JSON.stringify({ t: 'click', p: '/', k }));
const day = JSON.parse([...store].find(([k]) => k.startsWith('stats/shop/'))[1]);
assert.equal(day.views, 6); assert.equal(day.visitors.length, 4);
assert.deepEqual(day.devices, { mobile: 2, desktop: 2 }); assert.deepEqual(day.clicks, { email: 2, phone: 1 });
await Promise.all([{ t: 'click', k: 'phone' }, { t: 'time', s: 12 }, { t: 'form' }, { t: 'click', k: 'whatsapp' }].map(e => hit(iphone, '1.1.1.1', '/track/shop', JSON.stringify({ p: '/', ...e }))));
const after = JSON.parse([...store].find(([k]) => k.startsWith('stats/shop/'))[1]);
assert.deepEqual(after.clicks, { email: 2, phone: 2, whatsapp: 1 }, 'events landing together all count'); assert.equal(after.forms, 1); assert.equal(after.pages['/'].seconds, 12); assert.equal(after.views, 6);
console.log('ok   visitors counted once each by device, contact clicks by kind, bots ignored');
