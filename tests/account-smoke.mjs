// Dashboard, login and checkout in a real browser with every server faked. Nothing real is contacted.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright';

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.svg': 'image/svg+xml' };
const jwt = (secs) => 'h.' + Buffer.from(JSON.stringify({ exp: Math.floor(Date.now() / 1000) + secs })).toString('base64') + '.s';
const cors = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const browser = await chromium.launch();

async function open(url, { session, api = () => null, country = 'GB', viewport, touch } = {}) {
  const context = await browser.newContext({ viewport: viewport || { width: 1280, height: 800 }, hasTouch: !!touch });
  const page = await context.newPage();
  const calls = [], errors = [];
  page.on('pageerror', e => errors.push(e.message));
  if (session) await context.addInitScript(s => { if (!sessionStorage.seeded) { sessionStorage.seeded = 1; localStorage.setItem('bs_session', JSON.stringify(s)); } }, session);
  await context.route('**/*', async route => {
    const req = route.request(), u = new URL(req.url());
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: cors });
    if (u.host === 'brightsite.app') {
      if (u.pathname === '/cdn-cgi/trace') return route.fulfill({ body: `loc=${country}\n` });
      let f = path.join(root, u.pathname); if (!path.extname(f)) f += '.html';
      return fs.existsSync(f) ? route.fulfill({ body: fs.readFileSync(f), contentType: types[path.extname(f)] || 'application/octet-stream' }) : route.fulfill({ status: 404 });
    }
    const call = { method: req.method(), url: req.url(), body: req.postData() || '', auth: req.headers().authorization || '' };
    calls.push(call);
    const r = api(call) || { json: [] };
    if (r.abort) return route.abort();
    if (r.html) return route.fulfill({ contentType: 'text/html', body: r.html });
    return route.fulfill({ status: r.status || 200, headers: cors, contentType: 'application/json', body: JSON.stringify(r.json ?? []) });
  });
  await page.goto('https://brightsite.app' + url);
  return { page, calls, errors, context };
}
const user = { access_token: jwt(3600), refresh_token: 'r', user_id: 'u1', email: 'a@shop.com' };
const row = (data = {}) => ({ id: 'shop', name: 'Shop', user_id: 'u1', data: { demoUrl: 'https://demo.test', raw: { name: 'Shop', sentToDesigner: true, draft: false }, ...data } });
const isLoad = c => c.method === 'GET' && c.url.includes('/rest/v1/businesses');

// A real finger drag, through the browser's own touch input.
async function swipe(page, selector, dx, dy) {
  const b = await page.locator(selector).first().boundingBox(), x = b.x + b.width / 2 - dx / 2, y = b.y + Math.min(b.height / 2, 300) - (dy < 0 ? dy / 2 : 0);
  const cdp = await page.context().newCDPSession(page), send = (type, i) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' ? [] : [{ x: x + dx * i / 6, y: y + dy * i / 6 }] });
  await send('touchStart', 0); for (let i = 1; i <= 6; i++) { await send('touchMove', i); await page.waitForTimeout(16); } await send('touchEnd', 6); await cdp.detach();
}

const tests = {
  async 'normal dashboard loads without errors, desktop and phone'() {
    for (const viewport of [{ width: 1280, height: 800 }, { width: 390, height: 844 }]) {
      const t = await open('/account/dashboard', { session: user, viewport, api: c => isLoad(c) ? { json: [row()] } : null });
      await t.page.waitForFunction(() => document.getElementById('loadingScreen').hidden);
      assert.deepEqual(t.errors, []);
      assert.equal(await t.page.locator('#paymentNotice').count(), 0);
      assert.match(await t.page.locator('#msgsWelcomeBubble').textContent(), /website is ready to look at/);
      assert.ok(await t.page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1), 'no sideways scroll');
      await t.context.close();
    }
  },
  async 'back from paying: waits, then confirms, and cannot pay twice'() {
    let paid = false;
    const t = await open('/account/dashboard?slug=shop&payment=success', { session: user, api: c => isLoad(c) ? { json: [row(paid ? { planActive: true, published: true, liveUrl: 'https://demo.test' } : {})] } : c.url.includes('/status/') ? { json: { live: paid, hasSite: true, url: 'https://demo.test' } } : null });
    await t.page.getByText('Payment received. Setting things up').waitFor();
    assert.ok(await t.page.locator('#deskMakeLive').isDisabled(), 'Make Live is off while waiting');
    assert.ok(!t.page.url().includes('payment='));
    if (process.env.SHOT) await t.page.screenshot({ path: process.env.SHOT + '/paying.png' });
    paid = true;
    await t.page.getByText('Your website is live!').waitFor({ timeout: 8000 });
    assert.equal(await t.page.locator('#deskMakeLive').textContent(), 'Take Offline');
    assert.deepEqual(t.errors, []);
  },
  async 'a failed load never creates a second website'() {
    const t = await open('/account/dashboard', { session: user, api: c => isLoad(c) ? { status: 503, json: { message: 'down' } } : null });
    await t.page.getByRole('button', { name: 'Try again' }).waitFor();
    assert.ok(!t.calls.some(c => c.url.includes('upsert_business')));
    if (process.env.SHOT) await t.page.screenshot({ path: process.env.SHOT + '/loaderror.png' });
  },
  async 'an expired login goes to the login page'() {
    const t = await open('/account/dashboard', { session: { ...user, access_token: jwt(-60) }, api: c => c.url.includes('grant_type=refresh_token') ? { status: 400, json: { error: 'invalid' } } : isLoad(c) ? { status: 401, json: {} } : null });
    await t.page.waitForURL(/login/);
    assert.ok(!t.calls.some(c => c.url.includes('upsert_business')));
  },
  async 'messages still send after the login token has run out'() {
    const fresh = jwt(3600), old = jwt(-60);
    const t = await open('/account/dashboard', { session: { ...user, access_token: old }, api: c => {
      if (c.url.includes('grant_type=refresh_token')) return { json: { access_token: fresh, refresh_token: 'r2', user: { id: 'u1', email: user.email } } };
      if (c.auth !== 'Bearer ' + fresh && c.url.includes('/rest/v1/')) return { status: 401, json: {} };
      return isLoad(c) ? { json: [row()] } : null;
    } });
    await t.page.locator('#msgsInput').fill('Hello Tom');
    await t.page.locator('#msgsSend').click();
    await t.page.waitForFunction(() => document.getElementById('msgsInput').value === '');
    assert.ok(t.calls.some(c => c.method === 'POST' && c.url.includes('/messages') && c.auth === 'Bearer ' + fresh && c.body.includes('Hello Tom')));
  },
  async 'sign-up accepts real addresses and still catches typos'() {
    const t = await open('/account/login?signup=1', { api: c => c.url.includes('dns-query') ? { json: { Status: 0, Answer: [{ type: 15 }] } } : c.url.includes('/signup') ? { status: 400, json: { msg: 'reached signup' } } : null });
    const attempt = async email => {
      await t.page.locator('input[type=email]:visible').first().fill(email);
      await t.page.locator('input[type=password]:visible, input[type=text][autocomplete*=password]:visible').first().fill('password123');
      await t.page.locator('button[type=submit]:visible').first().click();
      await t.page.waitForTimeout(250);
      return t.page.locator('body').innerText();
    };
    for (const ok of ['a@msn.com', 'a@mail.com', 'a@abc.com', 'a@mac.com']) assert.match(await attempt(ok), /reached signup/, ok);
    assert.match(await attempt('a@gmial.com'), /Did you mean a@gmail\.com/);
    assert.match(await attempt('a@gmial.com'), /reached signup/, 'second press goes through');
  },
  async 'BrightBuilder photos can be skipped with Next'() {
    for (const viewport of [{ width: 1280, height: 800 }, { width: 390, height: 844 }]) {
      const done = { business: true, details: true, hours: true, prices: true };
      const t = await open('/account/dashboard', { session: user, viewport, api: c => isLoad(c) ? { json: [row({ demoUrl: '', raw: { name: 'Shop', buildChoice: 'manual', sectionDoneClicked: done } })] } : null });
      const panel = t.page.locator('[data-section-panel="media"]');
      await panel.getByText('No photos yet? Just press Next and add them later.').waitFor();
      if (process.env.SHOT) { await t.page.waitForTimeout(500); await t.page.screenshot({ path: `${process.env.SHOT}/photos-${viewport.width}.png` }); }
      await panel.getByRole('button', { name: 'Next' }).click();
      await t.page.locator('[data-section-panel="extras"]').getByText('Step 6 of 7').waitFor();
      assert.deepEqual(t.errors, []);
      await t.context.close();
    }
  },
  async 'BrightBuilder: bottom Next on phones, progress moves, login email carries over'() {
    for (const viewport of [{ width: 390, height: 844 }, { width: 360, height: 640 }, { width: 1280, height: 800 }]) {
      const phone = viewport.width < 800;
      const t = await open('/account/dashboard', { session: user, viewport, api: c => isLoad(c) ? { json: [row({ demoUrl: '', raw: { name: 'Shop' } })] } : c.url.includes('upsert_business') ? { json: {} } : null });
      await t.page.locator('#pathChooseManual').click();
      for (let i = 1; i <= 7; i++) {
        const step = t.page.locator('.builder-section:not([hidden])');
        await step.getByText(`Step ${i} of 7`).waitFor();
        await t.page.waitForTimeout(700); // slide and bar have settled
        const fill = await step.locator('.guided-progress span').evaluate(e => e.getBoundingClientRect().width / e.parentNode.getBoundingClientRect().width);
        assert.ok(Math.abs(fill - i / 7) < 0.02, `bar at step ${i}: ${fill}`);
        if (i === 2) assert.equal(await t.page.locator('#fEmail2').inputValue(), 'a@shop.com');
        const btn = step.getByRole('button', { name: i < 7 ? 'Next' : 'Send to designer', exact: true });
        assert.equal(await btn.count(), 1, 'one main button per step');
        const box = await btn.boundingBox();
        assert.ok(box.y >= 0 && box.y + box.height <= viewport.height, 'button is on screen');
        if (phone) assert.ok(box.y > viewport.height / 2, 'button is in the bottom half');
        assert.ok(await t.page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1));
        if (process.env.SHOT) await t.page.screenshot({ path: `${process.env.SHOT}/b${viewport.width}-${i}.png` });
        if (i < 7) await btn.click();
      }
      assert.deepEqual(t.errors, []);
      await t.context.close();
    }
  },
  async 'website strength counts real info, not clicks'() {
    for (const viewport of [{ width: 390, height: 844 }, { width: 1280, height: 800 }]) {
      const phone = viewport.width < 800;
      const t = await open('/account/dashboard', { session: user, viewport, api: c => isLoad(c) ? { json: [row({ demoUrl: '', raw: { name: 'Shop' } })] } : c.url.includes('upsert_business') ? { json: {} } : null });
      await t.page.locator('#pathChooseManual').click();
      const step = t.page.locator('.builder-section:not([hidden])');
      const pct = async () => parseInt((await (phone ? step.locator('.strength-chip') : t.page.locator('#strengthPct')).innerText()).replace(/\D/g, ''), 10);
      assert.equal(await pct(), 5, 'just a name');
      await t.page.locator('#typeChips .bs-chip').first().click();
      assert.equal(await pct(), 10);
      const wide = await t.page.locator('#typeChips .bs-chip').evaluateAll(l => l.filter(e => e.offsetWidth > 190).length);
      assert.equal(wide, 0, 'no stretched pills');
      if (!phone) assert.equal(await t.page.locator('#deskMakeLive').isVisible(), false);
      if (process.env.SHOT) await t.page.screenshot({ path: `${process.env.SHOT}/s${viewport.width}-1.png` });
      await step.getByRole('button', { name: 'Next', exact: true }).click();
      assert.equal(await pct(), 15, 'email carried over');
      await t.page.locator('#fPhone').fill('07700 900123');
      assert.equal(await pct(), 25);
      await t.page.locator('#fPhone').fill('');
      assert.equal(await pct(), 15, 'goes back down');
      await step.getByRole('button', { name: 'Next', exact: true }).click();
      await step.getByRole('button', { name: 'Next', exact: true }).click();
      assert.equal(await pct(), 20, 'hours checked');
      await step.getByRole('button', { name: 'Next', exact: true }).click();
      assert.equal(await pct(), 20, 'skipping services adds nothing');
      assert.deepEqual(t.errors, []);
      await t.context.close();
    }
    const items = await open('/account/dashboard', { session: user, viewport: { width: 390, height: 844 }, api: c => isLoad(c) ? { json: [row({ demoUrl: '', raw: { name: 'Shop', draft: true, buildChoice: 'x', email: 'a@shop.com' } })] } : null });
    await items.page.waitForTimeout(800);
    const dash = fs.readFileSync(path.join(root, 'account/dashboard.html'), 'utf8');
    assert.equal([...dash.matchAll(/\{ pts: (\d+),/g)].reduce((n, m) => n + +m[1], 0), 100, 'points add up to 100');
    await items.page.locator('#strengthCard').waitFor(); // unfinished customers land on the list
    assert.equal(await items.page.locator('#editorDone').isVisible(), false, 'nothing to close until the info is sent');
    await items.page.locator('#mobileMessagesTab').click();
    await items.page.locator('#mobileWebsiteTab').click(); await items.page.locator('#mobileWebsiteTab').click();
    assert.ok(await items.page.locator('#strengthCard').isVisible(), 'the Website tab always comes back to the list');
    if (process.env.SHOT) { await items.page.waitForTimeout(700); await items.page.screenshot({ path: `${process.env.SHOT}/slist.png` }); }
    const sent = await open('/account/dashboard', { session: user, viewport: { width: 390, height: 844 }, api: c => isLoad(c) ? { json: [row({ demoUrl: 'https://example.com', raw: { name: 'Shop', draft: false, sentToDesigner: true, buildChoice: 'manual' } })] } : null });
    await sent.page.locator('#mobileWebsiteTab').click(); await sent.page.locator('#wahEdit').click();
    await sent.page.getByRole('button', { name: 'Close', exact: true }).click();
    assert.equal(await sent.page.locator('#strengthCard').isVisible(), false, 'Close goes back to the preview');
    await sent.context.close();
    await items.page.locator('#strengthCard').click();
    await items.page.locator('[data-section-panel="prices"]').waitFor();
    await items.context.close();
  },
  async 'the app opens the Account tab, where a plan can be chosen'() {
    const bad = await open('/account/callback.html#open=account&login=' + encodeURIComponent('https://evil.example/x'));
    await bad.page.getByText('That link isn’t valid.').waitFor();
    await bad.context.close();
    for (const width of [390, 1280]) {
      const t = await open('/account/login.html', { session: user, viewport: { width, height: 844 }, api: c => isLoad(c) ? { json: [row()] } : null });
      const link = 'https://vlisyfshmxdsjuybirxe.supabase.co/auth/v1/verify?token=abc&type=magiclink';
      await t.context.route(link, r => r.fulfill({ contentType: 'text/html', body: "<script>location.replace('https://brightsite.app/account/dashboard')</script>" }));
      await t.page.goto('https://brightsite.app/account/callback.html?a#open=account&login=' + encodeURIComponent(link));
      await t.page.waitForFunction(() => document.getElementById('loadingScreen')?.hidden);
      await t.page.waitForTimeout(900);
      assert.ok(await t.page.locator('#acctPlanTitle').isVisible(), 'lands on Account');
      if (process.env.SHOT) await t.page.screenshot({ path: `${process.env.SHOT}/acct${width}.png` });
      await t.page.getByRole('button', { name: 'Choose a plan', exact: true }).click();
      await t.page.locator('#bsSheetSave').waitFor();
      if (process.env.SHOT) { await t.page.waitForTimeout(400); await t.page.screenshot({ path: `${process.env.SHOT}/plan${width}.png` }); }
      assert.deepEqual(t.errors, []);
      await t.context.close();
    }
  },
  async 'on phones the builder choice is a page in the Website tab'() {
    const t = await open('/account/dashboard', { session: user, viewport: { width: 390, height: 844 }, api: c => isLoad(c) ? { json: [row({ demoUrl: '', raw: { name: 'Shop' } })] } : c.url.includes('upsert_business') ? { json: {} } : null });
    const veil = t.page.locator('#websitePanel > #pathChoiceVeil');
    await veil.waitFor();
    assert.equal(await t.page.locator('#mobileWebsiteTab').getAttribute('aria-selected'), 'true');
    assert.equal(await veil.evaluate(e => getComputedStyle(e).position), 'static');
    if (process.env.SHOT) { await t.page.waitForTimeout(500); await t.page.screenshot({ path: `${process.env.SHOT}/pick.png` }); }
    await t.page.locator('#mobileMessagesTab').click(); // the other tabs still work
    assert.equal(await veil.isVisible(), false);
    await t.page.locator('#mobileWebsiteTab').click();
    await t.page.locator('#pathChooseAuto').click();
    await t.page.locator('#pathFullName').waitFor();
    if (process.env.SHOT) await t.page.screenshot({ path: `${process.env.SHOT}/auto.png` });
    await t.page.locator('#pathAutoBack').click();
    await t.page.locator('#pathChooseManual').click();
    await t.page.getByText('Step 1 of 7').first().waitFor();
    assert.deepEqual(t.errors, []);
    await t.context.close();
  },
  async 'pop-ups keep what was typed when closed by accident, and Cancel throws it away'() {
    for (const viewport of [{ width: 390, height: 844 }, { width: 1280, height: 800 }]) {
      const phone = viewport.width < 800, raw = { name: 'Shop', draft: true, buildChoice: 'x', serviceGroups: [{ name: 'Cuts', items: [['Trim', '£10', '']] }] };
      const t = await open('/account/dashboard', { session: user, viewport, touch: phone, api: c => isLoad(c) ? { json: [row({ demoUrl: '', raw })] } : null });
      const p = t.page, sheet = p.locator('#bsSheet'), boxes = p.locator('#bsSheetBody input'), list = p.locator('#svcGroups');
      const away = async () => { if (phone) await swipe(p, '#bsSheet .bs-sheet-head', 0, 260); else await p.mouse.click(5, 5); await sheet.waitFor({ state: 'hidden' }); };
      await p.locator('.sec-btn[data-section="prices"]').click();
      await list.getByText('Cuts').click();
      await boxes.nth(4).fill('Colour'); await boxes.nth(6).fill('£40'); await p.getByRole('button', { name: 'Add more' }).click(); await boxes.nth(9).fill('£5');
      if (process.env.SHOT) { await p.waitForTimeout(300); await p.screenshot({ path: `${process.env.SHOT}/pop${viewport.width}.png` }); }
      await away(); await list.getByText('3 services').waitFor();
      await list.getByText('Cuts').click(); await boxes.nth(0).fill('Oops'); await p.locator('#bsSheetClose').click();
      assert.equal(await list.getByText('Oops').count(), 0, 'Cancel');
      await list.getByText('Add category').click(); await away(); assert.equal(await list.locator('.bs-row, button').count(), 2, 'nothing typed adds nothing');
      await list.getByText('Add category').click(); await boxes.nth(1).fill('Beard'); await p.keyboard.press('Escape'); await list.getByText('Services', { exact: true }).waitFor();
      assert.deepEqual(t.errors, []); await t.context.close();
    }
  },
  async 'tapping the preview opens the website, and phones can swipe between tabs'() {
    const worker = fs.readFileSync(path.join(root, 'workers/brightsite-upload/index.js'), 'utf8');
    const script = new Function(worker.match(/const PREVIEW_SCRIPT = [\s\S]*?<\/script>`;/)[0] + 'return PREVIEW_SCRIPT')();
    const admin = fs.readFileSync(path.join(root, 'account/admin.html'), 'utf8');
    assert.equal(new Function(admin.match(/var PREVIEW_SCRIPT = [\s\S]*?<\\\/script>`;/)[0] + 'return PREVIEW_SCRIPT')(), script, 'uploads and live sites use the same script');
    for (const phone of [true, false]) for (const hosted of [true, false]) {
      const site = `<body style="margin:0"><a href="/other" style="display:block;height:3000px">My site</a>${hosted ? script : ''}</body></html>${hosted ? script : ''}`;
      const t = await open('/account/dashboard', { session: user, touch: phone, viewport: phone ? { width: 390, height: 844 } : undefined, api: c => isLoad(c) ? { json: [row()] } : c.url.startsWith('https://demo.test') ? { html: site } : null });
      const p = t.page, at = id => p.waitForFunction(i => document.getElementById(i).getAttribute('aria-selected') === 'true', id);
      await p.waitForFunction(() => document.getElementById('loadingScreen').hidden);
      assert.equal(await p.getByText('Open', { exact: true }).filter({ visible: true }).count(), 0, 'no Open button');
      if (phone) await p.locator('#mobileWebsiteTab').click();
      const id = phone ? '#mobPreviewFrameMob' : '#deskPreviewFrame', box = await p.locator(id).boundingBox();
      if (hosted) await p.waitForFunction(i => document.querySelector(i).nextElementSibling.classList.contains('through'), id);
      if (phone) await p.waitForTimeout(500);
      const mid = [box.x + box.width / 2, box.y + 120];
      if (hosted && !phone) { await p.mouse.move(...mid); await p.mouse.wheel(0, 400); await p.waitForTimeout(300); const tops = await Promise.all(p.frames().filter(f => f.name() === 'bs-preview').map(f => f.evaluate(() => scrollY))); assert.ok(tops.some(y => y > 0), 'still scrolls'); }
      const [tab] = await Promise.all([t.context.waitForEvent('page', { timeout: 5000 }), phone ? p.touchscreen.tap(...mid) : p.mouse.click(...mid)]);
      assert.equal(new URL(tab.url()).pathname, '/', 'the website, not the link in it'); assert.equal(new URL(tab.url()).host, 'demo.test'); await tab.close();
      if (phone) {
        if (process.env.SHOT && hosted) await p.screenshot({ path: `${process.env.SHOT}/preview.png` });
        if (hosted) { await swipe(p, id, -160, 5); await at('mobileMessagesTab'); await p.waitForTimeout(500); await at('mobileMessagesTab'); }
        await p.locator('#mobileMessagesTab').click(); await at('mobileMessagesTab');
        await swipe(p, '#msgsPanel', -160, 5); await at('mobileAccountTab'); await swipe(p, '#accountPanel', -160, 5); await at('mobileAccountTab');
        await swipe(p, '#accountPanel', 5, -160); await at('mobileAccountTab');
        await swipe(p, '#accountPanel', 160, 5); await at('mobileMessagesTab'); await swipe(p, '#msgsPanel', 160, 5); await at('mobileWebsiteTab');
        await p.waitForTimeout(600); const [pill, tabBox] = await Promise.all([p.locator('.tabs-pill').boundingBox(), p.locator('#mobileWebsiteTab').boundingBox()]);
        assert.ok(Math.abs(pill.x - tabBox.x) < 2 && Math.abs(pill.width - tabBox.width) < 2, 'white pill sits on the tab');
      }
      assert.deepEqual(t.errors, []); await t.context.close();
    }
  },
  async 'an open dashboard saves on leaving and picks up a new preview'() {
    let data = row({ demoUrl: '', raw: { name: 'Shop', sentToDesigner: true, draft: false, phone: '1' } }).data;
    const t = await open('/account/dashboard', { session: user, api: c => isLoad(c) ? { json: [{ ...row(), data }] } : c.url.includes('upsert_business') ? (data = JSON.parse(c.body).p_data, { json: {} }) : null });
    const p = t.page, look = hidden => p.evaluate(h => { Object.defineProperty(document, 'hidden', { value: h, configurable: true }); document.dispatchEvent(new Event('visibilitychange')); }, hidden);
    await p.waitForFunction(() => document.getElementById('loadingScreen').hidden);
    await p.locator('#deskPreviewPlaceholder').getByText('Building your preview').waitFor();
    if (process.env.SHOT) { await p.waitForTimeout(900); await p.screenshot({ path: process.env.SHOT + '/building.png' }); }
    await p.locator('#mobileWebsiteTab').click(); await p.locator('.sec-btn[data-section="details"]').click();
    await p.locator('#fPhone').fill('07700 900123'); await look(true); await p.waitForTimeout(400);
    assert.equal(data.raw.phone, '07700 900123', 'saved straight away');
    data = { ...data, demoUrl: 'https://demo.test', raw: { ...data.raw, address: '1 High Street' } };
    await look(false); await p.waitForTimeout(400); assert.equal(await p.locator('#fAddress').inputValue(), '', 'not while a box is being typed in');
    await p.evaluate(() => document.activeElement.blur()); await look(false);
    await p.waitForFunction(() => document.getElementById('deskPreviewFrame').src.includes('demo.test'));
    assert.equal(await p.locator('#fAddress').inputValue(), '1 High Street'); assert.equal(await p.locator('#fPhone').inputValue(), '07700 900123');
    assert.deepEqual(t.errors, []); await t.context.close();
  },
  async 'analytics shows mobile or desktop and which contact buttons were used'() {
    let days = [{ date: '2026-12-23', views: 5, visitors: 3, pages: {}, clicks: { phone: 2, email: 1 }, devices: { mobile: 2, desktop: 1 }, forms: 0 }, { date: '2026-12-24', views: 1, visitors: 1, pages: {}, clicks: { email: 3 }, devices: { mobile: 1 }, forms: 0 }];
    for (const viewport of [{ width: 1280, height: 800 }, { width: 390, height: 844 }]) {
      const t = await open('/account/dashboard', { session: user, viewport, api: c => isLoad(c) ? { json: [row({ planActive: true, published: true, liveUrl: 'https://demo.test' })] } : c.url.includes('/stats/') ? { json: { days } } : null }), p = t.page;
      await p.waitForFunction(() => document.getElementById('loadingScreen').hidden);
      if (!await p.locator('#wahAnalytics:visible, #deskAnalytics:visible').count()) await p.locator('#mobileWebsiteTab').click();
      await p.locator('#wahAnalytics:visible, #deskAnalytics:visible').first().click();
      await p.waitForFunction(() => document.getElementById('anDevices').textContent);
      const text = async id => (await p.locator(id).textContent()).replace(/\s+/g, ' ');
      if (viewport.width > 1000) { assert.equal(await text('#anDevices'), 'Mobile75% · 3Desktop25% · 1'); assert.match(await text('#anClicks'), /Phone calls2Emails4WhatsApp0/); if (process.env.SHOT) await p.locator('#analyticsPanel').screenshot({ path: process.env.SHOT + '/analytics.png' }); days = days.map(({ devices, ...d }) => d); }
      else assert.match(await text('#anDevices'), /from their next visits/, 'older days without device numbers');
      assert.deepEqual(t.errors, []); await t.context.close();
    }
  },
  async 'US checkout shows dollars'() {
    const t = await open('/checkout?plan=pro&slug=shop&billing=monthly&addon_booking=1', { country: 'US' });
    await t.page.waitForFunction(() => document.getElementById('annual-save').textContent.includes('$36'));
    const text = await t.page.locator('.side').innerText();
    assert.ok(!text.includes('£'), text); assert.ok(text.includes('$25'));
  },
};
let failed = 0;
await Promise.all(Object.entries(tests).map(async ([name, run]) => {
  try { await run(); console.log('ok   ' + name); } catch (e) { failed++; console.log('FAIL ' + name + '\n     ' + String(e.message).slice(0, 600)); }
}));
await browser.close();
process.exit(failed ? 1 : 0);
