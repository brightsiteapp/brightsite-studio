// Checks who gets reminder emails, the stop link, alerts and lost-payment detection. Nothing is really sent.
import assert from 'node:assert/strict';
Object.assign(process.env, { CRON_SECRET: 'secret', SUPABASE_URL: 'http://db.test', SUPABASE_SERVICE_ROLE_KEY: 'k' });
const ID = '11111111-1111-4111-8111-111111111111';
const { default: worker } = await import('data:text/javascript;base64,' + (await import('node:fs')).readFileSync(new URL('../notify-lead-worker/src/index.js', import.meta.url)).toString('base64'));
const workerEnv = { RESEND_API_KEY: 'x' };
let wrongKey = false;
let sent = [], meta = {}, resendOk = true;
globalThis.fetch = async (input, init = {}) => {
  const url = String(input.url || input);
  const reply = (b, status = 200) => new Response(JSON.stringify(b), { status, headers: { 'Content-Type': 'application/json' } });
  if (url.endsWith('fn=email-key')) {
    if (wrongKey) return reply({ key: Buffer.alloc(32, 9).toString('base64') });
    let out; emailPublicKey({}, { status() { return this; }, json(b) { out = b; } }); return reply(out);
  }
  // website emails go through the real worker code
  if (url.endsWith('.workers.dev/send-email')) return worker.fetch(new Request(url, init), workerEnv);
  if (url.includes('api.resend.com')) { if (resendOk) sent.push({ ...JSON.parse(init.body), key: init.headers['Idempotency-Key'] }); return reply({}, resendOk ? 200 : 500); }
  if (url.includes('/auth/v1/admin/users/')) { if (init.method === 'PUT') meta = JSON.parse(init.body).app_metadata; return reply({ id: ID, email: 'a@shop.com', app_metadata: meta }); }
  throw new Error('Unexpected request ' + url);
};
const { dueFollowup, runFollowups } = await import('../api/_lib/followups.js');
const { emailPublicKey, alertAdmin, unsubscribeUrl, validUnsubscribe, renderEmail, emailCustomer, CUSTOMER_EMAILS } = await import('../api/_lib/email.js');
const { unmatchedPlans } = await import('../api/_lib/domain-renewals.js');
const { supabaseAdmin } = await import('../api/_lib/supabase-admin.js');
const { default: lookup } = await import('../api/lookup.js');

const T = Date.parse('2027-01-10T10:00:00Z'), DAY = 864e5;
const user = (days, app_metadata = {}, email = 'a@shop.com') => ({ id: ID, email, created_at: new Date(T - days * DAY).toISOString(), app_metadata });
const due = (u, b = []) => dueFollowup(u, b, T)?.number ?? null;
assert.equal(due(user(0.5)), null, 'too soon');
assert.equal(due(user(1.1)), 1); assert.equal(due(user(1.1), [{ data: { raw: { draft: true } } }]), 1, 'half filled in still counts as unfinished');
assert.equal(due(user(2, { followupsSent: 1, followupAt: new Date(T - DAY).toISOString() })), null);
assert.equal(due(user(4.2, { followupsSent: 1, followupAt: new Date(T - 3 * DAY).toISOString() })), 2);
assert.equal(due(user(9, { followupsSent: 2, followupAt: new Date(T - 5 * DAY).toISOString() })), null, 'never more than two');
assert.equal(due(user(2, { followupsOff: true })), null, 'stopped');
assert.equal(due(user(20)), null, 'too old');
assert.equal(due({ ...user(1), created_at: '2026-12-01T00:00:00Z' }), null, 'joined before this was switched on');
assert.equal(due(user(2, {}, 'BrightSiteApp@gmail.com')), null, 'admin');
for (const data of [{ raw: { sentToDesigner: true } }, { raw: { draft: false } }, { demoUrl: 'x' }, { planActive: true }, { published: true }]) assert.equal(due(user(2), [{ data }]), null, 'already sent: ' + JSON.stringify(data));

const fake = { auth: { admin: { listUsers: async () => ({ data: { users: [user(1.2)] } }), updateUserById: async (id, v) => { meta = v.app_metadata; } } }, from: () => ({ select: async () => ({ data: [] }) }) };
const realNow = Date.now; Date.now = () => T;
await runFollowups(fake, true); assert.equal(sent.length, 0, 'dry run sends nothing');
resendOk = false; await runFollowups(fake, false); assert.deepEqual(meta, {}, 'a failed send is not marked as sent');
resendOk = true; await runFollowups(fake, false); Date.now = realNow;
assert.equal(sent.length, 1); assert.equal(meta.followupsSent, 1); assert.match(sent[0].html, /Stop them/); assert.ok(sent[0].headers['List-Unsubscribe']);

const link = new URL(unsubscribeUrl(ID)), t = link.searchParams.get('t');
assert.ok(validUnsubscribe(ID, t)); assert.ok(!validUnsubscribe(ID, 'nope'));
async function hit(method, token) { let status, body; const res = { setHeader() {}, status(s) { status = s; return this; }, send(b) { body = b; return this; } }; await lookup({ method, query: { fn: 'unsubscribe', u: ID, t: token } }, res); return { status, body }; }
meta = { followupsSent: 1 };
assert.equal((await hit('GET', t)).status, 200); assert.ok(!meta.followupsOff, 'just opening the link does not stop them');
assert.equal((await hit('POST', 'bad')).status, 400); assert.ok(!meta.followupsOff);
assert.equal((await hit('POST', t)).status, 200); assert.deepEqual(meta, { followupsSent: 1, followupsOff: true });

sent = []; await alertAdmin('x', 'Problem', 'Details'); assert.deepEqual(sent[0].to, ['brightsiteapp@gmail.com']); assert.match(sent[0].key, /^alert-x-/);
sent = []; assert.equal(await emailCustomer(supabaseAdmin(), ID, CUSTOMER_EMAILS.preview('<b>Shop')), true);
assert.deepEqual(sent[0].to, ['a@shop.com']); assert.ok(!sent[0].html.includes('<b>Shop'), 'names are escaped');
assert.equal(CUSTOMER_EMAILS.live('S', 'javascript:x').button.url.startsWith('https://brightsite.app'), true);
sent = []; wrongKey = true; assert.equal(await alertAdmin('z', 'P', 'D'), false, 'wrong signature refused'); wrongKey = false;
const nowT = Math.floor(Date.now() / 1000), fakeSig = Buffer.alloc(64, 1).toString('base64');
for (const sig of [undefined, 't=1,v1=00', `t=1,ed=${fakeSig}`, `t=${nowT},ed=${fakeSig}`]) assert.equal((await worker.fetch(new Request('https://w.test/send-email', { method: 'POST', body: '{"to":"x@y.com"}', headers: sig ? { 'X-BrightSite-Signature': sig } : {} }), workerEnv)).status, 401);
assert.equal(sent.length, 0, 'strangers cannot send email');
resendOk = false; assert.equal(await alertAdmin('y', 'P', 'D'), false, 'email trouble never throws');

const subs = [['ok', 's1'], ['off', 's2'], ['gone', 's3'], ['other', 's4']].map(([slug, id]) => ({ id, metadata: { slug } })).concat([{ id: 's5', metadata: {} }, { id: 's6', metadata: { slug: 'off', addon: 'x' } }]);
const rows = [{ id: 'ok', data: { planActive: true, stripeSubscriptionId: 's1' } }, { id: 'off', data: {} }, { id: 'other', data: { planActive: true, stripeSubscriptionId: 'old' } }];
const found = await unmatchedPlans({ subscriptions: { list: async function* () { yield* subs; } } }, { from: () => ({ select: async () => ({ data: rows }) }) });
assert.deepEqual(found.map(p => p.split(':')[0]), ['off', 'gone', 'other']);
if (process.env.OUT) (await import('node:fs')).writeFileSync(process.env.OUT, renderEmail({ ...CUSTOMER_EMAILS.preview('Hull Hair'), unsubscribe: 'https://x' }));
console.log('Emails: all checks passed'); process.exit(0);
