// Annual plans keep the monthly booking/store add-on in its own Stripe subscription, linked by
// metadata.parent_subscription. Whatever happens to the plan has to happen to the add-on too,
// or a customer who cancelled would carry on paying for it.
const LIVE = ['active', 'trialing', 'past_due', 'unpaid'];

export async function linkedAddons(stripe, planSubscriptionId, customerId) {
  const customer = customerId || (await stripe.subscriptions.retrieve(planSubscriptionId)).customer;
  const { data } = await stripe.subscriptions.list({ customer, status: 'all', limit: 100 });
  return data.filter(s => s.metadata?.parent_subscription === planSubscriptionId && LIVE.includes(s.status));
}

// change: { now: true } ends them straight away, otherwise cancelAtPeriodEnd true/false.
export async function updateAddons(stripe, planSubscriptionId, change, customerId) {
  for (const addon of await linkedAddons(stripe, planSubscriptionId, customerId)) {
    if (change.now) await stripe.subscriptions.cancel(addon.id);
    else await stripe.subscriptions.update(addon.id, { cancel_at_period_end: !!change.cancelAtPeriodEnd });
  }
}
