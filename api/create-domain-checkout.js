import Stripe from 'stripe';
import { quoteDomainIn, regionFromRequest } from './_lib/domain-pricing.js';
import { supabaseAdmin } from './_lib/supabase-admin.js';

const ALLOWED_ORIGINS = ['https://brightsite.app', 'https://us.brightsite.app', 'https://uk.brightsite.app'];
export default async function handler(req, res) {
  const origin = req.headers.origin || '';
  const allowOrigin = ALLOWED_ORIGINS.includes(origin) ? origin : ALLOWED_ORIGINS[0];
  res.setHeader('Access-Control-Allow-Origin', allowOrigin);
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  res.setHeader('Vary', 'Origin');

  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method not allowed' });

  const { domain, email, slug, return_url, ui_mode: uiMode } = req.body || {};
  if (!domain) return res.status(400).json({ error: 'Missing domain' });

  const clean = domain.toLowerCase().trim();

  if (slug) {
    const { data: row } = await supabaseAdmin().from('businesses').select('data').eq('id', slug).single();
    if (row?.data?.domainRegistered) return res.status(409).json({ error: `You already have ${row.data.customDomain || row.data.domain}.` });
  }

  const region = regionFromRequest(req);
  let priceInPence;
  try {
    priceInPence = (await quoteDomainIn(clean, region === 'us' ? 'USD' : 'GBP')).amountMinor;
  } catch (err) {
    return res.status(503).json({ error: err.message });
  }

  try {
    const stripe = new Stripe(process.env.STRIPE_SECRET_KEY, { apiVersion: '2024-06-20' });

    // only ever send people back to our own site
    const returnUrl = /^https:\/\/((www|uk|us)\.)?brightsite\.app\//.test(String(return_url || '')) ? return_url
      : `https://brightsite.app/checkout?success=1&domain_only=1&domain=${encodeURIComponent(clean)}&slug=${encodeURIComponent(slug || '')}`;

    const hosted = uiMode === 'hosted';
    const session = await stripe.checkout.sessions.create({
      ...(hosted
        ? { success_url: `https://brightsite.app/account/dashboard?slug=${encodeURIComponent(slug || '')}&domain=bought`, cancel_url: `https://brightsite.app/account/dashboard?slug=${encodeURIComponent(slug || '')}` }
        : { ui_mode: 'embedded', return_url: returnUrl }),
      mode: 'payment',
      line_items: [{
        price_data: {
          currency: region === 'us' ? 'usd' : 'gbp',
          product_data: {
            name: `Domain: ${clean}`,
            description: `1-year registration for ${clean}`,
          },
          unit_amount: priceInPence,
        },
        quantity: 1,
      }],
      customer_email: email || undefined,
      metadata: {
        type: 'domain_registration',
        domain: clean,
        slug: slug || '',
        region,
      },
      payment_intent_data: {
        metadata: { type: 'domain_registration', domain: clean, slug: slug || '' },
      },
    });

    res.status(200).json(hosted ? { url: session.url, priceInPence } : { clientSecret: session.client_secret, priceInPence });
  } catch (err) {
    console.error('Stripe domain checkout error:', err.message);
    res.status(500).json({ error: err.message });
  }
}
