import { supabaseAdmin } from './supabase-admin.js';
import { sendApple, APPS } from './apple-push.js';

// iPhones are kept on the person's login as app_metadata.phones ([{ token, app }]), which only the
// server can change. The old app's Expo tokens (data.pushToken / user_metadata.pushTokens) still work too.
const ADMIN_EMAILS = (process.env.ADMIN_EMAILS || 'brightsiteapp@gmail.com,admin@brightsite.app')
  .split(',').map(e => e.trim().toLowerCase()).filter(Boolean);
const phonesOf = user => user?.app_metadata?.phones || [];

async function expo(tokens, { title, body, data }) {
  if (!tokens.length) return;
  await fetch('https://exp.host/--/api/v2/push/send', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify(tokens.map(to => ({ to, title, body, sound: 'default', data }))),
  }).catch(err => console.error('Push failed:', err.message));
}

const setMeta = (supabase, id, app_metadata) => supabase.auth.admin.updateUserById(id, { app_metadata });

async function toPhones(supabase, users, note) {
  await Promise.all(users.map(async user => {
    const gone = await sendApple(phonesOf(user), note);
    if (gone.length) await setMeta(supabase, user.id, { phones: phonesOf(user).filter(p => !gone.includes(p.token)) });
  }));
}

async function allUsers(supabase) {
  const out = [];
  for (let page = 1; page <= 50; page++) {
    const { data, error } = await supabase.auth.admin.listUsers({ page, perPage: 200 });
    if (error || !data?.users?.length) break;
    out.push(...data.users);
    if (data.users.length < 200) break;
  }
  return out;
}

// Tells the customer's phone and, when `message` is given, also posts it in their BrightSite chat so
// it's on the web dashboard too. `tab` is what opens when they tap it. Never throws.
export async function notifyBusiness(slug, { title, body, message, tab }) {
  if (!slug) return;
  try {
    const supabase = supabaseAdmin();
    const { data: row } = await supabase.from('businesses').select('user_id,data').eq('id', slug).maybeSingle();
    const note = { title, body, data: { slug, tab: tab || (message ? 'messages' : 'website') } };
    const jobs = [expo([row?.data?.pushToken].filter(Boolean), note)];
    if (row?.user_id) jobs.push(supabase.auth.admin.getUserById(row.user_id).then(({ data }) => data?.user && toPhones(supabase, [data.user], note)));
    if (message) {
      jobs.push(supabase.from('messages').insert({ business_id: slug, sender: 'admin', body: message })
        .then(({ error }) => { if (error) console.error('Message insert failed:', error.message); }));
    }
    for (const r of await Promise.allSettled(jobs)) if (r.status === 'rejected') console.error('Push failed:', r.reason?.message);
  } catch (err) { console.error('Push failed:', err.message); }
}

// Tells BrightSite admins' phones. Tapping it opens that customer. Never throws.
export async function notifyAdmins(title, body, slug, tab = 'website') {
  try {
    const supabase = supabaseAdmin();
    const admins = (await allUsers(supabase)).filter(u => ADMIN_EMAILS.includes(String(u.email || '').toLowerCase()));
    const note = { title, body, data: { adminSlug: slug || '', tab } };
    await Promise.all([
      expo([...new Set(admins.flatMap(u => u.user_metadata?.pushTokens || []))], note),
      toPhones(supabase, admins, note),
    ]);
  } catch (err) { console.error('Admin push failed:', err.message); }
}

// Someone signed in on an iPhone. A phone belongs to one login at a time, so it's taken off any other.
export async function registerPhone(user, token, app) {
  if (!/^[0-9a-f]{32,200}$/i.test(token) || !APPS.includes(app)) return { error: 'Invalid phone' };
  const supabase = supabaseAdmin();
  const mine = phonesOf(user);
  if (mine[0]?.token === token && mine[0]?.app === app) return { ok: true };
  const others = (await allUsers(supabase)).filter(u => u.id !== user.id && phonesOf(u).some(p => p.token === token));
  await Promise.all(others.map(u => setMeta(supabase, u.id, { phones: phonesOf(u).filter(p => p.token !== token) })));
  const { error } = await setMeta(supabase, user.id, { phones: [{ token, app }, ...mine.filter(p => p.token !== token)].slice(0, 5) });
  return error ? { error: error.message } : { ok: true };
}

export async function forgetPhone(user, token) {
  const mine = phonesOf(user);
  if (!mine.some(p => p.token === token)) return { ok: true };
  const { error } = await setMeta(supabaseAdmin(), user.id, { phones: mine.filter(p => p.token !== token) });
  return error ? { error: error.message } : { ok: true };
}

// Typing saves every second or so, so an edit alert goes out once and then stays quiet for a while.
// Remembered on the customer's login rather than their record, which they may be saving at that moment.
export async function firstInAWhile(userId, kind, minutes = 30) {
  if (!userId) return false;
  const supabase = supabaseAdmin();
  const { data } = await supabase.auth.admin.getUserById(userId).catch(() => ({}));
  if (!data?.user) return false;
  const alerts = data.user.app_metadata?.alerts || {};
  if (Date.now() - (alerts[kind] || 0) < minutes * 60000) return false;
  const { error } = await setMeta(supabase, userId, { alerts: { ...alerts, [kind]: Date.now() } });
  return !error;
}
