// Runs the real Stripe webhook handler against fake Stripe, Supabase and Cloudflare servers.
import assert from 'node:assert/strict';
import { Readable } from 'node:stream';
import Stripe from 'stripe';

Object.assign(process.env, { STRIPE_SECRET_KEY: 'sk_test_x', STRIPE_WEBHOOK_DOMAIN_SECRET: 'whsec_test', SUPABASE_URL: 'http://db.test', SUPABASE_SERVICE_ROLE_KEY: 'k', CLOUDFLARE_ACCOUNT_ID: 'acct', CLOUDFLARE_API_TOKEN: 't', SITE_PUBLISH_KEY: 'p' });
let db, messages, calls, registerFails, owned;
function reset(data = {}) { db = { id: 'shop', name: 'Shop', data }; messages = []; calls = []; registerFails = false; owned = false; }
const reply = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
const realFetch = globalThis.fetch;
globalThis.fetch = async (input, init = {}) => {
  const url = String(input.url || input), method = init.method || 'GET';
  calls.push(`${method} ${url}`);
  if (url.includes('db.test/rest/v1/businesses')) {
    if (method === 'PATCH') { Object.assign(db, JSON.parse(init.body)); return new Response(null, { status: 204 }); }
    return reply(db);
  }
  if (url.includes('db.test/rest/v1/messages')) { messages.push(JSON.parse(init.body)); return new Response(null, { status: 201 }); }
  if (url.includes('db.test/auth')) return reply({ users: [] });
  if (url.includes('/registrar/registrations') && method === 'POST') {
    if (registerFails || owned) return reply({ success: false, errors: ['refused'] }, 400);
    owned = true; return reply({ success: true, result: {} });
  }
  if (url.includes('/registrar/')) return owned ? reply({ success: true, result: { expires_at: '2027-12-01' } }) : reply({ success: false }, 404);
  if (url.includes('/zones?')) return reply({ success: true, result: [{ id: 'z' }] });
  if (url.includes('/workers/domains')) return reply({ success: true, result: {} });
  if (url.includes('/publish')) return reply({ live: true, url: 'https://sites.brightsite.app/shop' });
  if (url.includes('exp.host') || url.endsWith('/send-email')) return reply({});
  throw new Error('Unexpected request ' + url);
};
// Stripe's SDK uses node's https, so stand in for the few calls the webhook makes.
const addons = [];
const proto = Object.getPrototypeOf(new Stripe('sk_test_x').subscriptions);
proto.retrieve = async () => ({ id: 'sub_1', customer: 'cus_1', default_payment_method: 'pm_1' });
proto.create = async (p) => { addons.push({ id: 'sub_addon', status: 'active', ...p }); return {}; };
proto.list = async () => ({ data: addons });
proto.cancel = async (id) => { const a = addons.find(x => x.id === id); a.status = 'canceled'; return a; };

const { default: handler } = await import('../api/register-domain.js');
async function send(type, object) {
  const payload = JSON.stringify({ id: 'evt', object: 'event', type, data: { object } });
  const req = Readable.from([payload]);
  req.method = 'POST';
  req.headers = { 'stripe-signature': new Stripe('sk_test_x').webhooks.generateTestHeaderString({ payload, secret: 'whsec_test' }) };
  let status; const res = { status(s) { status = s; return this; }, json() { return this; } };
  await handler(req, res);
  return status;
}
const paid = (extra = {}) => ({ id: 'cs_1', subscription: 'sub_1', customer: 'cus_1', metadata: { slug: 'shop', plan: 'essential', billing: 'annual', publish_on_payment: 'true', ...extra } });
const registers = () => calls.filter(c => c.startsWith('POST') && c.includes('/registrar/registrations')).length;

reset();
assert.equal(await send('checkout.session.completed', paid({ addon_separate: 'true' })), 200, 'payment without a domain succeeds');
assert.equal(db.data.published, true); assert.equal(db.data.planActive, true);
assert.equal(db.data.stripeSubscriptionId, 'sub_1', 'subscription is saved');
assert.equal(messages.length, 1, 'live message sent'); assert.equal(addons.length, 1, 'add-on started');

await send('checkout.session.completed', paid());
assert.equal(messages.length, 1, 'a repeat does not announce it twice');

reset();
assert.equal(await send('checkout.session.completed', paid({ domain: 'shop.com' })), 200);
assert.equal(db.data.domainRegistered, true); assert.equal(registers(), 1);
assert.equal(await send('checkout.session.completed', paid({ domain: 'shop.com' })), 200, 'retry succeeds');
assert.equal(registers(), 1, 'retry does not buy the domain again');

reset(); registerFails = true;
assert.equal(await send('checkout.session.completed', paid({ domain: 'shop.com' })), 500, 'domain failure asks Stripe to retry');
assert.equal(db.data.published, true, 'but the site is live'); assert.ok(!db.data.domainRegistered);
registerFails = false;
assert.equal(await send('checkout.session.completed', paid({ domain: 'shop.com' })), 200, 'and the retry finishes it');
assert.equal(db.data.domainConnected, true);

assert.equal(await send('customer.subscription.deleted', { id: 'sub_1', customer: 'cus_1', metadata: { slug: 'shop' } }), 200);
assert.equal(addons[0].status, 'canceled', 'add-on ends with the plan'); assert.equal(db.data.planActive, false);
globalThis.fetch = realFetch;
console.log('Payment webhook: all checks passed');
process.exit(0);
