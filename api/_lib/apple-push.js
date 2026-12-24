import http2 from 'node:http2';
import { createPrivateKey, sign } from 'node:crypto';

// Sends notifications straight to Apple for the iPhone app. Needs APNS_KEY (the contents of the
// AuthKey_XXXX.p8 file), APNS_KEY_ID and, if it ever changes, APNS_TEAM_ID. Without a key nothing is sent.
export const APPS = ['app.brightsite.mobile', 'app.brightsite.native']; // App Store id, then the test build's
const hosts = () => (process.env.APNS_HOSTS || 'https://api.push.apple.com,https://api.sandbox.push.apple.com').split(',');

let jwt = '', madeAt = 0;
function token() {
  if (jwt && Date.now() - madeAt < 40 * 60 * 1000) return jwt; // Apple wants it renewed every 20 to 60 minutes
  const body = process.env.APNS_KEY.replace(/\\n/g, '\n').replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const key = createPrivateKey({ key: Buffer.from(body, 'base64'), format: 'der', type: 'pkcs8' });
  const part = o => Buffer.from(JSON.stringify(o)).toString('base64url');
  const text = `${part({ alg: 'ES256', kid: process.env.APNS_KEY_ID.trim() })}.${part({ iss: (process.env.APNS_TEAM_ID || '4Z55M8K597').trim(), iat: Math.floor(Date.now() / 1000) })}`;
  jwt = `${text}.${sign('sha256', Buffer.from(text), { key, dsaEncoding: 'ieee-p1363' }).toString('base64url')}`;
  madeAt = Date.now();
  return jwt;
}

function post(host, device, payload) {
  return new Promise(resolve => {
    const client = http2.connect(host);
    const done = r => { clearTimeout(timer); client.destroy(); resolve(r); };
    const timer = setTimeout(() => done({ status: 0, reason: 'Timeout' }), 6000);
    client.on('error', err => done({ status: 0, reason: err.message }));
    const req = client.request({
      ':method': 'POST', ':path': `/3/device/${device.token}`, authorization: `bearer ${token()}`,
      'apns-topic': device.app, 'apns-push-type': 'alert', 'apns-priority': '10',
    });
    let status = 0, text = '';
    req.on('response', h => { status = h[':status']; });
    req.on('data', d => { text += d; });
    req.on('error', err => done({ status: 0, reason: err.message }));
    req.on('end', () => { let reason = ''; try { reason = JSON.parse(text).reason; } catch { /* empty on success */ } done({ status, reason }); });
    req.end(JSON.stringify(payload));
  });
}

// Returns the device tokens Apple says no longer exist, so the caller can forget them.
export async function sendApple(devices, { title, body, data }) {
  if (!devices.length || !process.env.APNS_KEY || !process.env.APNS_KEY_ID) return [];
  const payload = { aps: { alert: { title, body }, sound: 'default', badge: 1 }, ...data };
  const gone = await Promise.all(devices.map(async d => {
    let r;
    // Builds put on a phone from a Mac use Apple's test service; App Store builds use the main one.
    for (const host of hosts()) { r = await post(host, d, payload); if (r.reason !== 'BadDeviceToken') break; }
    if (r.status === 200) return null;
    if (r.reason === 'BadDeviceToken' || r.status === 410) return d.token;
    console.error('Apple push failed:', r.status, r.reason);
    return null;
  }));
  return gone.filter(Boolean);
}
