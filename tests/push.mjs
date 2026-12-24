// Runs the real alert code against a pretend Apple, Supabase and mail server.
import assert from 'node:assert/strict';
import http2 from 'node:http2';
import { generateKeyPairSync, verify } from 'node:crypto';

const { privateKey, publicKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
const got = { main: [], sandbox: [] }, dead = new Set(), sandboxOnly = new Set();
const apple = name => new Promise(ok => {
  const s = http2.createServer();
  s.on('stream', (st, h) => {
    let b = ''; st.on('data', d => { b += d; }); st.on('end', () => {
      const token = h[':path'].split('/').pop();
      const [a, c, sig] = h.authorization.replace('bearer ', '').split('.');
      assert.ok(verify('sha256', Buffer.from(`${a}.${c}`), { key: publicKey, dsaEncoding: 'ieee-p1363' }, Buffer.from(sig, 'base64url')), 'signed the way Apple checks it');
      assert.equal(JSON.parse(Buffer.from(c, 'base64url')).iss, '4Z55M8K597');
      const bad = dead.has(token) ? [410, 'Unregistered'] : name === 'main' && sandboxOnly.has(token) ? [400, 'BadDeviceToken'] : null;
      if (bad) { st.respond({ ':status': bad[0] }); return st.end(JSON.stringify({ reason: bad[1] })); }
      got[name].push({ token, topic: h['apns-topic'], ...JSON.parse(b) }); st.respond({ ':status': 200 }); st.end();
    });
  });
  s.listen(0, () => ok(`http://localhost:${s.address().port}`));
});
Object.assign(process.env, { SUPABASE_URL: 'http://db.test', SUPABASE_SERVICE_ROLE_KEY: 'k', APNS_HOSTS: `${await apple('main')},${await apple('sandbox')}`,
  APNS_KEY_ID: 'KEY1', APNS_KEY: privateKey.export({ type: 'pkcs8', format: 'pem' }).replace(/\n/g, '\\n') });

const reply = (b, status = 200) => new Response(b === null ? null : JSON.stringify(b), { status, headers: { 'Content-Type': 'application/json' } });
const U = '11111111-1111-4111-8111-111111111111', A = '22222222-2222-4222-8222-222222222222', O = '33333333-3333-4333-8333-333333333333';
const users = { [U]: { id: U, email: 'owner@shop.com', app_metadata: {} }, [A]: { id: A, email: 'brightsiteapp@gmail.com', app_metadata: {} }, [O]: { id: O, email: 'other@x.com', app_metadata: {} } };
const row = { id: 'shop', user_id: U, name: 'Hull Hair', data: { liveUrl: 'https://sites.brightsite.app/shop', raw: { name: 'Hull Hair', phone: '1', tags: [] } } };
let me, chatted = false;
globalThis.fetch = async (input, init = {}) => {
  const url = String(input.url || input), method = init.method || 'GET';
  if (url.endsWith('/send-email')) return reply({});
  const one = url.match(/\/auth\/v1\/admin\/users\/([\w-]+)/);
  if (one) {
    const u = users[one[1]];
    if (method === 'PUT') Object.assign(u.app_metadata, JSON.parse(init.body).app_metadata);
    return reply(u);
  }
  if (url.includes('/auth/v1/admin/users')) return reply({ users: Object.values(users) });
  if (url.includes('/auth/v1/user')) return me ? reply(me) : reply({}, 401);
  if (url.includes('/messages')) return method === 'POST' ? reply(null, 201) : reply(chatted ? [{ id: 1 }] : []);
  if (url.includes('/businesses')) {
    if (method === 'PATCH') { Object.assign(row, JSON.parse(init.body)); return reply(null, 204); }
    return reply(/select=id%2Cdata|select=id,data/.test(url) ? [row] : row);
  }
  throw new Error(`Unexpected ${method} ${url}`);
};
const { default: api } = await import('../api/admin-businesses.js');
const { default: welcome } = await import('../api/send-welcome.js');
async function call(who, body, handler = api) {
  me = who; got.main = []; got.sandbox = []; let status = 200;
  const res = { setHeader() {}, status(s) { status = s; return this; }, json() { return this; }, end() { return this; } };
  await handler({ method: 'POST', headers: { authorization: 'Bearer t' }, body, query: {} }, res);
  return status;
}
const to = t => got.main.concat(got.sandbox).filter(m => m.token === t);
const own = users[U], tom = users[A], P1 = 'a'.repeat(64), P2 = 'b'.repeat(64), app = 'app.brightsite.native';
const reg = (who, token, a = app) => call(who, { action: 'register-phone', token, app: a });

assert.equal(await reg(null, P1), 401); assert.equal(await reg(own, 'nope'), 400); assert.equal(await reg(own, P1, 'com.evil'), 400);
assert.equal(await reg(users[O], P1), 200); assert.equal(await reg(own, P1), 200); assert.equal(await reg(tom, P2), 200);
assert.deepEqual(users[O].app_metadata.phones, [], 'a phone only belongs to the last person who signed in on it');

await call(tom, { action: 'push-customer', slug: 'shop', text: 'All done!' });
assert.equal(to(P1).length, 1); assert.equal(to(P1)[0].aps.alert.body, 'All done!'); assert.equal(to(P1)[0].tab, 'messages'); assert.equal(to(P1)[0].topic, app); assert.equal(to(P2).length, 0, 'Tom is not told about his own message');

await call(own, { action: 'notify-admin', kind: 'message', slug: 'shop', text: 'Hi Tom' });
assert.equal(to(P2)[0].adminSlug, 'shop'); assert.equal(to(P2)[0].tab, 'messages'); assert.equal(to(P1).length, 0);
assert.equal(await call(users[O], { action: 'notify-admin', kind: 'details', slug: 'shop' }), 403);

for (const kind of ['preview', 'updated', 'live']) { await call(tom, { action: 'notify-customer', slug: 'shop', kind }); assert.equal(to(P1).length, 1, kind); assert.equal(to(P1)[0].tab, 'website'); }
assert.equal(await call(own, { action: 'notify-customer', slug: 'shop', kind: 'live' }), 403, 'customers cannot send alerts');

const save = raw => call(tom, { action: 'save-raw', slug: 'shop', raw });
await save({ phone: '1', tags: null, offers: [], sectionDoneClicked: { hours: true } }); assert.equal(to(P1).length, 0, 'nothing really changed');
await save({ phone: '2' }); assert.equal(to(P1).length, 1, 'told about an edit'); await save({ phone: '23' }); assert.equal(to(P1).length, 0, 'once per burst of typing');

own.app_metadata.alerts = {}; for (const n of [1, 0]) { await call(tom, { action: 'notify-customer', slug: 'shop', kind: 'edited' }); assert.equal(to(P1).length, n, 'an edit from the web admin, once'); }
const change = () => call(own, { action: 'notify-admin', kind: 'details', slug: 'shop' });
await change(); assert.equal(to(P2).length, 0, 'still filling in');
row.data.raw.sentToDesigner = true; await change(); assert.equal(to(P2).length, 1); await change(); assert.equal(to(P2).length, 0);
await call(own, { action: 'notify-admin', kind: 'signup', slug: 'shop' }); assert.equal(to(P2).length, 1); await call(own, { action: 'notify-admin', kind: 'signup', slug: 'shop' }); assert.equal(to(P2).length, 0);

await call(own, { action: 'notify-admin', kind: 'offline', slug: 'shop' }); assert.equal(to(P1).length + to(P2).length, 2, 'switched off on the web: both told');
await call(own, { action: 'notify-admin', kind: 'online', slug: 'shop', from: 'app' }); assert.equal(to(P1).length, 0); assert.equal(to(P2).length, 1);

for (chatted of [false, true]) { await call(own, { slug: 'shop', fullName: 'Sam Lee', buildChoice: 'designer' }, welcome); assert.equal(to(P2).length, 1, 'info sent, once'); assert.equal(to(P1).length, chatted ? 0 : 1); }

sandboxOnly.add(P1); await call(tom, { action: 'push-customer', slug: 'shop', text: 'x' }); assert.equal(got.sandbox.length, 1, 'test builds use Apple’s test service'); assert.equal(own.app_metadata.phones.length, 1);
dead.add(P1); await call(tom, { action: 'push-customer', slug: 'shop', text: 'x' }); assert.equal(own.app_metadata.phones.length, 0, 'a deleted app is forgotten'); assert.ok(own.app_metadata.alerts.edited, 'other settings kept');
await call(tom, { action: 'forget-phone', token: P2 }); assert.deepEqual(tom.app_metadata.phones, [], 'logging out stops alerts');

await reg(own, P2); delete process.env.APNS_KEY; assert.equal(await call(tom, { action: 'push-customer', slug: 'shop', text: 'x' }), 200, 'no key yet: everything else still works'); assert.equal(to(P2).length, 0);
process.env.APNS_KEY = 'x'; process.env.APNS_HOSTS = 'http://localhost:1'; assert.equal(await call(tom, { action: 'push-customer', slug: 'shop', text: 'x' }), 200, 'Apple being down breaks nothing');
console.log('Alerts: all checks passed'); process.exit(0);
