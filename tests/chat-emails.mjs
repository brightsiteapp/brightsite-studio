// Customer sends info or a message -> Tom is emailed. Tom replies -> the customer is emailed.
import assert from 'node:assert/strict';
Object.assign(process.env, { SUPABASE_URL: 'http://db.test', SUPABASE_SERVICE_ROLE_KEY: 'k', CRON_SECRET: 's' });
const reply = (b, status = 200) => new Response(b === null ? null : JSON.stringify(b), { status, headers: { 'Content-Type': 'application/json' } });
const U = '11111111-1111-4111-8111-111111111111';
let me, chatted, sent = [];
const row = { id: 'shop', user_id: U, name: 'Hull Hair', data: { raw: { name: 'Hull Hair' } } };
globalThis.fetch = async (input, init = {}) => {
  const url = String(input.url || input), method = init.method || 'GET';
  if (url.endsWith('/send-email')) { sent.push(JSON.parse(init.body)); return reply({}); }
  if (url.includes('exp.host')) return reply({});
  if (url.includes('/auth/v1/admin/users/')) return reply({ id: U, email: 'owner@shop.com' });
  if (url.includes('/auth/v1/admin/users')) return reply({ users: [] });
  if (url.includes('/auth/v1/user')) return reply(me);
  if (url.includes('/messages')) return method === 'POST' ? reply(null, 201) : reply(chatted ? [{ id: 1 }] : []);
  if (url.includes('/businesses')) return reply(/user_id/.test(url) || !/select=id/.test(url) ? row : [row]);
  throw new Error('Unexpected ' + method + ' ' + url);
};
const { default: accounts } = await import('../api/admin-businesses.js');
const { default: welcome } = await import('../api/send-welcome.js');
async function call(handler, body) {
  sent = []; let status = 200; const res = { setHeader() {}, status(s) { status = s; return this; }, json() { return this; }, send() { return this; }, end() { return this; } };
  await handler({ method: 'POST', headers: { authorization: 'Bearer t' }, body, query: {} }, res); return status;
}
me = { id: U, email: 'owner@shop.com' };
assert.equal(await call(accounts, { action: 'notify-admin', kind: 'message', slug: 'shop', text: 'Use <b>blue</b>' }), 200);
assert.equal(sent.length, 1); assert.equal(sent[0].to, 'brightsiteapp@gmail.com'); assert.match(sent[0].subject, /Hull Hair/); assert.match(sent[0].html, /&lt;b&gt;blue/);
for (chatted of [false, true]) { assert.equal(await call(welcome, { slug: 'shop', fullName: 'Sam Lee', buildChoice: 'designer' }), 200); assert.equal(sent.length, 1, 'told about new info, chatted before: ' + chatted); assert.match(sent[0].subject, /sent their info/); }
assert.equal(await call(accounts, { action: 'push-customer', slug: 'shop', text: 'hi' }), 403); assert.equal(sent.length, 0, 'customers cannot send as Tom');
me = { id: 'someone', email: 'other@x.com' };
assert.equal(await call(accounts, { action: 'notify-admin', kind: 'message', slug: 'shop', text: 'x' }), 403); assert.equal(sent.length, 0);
me = { id: 'admin', email: 'brightsiteapp@gmail.com' };
assert.equal(await call(accounts, { action: 'push-customer', slug: 'shop', text: 'All done!' }), 200);
assert.equal(sent.length, 1); assert.equal(sent[0].to, 'owner@shop.com'); assert.match(sent[0].text, /All done!/);
row.user_id = 'broken'; assert.equal(await call(accounts, { action: 'push-customer', slug: 'shop', text: 'x' }), 200, 'a bad login id never breaks the reply');
console.log('Chat emails: all checks passed'); process.exit(0);
