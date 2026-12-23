import { sendEmail, unsubscribeUrl, DASHBOARD } from './email.js';

// Nightly: a nudge 1 day after signing up, and one more at 4 days, to people who haven't sent their
// details. Nobody who joined before this was switched on is emailed. What was sent is kept on their
// login (app_metadata), which customers can't edit.
const START = Date.parse('2026-12-24T00:00:00Z');
const DAY = 864e5;
const ADMINS = ['brightsiteapp@gmail.com', 'admin@brightsite.app'];

const EMAILS = [
  { after: 1, subject: 'Your free website: we just need your details', heading: 'Ready when you are', paragraphs: [
    'You signed up for a free website but haven’t sent us your details yet.',
    'The quickest way is to paste a link to your Google listing, Facebook page or current website, and we’ll take it from there. You can also fill it in yourself and skip anything you don’t have yet.',
  ], button: { label: 'Finish my details', url: DASHBOARD } },
  { after: 4, subject: 'Want a hand with your website?', heading: 'Want a hand?', paragraphs: [
    'If you’ve been busy or got stuck, just reply with your business name and a link to your Google or Facebook page. We’ll do the rest.',
    'This is the last reminder we’ll send.',
  ], button: { label: 'Finish my details', url: DASHBOARD } },
];

export function hasSentDetails(data = {}) {
  const raw = data.raw || {};
  return !!(raw.sentToDesigner || raw.draft === false || data.demoUrl || data.previewUrl || data.liveUrl || data.published || data.planActive);
}

// Which email is due, or null.
export function dueFollowup(user, businesses, now = Date.now()) {
  const created = Date.parse(user.created_at);
  if (!user.email || ADMINS.includes(user.email.toLowerCase()) || !(created >= START)) return null;
  const meta = user.app_metadata || {};
  if (meta.followupsOff || businesses.some(b => hasSentDetails(b.data))) return null;
  const sent = meta.followupsSent || 0, next = EMAILS[sent], age = (now - created) / DAY;
  if (!next || age < next.after || age > 14) return null;
  if (sent && now - Date.parse(meta.followupAt) < 2 * DAY) return null;
  return { ...next, number: sent + 1 };
}

export async function runFollowups(supabase, dry) {
  const users = [];
  for (let page = 1; page < 50; page++) {
    const { data, error } = await supabase.auth.admin.listUsers({ page, perPage: 200 });
    if (error) throw error;
    users.push(...data.users);
    if (data.users.length < 200) break;
  }
  const { data: rows, error } = await supabase.from('businesses').select('user_id,data');
  if (error) throw error;
  const report = [];
  for (const user of users) {
    const due = dueFollowup(user, rows.filter(r => r.user_id === user.id));
    if (!due) continue;
    report.push(`follow-up ${due.number}`);
    if (dry) continue;
    const { number, after, ...content } = due;
    const unsubscribe = unsubscribeUrl(user.id);
    const ok = await sendEmail({ ...content, to: user.email, key: `followup-${user.id}-${number}`, unsubscribe, headers: { 'List-Unsubscribe': `<${unsubscribe}>` } });
    if (ok) await supabase.auth.admin.updateUserById(user.id, { app_metadata: { ...(user.app_metadata || {}), followupsSent: number, followupAt: new Date().toISOString() } });
  }
  return report;
}
