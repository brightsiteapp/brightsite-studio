import Stripe from 'stripe';
import { supabaseAdmin } from './_lib/supabase-admin.js';
import { ensureRegistered, markBusinessLive, markDomainBought } from './_lib/activate.js';
import { runDomainRenewals } from './_lib/domain-renewals.js';
import { addonPrice } from './_lib/plans.js';
import { alertAdmin } from './_lib/email.js';
import { updateAddons } from './_lib/addon-subscriptions.js';
import { setSiteLive } from './_lib/activate.js';
import { notifyBusiness, notifyAdmins } from './_lib/push.js';

export default async function handler(req, res) {
  // GET is the nightly domain-renewals cron; POST is Stripe's checkout webhook
  if (req.method === 'GET') return runDomainRenewals(req, res);
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method not allowed' });

  const stripe = new Stripe(process.env.STRIPE_SECRET_KEY, { apiVersion: '2024-06-20' });
  const sig    = req.headers['stripe-signature'];
  const secret = process.env.STRIPE_WEBHOOK_DOMAIN_SECRET;

  let event;
  try {
    const rawBody = await new Promise((resolve, reject) => {
      let body = '';
      req.on('data', chunk => { body += chunk; });
      req.on('end', () => resolve(body));
      req.on('error', reject);
    });
    event = stripe.webhooks.constructEvent(rawBody, sig, secret);
  } catch (err) {
    console.error('Webhook signature verification failed:', err.message);
    // only when it claims to be from Stripe: means our webhook secret may be wrong
    if (sig) await alertAdmin('signature', 'A Stripe message was rejected', [err.message, 'If this keeps happening, the webhook secret on Vercel may not match Stripe.']);
    return res.status(400).json({ error: err.message });
  }

  // Subscription billing: warn on a failed payment, confirm when it recovers, and take the site
  // offline if the subscription ends (Stripe cancels it after its retries run out).
  if (['invoice.payment_failed', 'invoice.paid', 'customer.subscription.deleted'].includes(event.type)) {
    try { await handleBilling(event, stripe); }
    catch (err) { console.error('Billing event error:', err.message); await alertAdmin(event.id, 'A billing update failed', [`Stripe event ${event.type} (${event.id}) failed: ${err.message}`, 'Stripe will try again automatically.']); return res.status(500).json({ error: err.message }); }
    return res.status(200).json({ received: true });
  }

  if (event.type !== 'checkout.session.completed') return res.status(200).json({ received: true });

  const session = event.data.object;
  const isDomainOnly = session.metadata?.type === 'domain_registration';
  // Plan checkouts (with or without a domain) carry the site's slug; anything else isn't ours.
  const isPlan = !isDomainOnly && !!session.metadata?.slug && !!session.metadata?.plan;
  if (!isDomainOnly && !isPlan) return res.status(200).json({ received: true });

  const domain = session.metadata.domain;
  const slug   = session.metadata.slug;

  try {
    if (isDomainOnly) {
      if (domain) await ensureRegistered(domain);
      await markDomainBought(slug, domain);
      await notifyAdmins(`🌐 ${slug} bought a domain`, `${domain} (no plan yet).`, slug);
      await notifyBusiness(slug, { title: 'Domain bought ✓', body: `${domain} is yours. It connects when your website goes live.`, tab: 'account' });
      return res.status(200).json({ received: true, domain });
    }

    const supabase = supabaseAdmin();
    const { data: before, error: readError } = await supabase.from('businesses').select('data').eq('id', slug).single();
    if (readError) throw readError;
    // Stripe sends this again if a previous attempt failed part-way.
    const isRetry = before.data?.stripeSubscriptionId === session.subscription;

    // A problem with the domain must not keep a paid website offline: go live without it, then let Stripe retry.
    let domainError = '';
    if (domain) {
      try { await ensureRegistered(domain); }
      catch (err) { domainError = err.message; console.error(`Registering ${domain} failed:`, domainError); }
    }

    const publish = session.metadata?.publish_on_payment === 'true' && !(isRetry && before.data?.manuallyOffline);
    await markBusinessLive(slug, domain && !domainError ? domain : null, publish);

    // Annual plans: the £19/mo booking/store add-on is a separate monthly subscription.
    // The idempotency key stops a Stripe webhook retry from starting it twice.
    if (session.metadata?.addon_separate === 'true' && session.subscription) {
      const mainSub = await stripe.subscriptions.retrieve(session.subscription);
      await stripe.subscriptions.create({
        customer: session.customer,
        items: [{ price: addonPrice(session.metadata?.region === 'us' ? 'us' : 'gbp'), quantity: 1 }],
        default_payment_method: mainSub.default_payment_method || undefined,
        metadata: { slug, addon: 'monthly', parent_subscription: session.subscription },
      }, { idempotencyKey: `addon-${session.id}` });
    }
    // the nightly domain-renewals job needs to know which subscription (and plan) pays for this domain
    if (session.subscription && slug) {
      const { data: row } = await supabase.from('businesses').select('data').eq('id', slug).single();
      if (row) {
        const raw = { ...(row.data?.raw || {}), chosenPlan: session.metadata?.plan === 'pro' ? 'pro' : 'essential', chosenAnnual: session.metadata?.billing === 'annual' };
        const { error } = await supabase.from('businesses').update({ data: { ...row.data, raw, stripeSubscriptionId: session.subscription } }).eq('id', slug);
        if (error) throw error;
      }
    }

    if (!isRetry) await notifyAdmins(`💷 ${slug} paid`, `${session.metadata?.plan === 'pro' ? 'Pro' : 'Free'} plan, ${session.metadata?.billing || 'monthly'}${domain ? ' + ' + domain : ''}.`, slug);
    if (domainError) {
      if (!isRetry) await notifyAdmins(`⚠️ Domain problem: ${slug}`, `They paid for ${domain} but it could not be registered yet. Stripe will retry.`, slug);
      await alertAdmin(`domain-${slug}`, `Domain problem: ${slug}`, [`They paid for ${domain}, but it couldn’t be registered: ${domainError}`, 'Their website isn’t affected. Stripe will try again automatically.']);
      return res.status(500).json({ error: domainError });
    }
    console.log(`Checkout complete for slug: ${slug}${domain ? `, domain registered: ${domain}` : ''}`);
    return res.status(200).json({ received: true, domain });
  } catch (err) {
    console.error('Checkout processing error:', err.message);
    await alertAdmin(event.id, `Payment not processed: ${slug}`, [`${slug} paid, but setting them up failed: ${err.message}`, 'Stripe will try again automatically. Check their account if you get this again tomorrow.']);
    // A non-2xx response asks Stripe to retry. A paid domain must never be
    // silently abandoned because a downstream registration or publish failed.
    return res.status(500).json({ error: err.message });
  }
}

async function handleBilling(event, stripe) {
  const obj = event.data.object;
  const slug = event.type === 'customer.subscription.deleted'
    ? obj.metadata?.slug
    : (obj.subscription_details?.metadata?.slug || obj.lines?.data?.[0]?.metadata?.slug);
  if (!slug) return;
  const supabase = supabaseAdmin();
  const { data: row } = await supabase.from('businesses').select('data').eq('id', slug).single();
  if (!row) return;
  const data = row.data || {};

  if (event.type === 'invoice.payment_failed') {
    await notifyAdmins(`⚠️ Payment failed: ${slug}`, 'Stripe will retry. They’ve been asked to update their card.', slug);
    await supabase.from('businesses').update({ data: { ...data, paymentFailed: true } }).eq('id', slug);
    await notifyBusiness(slug, {
      title: 'Payment failed',
      body: 'We couldn’t take your BrightSite payment. Update your card to keep your website online.',
      message: 'Hi, just a heads up that your latest payment didn’t go through. Could you pop into the Account tab and check your card, so your website stays online? The payment will try again by itself after that.',
      tab: 'account',
    });
  } else if (event.type === 'invoice.paid') {
    if (!data.paymentFailed) return; // only after a failure, not every renewal
    await notifyAdmins(`✅ Payment recovered: ${slug}`, 'Their payment went through after failing.', slug);
    await supabase.from('businesses').update({ data: { ...data, paymentFailed: false } }).eq('id', slug);
    await notifyBusiness(slug, {
      title: 'Payment sorted ✓',
      body: 'Thanks! Your payment went through and your website stays online.',
      message: 'Thanks for sorting that. Your payment’s gone through and your website is staying online.',
      tab: 'account',
    });
  } else if (event.type === 'customer.subscription.deleted') {
    // An add-on subscription ending isn't the hosting plan; leave the site alone.
    if (obj.metadata?.addon) return;
    await updateAddons(stripe, obj.id, { now: true }, obj.customer);
    if (data.stripeSubscriptionId && data.stripeSubscriptionId !== obj.id) return;
    await notifyAdmins(`❌ Plan ended: ${slug}`, 'Their subscription ended and the website was taken offline.', slug);
    await setSiteLive(slug, false).catch(err => console.error('Taking site offline failed:', err.message));
    await supabase.from('businesses').update({ data: { ...data, published: false, planActive: false, paymentFailed: false } }).eq('id', slug);
    await notifyBusiness(slug, {
      title: 'Your website is offline',
      body: 'Your BrightSite plan has ended, so your website is now offline.',
      message: 'Hi, your plan has ended so your website is offline for now. If you’d like it back, just tap Make Live and choose a plan. Message me here if you need a hand.',
    });
  }
}

export const config = { api: { bodyParser: false } };
