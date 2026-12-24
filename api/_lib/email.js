import crypto from 'node:crypto';

// Customer and admin emails, sent by notify-lead-worker (it holds the Resend key for brightsite.app).
// Never throws: an email problem must not break a payment or an upload. Returns true when accepted.
const SEND_URL = 'https://brightsite-notify-lead.notify-lead-worker.workers.dev/send-email';
const ALERT_TO = 'brightsiteapp@gmail.com';
export const DASHBOARD = 'https://brightsite.app/account/dashboard';

const esc = v => String(v ?? '').replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

export function renderEmail({ heading, paragraphs, button, unsubscribe }) {
  const p = paragraphs.map(t => `<p style="margin:0 0 16px;font-size:16px;line-height:1.55;color:#3b4650">${esc(t)}</p>`).join('');
  const b = button ? `<p style="margin:26px 0 8px"><a href="${esc(button.url)}" style="display:inline-block;background:#3B82F6;color:#ffffff;text-decoration:none;font-weight:700;font-size:16px;padding:14px 26px;border-radius:999px">${esc(button.label)}</a></p>` : '';
  const u = unsubscribe ? `<br>Don’t want these reminders? <a href="${esc(unsubscribe)}" style="color:#757b80">Stop them</a>.` : '';
  return `<!doctype html><html><body style="margin:0;background:#F4EDE6;font-family:'Avenir Next',Avenir,'Helvetica Neue',Arial,sans-serif">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:32px 16px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px">
<tr><td style="padding:0 4px 18px;font-size:22px;font-weight:800;color:#1C2832">BrightSite</td></tr>
<tr><td style="background:#ffffff;border-radius:20px;padding:30px 28px"><h1 style="margin:0 0 16px;font-size:24px;line-height:1.25;color:#1C2832">${esc(heading)}</h1>${p}${b}</td></tr>
<tr><td style="padding:18px 4px;font-size:13px;line-height:1.6;color:#757b80">Just reply to this email if you need anything. It comes straight to Tom.${u}</td></tr>
</table></td></tr></table></body></html>`;
}

// Signing key, worked out from a secret this server already has. Only the public half is ever shared.
function signingKey() {
  const seed = crypto.createHmac('sha256', process.env.SUPABASE_SERVICE_ROLE_KEY).update('brightsite-email-signing').digest();
  return crypto.createPrivateKey({ key: Buffer.concat([Buffer.from('302e020100300506032b657004220420', 'hex'), seed]), format: 'der', type: 'pkcs8' });
}
export function emailPublicKey(req, res) {
  const der = crypto.createPublicKey(signingKey()).export({ format: 'der', type: 'spki' });
  res.status(200).json({ key: der.subarray(-32).toString('base64') });
}

export async function sendEmail({ to, subject, key, headers, ...content }) {
  if (!process.env.SUPABASE_SERVICE_ROLE_KEY || !to) return false;
  const lines = [content.heading, ...content.paragraphs, content.button && `${content.button.label}: ${content.button.url}`,
    'Just reply to this email if you need anything.', content.unsubscribe && `Stop these reminders: ${content.unsubscribe}`];
  try {
    const body = JSON.stringify({ to, subject, html: renderEmail(content), text: lines.filter(Boolean).join('\n\n'), key, headers });
    const t = Math.floor(Date.now() / 1000);
    const ed = crypto.sign(null, Buffer.from(`${t}.${body}`), signingKey()).toString('base64');
    const res = await fetch(SEND_URL, { method: 'POST', headers: { 'Content-Type': 'application/json', 'X-BrightSite-Signature': `t=${t},ed=${ed}` }, body });
    if (!res.ok) console.error('Email failed:', res.status, (await res.text()).slice(0, 200));
    return res.ok;
  } catch (err) { console.error('Email failed:', err.message); return false; }
}

// Emails whoever owns the business, at the address they log in with.
export async function emailCustomer(supabase, userId, content) {
  if (!userId) return false;
  try {
    const { data } = await supabase.auth.admin.getUserById(userId);
    return await sendEmail({ to: data?.user?.email, ...content });
  } catch (err) { console.error('Email failed:', err.message); return false; }
}

export const CUSTOMER_EMAILS = {
  preview: name => ({ subject: 'Your website preview is ready', heading: 'Your preview is ready to look at',
    paragraphs: [`I’ve finished the preview${name ? ` for ${name}` : ' of your website'}. Have a look and tell me if you’d like anything changed.`, 'When you’re happy with it, you can put it live from your dashboard.'], button: { label: 'See my preview', url: DASHBOARD } }),
  updated: name => ({ subject: 'Your website preview has been updated', heading: 'Your preview has been updated',
    paragraphs: [`I’ve made changes to the preview${name ? ` for ${name}` : ' of your website'}. Take another look when you get a minute.`], button: { label: 'See the changes', url: DASHBOARD } }),
  live: (name, url) => ({ subject: 'Your website is live', heading: `${name || 'Your website'} is live`,
    paragraphs: ['Your website is online and ready to share. Send it to your customers and add it to your Google and social pages.'], button: { label: 'See my website', url: /^https:\/\//.test(url || '') ? url : DASHBOARD } }),
};

// One email per conversation every 10 minutes, so a burst of messages doesn't become a burst of emails.
const burst = () => Math.floor(Date.now() / 6e5);
const ADMIN_URL = 'https://brightsite.app/account/admin';

export async function emailCustomerReply(supabase, slug, userId, text) {
  return emailCustomer(supabase, userId, { key: `reply-${slug}-${burst()}`, subject: 'New message from Tom at BrightSite', heading: 'Tom sent you a message',
    paragraphs: [text || 'Open your dashboard to read it.'], button: { label: 'Read and reply', url: DASHBOARD } });
}
export async function emailAdminMessage(slug, name, text) {
  return sendEmail({ to: ALERT_TO, key: `message-${slug}-${burst()}`, subject: `💬 ${name} sent you a message`, heading: `${name} sent you a message`,
    paragraphs: [text || 'Open admin to read it.', 'Reply from admin, not from this email, so they get it.'], button: { label: 'Open admin', url: ADMIN_URL } });
}
export async function emailAdminInfoSent(slug, name, person, email) {
  return sendEmail({ to: ALERT_TO, key: `info-${slug}-${new Date().toISOString().slice(0, 10)}`, subject: `🆕 ${name} sent their info`, heading: `${name} is ready to build`,
    paragraphs: [`${person || 'They'} sent everything over, so you can start on their website.`, `Email: ${email}`], button: { label: 'Open admin', url: ADMIN_URL } });
}

// Tells Tom when something behind the scenes has gone wrong. One email per problem per day.
export async function alertAdmin(key, title, detail) {
  return sendEmail({ to: ALERT_TO, key: `alert-${key}-${new Date().toISOString().slice(0, 10)}`.slice(0, 250), subject: `⚠️ ${title}`, heading: title, paragraphs: [].concat(detail) });
}

const sign = id => crypto.createHmac('sha256', process.env.CRON_SECRET || '').update('unsubscribe:' + id).digest('hex').slice(0, 32);
export const unsubscribeUrl = id => `https://api.brightsite.app/api/unsubscribe?u=${id}&t=${sign(id)}`;
export function validUnsubscribe(id, token) {
  const a = Buffer.from(sign(id)), b = Buffer.from(String(token || ''));
  return !!process.env.CRON_SECRET && a.length === b.length && crypto.timingSafeEqual(a, b);
}
