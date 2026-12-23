import { supabaseAdmin } from '../supabase-admin.js';
import { validUnsubscribe } from '../email.js';

// The "Stop them" link in reminder emails. Opening it only shows a button, because email scanners
// open every link in a message.
const page = (title, body) => `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex"><title>${title} · BrightSite</title>
<body style="margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:#F4EDE6;color:#1C2832;font-family:'Avenir Next',Avenir,'Helvetica Neue',Arial,sans-serif"><main style="background:#fff;border-radius:20px;padding:34px 30px;margin:16px;max-width:380px;text-align:center"><h1 style="margin:0 0 10px;font-size:24px">${title}</h1>${body}</main>`;

export default async function unsubscribe(req, res) {
  const id = String(req.query.u || ''), token = String(req.query.t || '');
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  if (!/^[0-9a-f-]{36}$/.test(id) || !validUnsubscribe(id, token)) return res.status(400).send(page('That link didn’t work', '<p>Reply to the email instead and we’ll stop them for you.</p>'));
  if (req.method !== 'POST') return res.status(200).send(page('Stop reminders?', `<p>We won’t email you again about finishing your details.</p><form method="post" action="?u=${id}&amp;t=${token}"><button style="border:0;border-radius:999px;background:#3B82F6;color:#fff;font:inherit;font-weight:700;padding:13px 24px;cursor:pointer">Stop reminders</button></form>`));
  const supabase = supabaseAdmin();
  const { data } = await supabase.auth.admin.getUserById(id);
  if (data?.user) {
    const { error } = await supabase.auth.admin.updateUserById(id, { app_metadata: { ...(data.user.app_metadata || {}), followupsOff: true } });
    if (error) return res.status(500).send(page('Something went wrong', '<p>Please try again, or reply to the email.</p>'));
  }
  return res.status(200).send(page('Reminders stopped', '<p>You can still log in and finish your website any time.</p>'));
}
