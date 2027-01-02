// Runs against a disposable, single-port SMA instance with local test accounts.
// This creates persistent test messages. No third-party delivery is allowed.
const { chromium, expect } = require('@playwright/test');
const { randomUUID } = require('node:crypto');
const assert = require('node:assert/strict');

function required(key) {
  const value = process.env['SMA_CHAT_' + key];
  assert(value, 'Missing SMA_CHAT_' + key);
  return value;
}

const origin = new URL(required('URL'));
assert(['localhost', '127.0.0.1'].includes(origin.hostname));
assert.equal(origin.protocol, 'http:');
assert(!origin.username && !origin.password);
const school = required('SCHOOL');
const button = (page, name) => page.getByRole('button', { name, exact: typeof name === 'string' }).first();

async function account(role, phone = false) {
  const res = await fetch(new URL('/api/auth/login', origin), {
    method: 'POST',
    redirect: 'error',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({userName: required(role), password: required(role + '_PASSWORD')}),
  });
  assert.equal(res.status, 200, role + ' login');
  const session = await res.json();
  assert(session.accessToken && session.userId);
  const api = async (path, body, expected = 200, method = body ? 'POST' : 'GET') => {
    const response = await fetch(new URL('/api/messages' + path, origin), {
      method,
      redirect: 'error',
      headers: {
        Authorization: 'Bearer ' + session.accessToken,
        'X-School-ID': school,
        'content-type': 'application/json',
      },
      body: body ? JSON.stringify(body) : undefined,
    });
    assert.equal(response.status, expected, role + ' ' + path);
    if (expected !== 200) return;
    const text = await response.text();
    return text && JSON.parse(text);
  };
  const directory = await api('/directory');
  assert.equal(directory.simulation, true, 'Use simulation mode on an isolated local database');
  return {session, api, directory, phone};
}

async function openMessages(browser, user, errors) {
  const context = await browser.newContext({
    viewport: user.phone ? {width: 390, height: 844} : {width: 1320, height: 900},
  });
  await context.route('**/*', route => {
    const url = new URL(route.request().url());
    if (url.origin === origin.origin || ['data:', 'blob:'].includes(url.protocol)) return route.continue();
    // Keep browser verification offline while providing Flutter with an existing app font.
    if (url.hostname === 'fonts.gstatic.com') {
      return route.fulfill({
        path: require('node:path').join(__dirname, '../assets/report_fonts/NotoSans-Regular.ttf'),
        contentType: 'font/ttf', headers: {'Access-Control-Allow-Origin':'*'},
      });
    }
    return route.abort();
  });
  const page = await context.newPage();
  page.setDefaultTimeout(30000);
  page.on('pageerror', error => errors.push(error.name));
  page.on('websocket', socket => {
    if (socket.url().endsWith('/api/messages/live')) {
      socket.on('framereceived', frame => {
        if (frame.payload === 'refresh') user.updates = (user.updates || 0) + 1;
      });
    }
  });
  await page.addInitScript(({base, session}) => {
    if (location.origin === base) localStorage.setItem('sma.auth.session', JSON.stringify(session));
  }, {base: origin.origin, session: user.session});
  await page.goto(new URL('/index.html', origin).href);
  await page.locator('flt-semantics-placeholder').evaluate(node => node.click());
  const welcome = button(page, 'Go to dashboard');
  const entry = page.getByRole('button', {name: /\bMessages\b/})
    .or(page.getByRole('tab', {name: /Messages/})).first();
  await welcome.or(entry).first().waitFor();
  // A term welcome dialog may mount after the dashboard's first frame.
  if (!user.phone) await page.waitForTimeout(900);
  // Loading unread counts can replace the dashboard button during the first click.
  const composer = button(page, 'New message');
  await expect(async () => {
    if (await welcome.isVisible()) await welcome.click({timeout: 1800});
    if (await composer.isVisible()) return;
    await entry.click({timeout: 3000});
    await composer.waitFor({timeout: 4000});
  }).toPass({timeout: 30000});
  return page;
}

// Exercise real browser controls and verify each result independently through the API.
async function interactions({admin, reviewer, parent, staff, head, family, id, notice, reference}) {
  const settings = user => user.api('/settings');
  const original = await settings(admin);
  const familyOriginal = await settings(parent);
  const put = (user, path, body) => user.api(path, body, 200, 'PUT');
  const share = (user, enabled) => put(user, '/settings/activity', {enabled});
  const pin = async (page, name) => {
    await button(page, 'Pin ' + name).click();
    await button(page, 'Unpin ' + name).waitFor();
  };
  const toggleSharing = async (page, user) => {
    await button(page, 'Message preferences').click();
    await page.getByRole('switch', {name: /Share online/}).click();
    await button(page, 'Save').click();
    await expect.poll(async () => (await settings(user)).sharing).toBe(true);
  };
  const action = (page, phrase) => page.getByRole('group', {name: new RegExp('^' + phrase)})
    .getByRole('button', {name: 'Message actions'}).click();
  const enterReason = async (page, reason, action) => {
    const dialog = page.getByRole('alertdialog').or(page.getByRole('dialog')).last();
    const field = dialog.getByRole('textbox', {name: 'Reason'});
    const submit = dialog.getByRole('button', {name: action, exact: true});
    await expect(async () => {
      // On Flutter web, the accessibility textbox can appear before the editable field.
      await field.click({timeout: 2500});
      await expect.poll(() => page.evaluate(() => document.activeElement?.tagName), {timeout: 2000}).toBe('TEXTAREA');
      await page.keyboard.press(process.platform === 'darwin' ? 'Meta+a' : 'Control+a');
      await page.keyboard.insertText(reason);
      await expect(submit).toBeEnabled({timeout: 1500});
      await expect.poll(() => dialog.ariaSnapshot(), {timeout: 1500}).toContain(reason);
    }).toPass({timeout: 12000});
    await submit.click();
    await field.waitFor({state: 'hidden'});
  };
  const policy = original.policy;
  assert(policy.familyChat && policy.presence && policy.reactions && policy.forwarding, 'Use the default policy on a disposable school');
  const wasPinned = (await parent.api(id)).room.pinned;
  const post = 'Science fair ' + reference;
  const reply = 'We will arrive at 10 am ' + reference;
  const destination = admin.directory.people.find(person => person.id === reviewer.session.userId);
  assert(destination, 'The reviewer must also be an eligible staff contact');

  try {
    await pin(family, 'announcement');
    assert.equal((await parent.api(notice)).room.pinned, true);
    assert.equal((await admin.api(notice)).room.pinned, false);
    await button(family, 'Unpin announcement').click();
    await button(family, 'Pin announcement').waitFor();
    await button(family, 'Back').click();
    if (original.sharing) await share(admin, false);
    if (familyOriginal.sharing) await share(parent, false);
    await toggleSharing(staff, admin);
    assert.equal((await admin.api(id)).activity ?? null, null);
    await toggleSharing(family, parent);
    await admin.api(id + '/posts', {nonce: randomUUID(), body: post});
    await button(family, new RegExp(post)).click();
    await expect.poll(async () => (await admin.api(id)).activity?.online).toBe(true);
    await expect.poll(() => staff.locator('body').ariaSnapshot()).toContain('Online');
    if (wasPinned) {
      await button(family, 'Unpin conversation').click();
      await button(family, 'Pin conversation').waitFor();
    }
    await pin(family, 'conversation');
    assert.equal((await parent.api(''))[0].id, id.slice(1));
    console.log('Passed private conversation and announcement pins and mutual presence');

    await action(family, post);
    assert.equal(await button(family, 'Forward').count(), 0);
    await button(family, 'Thanks').click();
    await expect.poll(async () => (await admin.api(id)).messages.at(-1).reactions.THANKS).toBe(1);
    const source = (await admin.api(id)).messages.at(-1).id;
    await action(family, post);
    await button(family, 'Reply').click();
    await button(family, 'Cancel reply').waitFor();
    // Reply moves focus to the composer. A second click can hit the web semantics overlay.
    await expect.poll(() => family.evaluate(() => document.activeElement?.tagName)).toBe('TEXTAREA');
    await family.keyboard.insertText(reply);

    await expect.poll(() => family.locator('body').ariaSnapshot()).toContain(reply);
    await button(family, 'Send message').click();
    await expect.poll(async () => (await admin.api(id)).messages.at(-1).quote?.id).toBe(source);
    await staff.getByRole('group', {name: new RegExp(reply)}).last().waitFor();
    console.log('Passed reaction, quoted reply and private forwarding restriction');

    await action(staff, post);
    await button(staff, 'Forward').click();
    const directory = staff.getByRole('textbox', {name: /Find a person or group/}).last();
    await directory.click();
    await staff.keyboard.insertText(destination.name);
    await staff.getByRole('button').filter({hasText:destination.name}).or(
      staff.getByRole('button', {name: new RegExp(destination.name)})).last().click();
    await button(staff, 'Forward').click();
    await expect.poll(async () => (await reviewer.api('/search', {query: post})).hits.length).toBe(1);
    await expect.poll(async () => (await admin.api('/search', {query: post})).hits.length).toBe(2);
    // Wait for the destination to open before focusing the inbox search field.
    await staff.getByRole('group', {name: new RegExp('Forwarded ' + post)}).last().waitFor();
    const search = staff.getByRole('textbox', {name: /Search messages/});
    await expect(async () => {
      await search.click({timeout: 2000});
      await expect.poll(() => staff.evaluate(() => document.activeElement?.tagName), {timeout: 1500}).toBe('INPUT');
      await staff.keyboard.press(process.platform === 'darwin' ? 'Meta+a' : 'Control+a');
      await staff.keyboard.insertText(post);
      await button(staff, 'Clear').waitFor({timeout: 2000});
    }).toPass({timeout: 12000});
    const results = staff.getByRole('button', {name: new RegExp(post)});
    await expect(results).toHaveCount(2);
    await results.last().click();
    await button(staff, 'Back to latest').waitFor();
    console.log('Passed forwarding and opening a specific message from search');

    await action(family, post);
    await button(family, 'Report message').click();
    await enterReason(family, 'Check this example ' + reference, 'Submit report');
    await expect.poll(async () => (await parent.api('/reports?filter=MINE'))[0]?.status).toBe('OPEN');
    const mine = (await parent.api('/reports?filter=MINE'))[0];
    const report = (await reviewer.api('/reports')).find(item => item.id === mine.id);
    assert(report && !('reporterId' in report) && !('roomId' in report));
    assert.equal((await reviewer.api('/reports/'+report.id)).body,post);
    assert(!(await admin.api('/reports')).some(item => item.id === report.id));
    await button(head, /Message reports/).click();
    await button(head, /Other/).last().click();
    const panel=head.locator('body');
    await expect.poll(() => panel.ariaSnapshot()).toContain('Check this example ' + reference);
    assert(!(await panel.ariaSnapshot()).includes(reply));
    await button(head,'Start review').click();
    await button(head,'Remove message').click();
    await enterReason(head, 'Remove example ' + reference, 'Remove message');
    await expect.poll(async () => (await parent.api(id)).messages.at(-1).quote?.removed).toBe(true);
    await expect.poll(async () => (await admin.api('/search', {query: post})).hits.length).toBe(0);
    await expect.poll(async () => (await reviewer.api('/search', {query: post})).hits.length).toBe(0);
    await expect(results).toHaveCount(0);
    console.log('Passed reporting, independent moderation and redaction of quotes and copies');

    await button(staff, 'Back to latest').click();
    await button(head, 'Back').click();
    await button(head, 'School messaging settings').click();
    const familyChat = head.getByRole('switch', {name:/Family conversations/});
    await familyChat.click();
    await button(head, 'Save permissions').click();
    await expect.poll(async () => (await parent.api(id)).canReply).toBe(false);
    await expect.poll(() => family.locator('body').ariaSnapshot()).toContain('paused family');
    await familyChat.click();
    await button(head, 'Save permissions').click();
    await button(family, 'Send message').waitFor();
    await family.close();
    await expect.poll(async () => (await admin.api(id)).activity?.lastSeen, {timeout: 12000}).toBeTruthy();
    await expect.poll(() => staff.locator('body').ariaSnapshot()).toContain('Last seen');
    console.log('Passed school permissions, live pause and resume, and last seen');
  } finally {
    if (!(await settings(admin)).policy.familyChat) await put(admin, '/settings/policy', policy);
    await put(parent, id + '/pin', {enabled: wasPinned});
    await share(parent, familyOriginal.sharing);
    await share(admin, original.sharing);
  }
}

async function run() {
  const admin = await account('ADMIN');
  const reviewer = await account('REVIEWER');
  const parent = await account('PARENT', true);
  assert(admin.directory.reviewer && reviewer.directory.reviewer);
  assert(admin.session.userId !== reviewer.session.userId);
  const recipient = admin.directory.people.find(p => p.guardian && p.id === parent.session.userId);
  assert(recipient, 'The active test parent must belong to the test school');
  const reference = randomUUID().slice(0, 8);
  const start = {
    kind: 'DIRECT', recipients: [recipient.id],
    message: {nonce: randomUUID(), body: 'Local chat ' + reference},
  };
  const attempts = await Promise.all(Array.from({length: 5}, () => admin.api('', start)));
  const id = '/' + attempts[0].id;
  assert.equal(new Set(attempts.map(a => a.id)).size, 1);
  const post = {nonce: randomUUID(), body: 'Retry check ' + reference};
  await Promise.all(Array.from({length: 5}, () => admin.api(id + '/posts', post)));
  const history = (await parent.api(id)).messages;
  for (const attempt of [post, start.message]) {
    assert.equal(history.filter(m => m.body === attempt.body).length, 1);
  }
  await reviewer.api(id, undefined, 404);
  console.log('Passed concurrent retries and conversation privacy');

  const browser = await chromium.launch({
    executablePath: process.env.SMA_CHAT_CHROMIUM || undefined,
    args: ['--disable-background-timer-throttling', '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows'],
  });
  const errors = [];
  try {
    const staff = await openMessages(browser, admin, errors);
    const head = await openMessages(browser, reviewer, errors);
    const family = await openMessages(browser, parent, errors);
    await button(staff, new RegExp(post.body)).click();
    await button(family, new RegExp(post.body)).click();
    const draft = family.getByRole('textbox', {name: /Write a message/}).last();
    await draft.click();
    const reply = 'Family reply ' + reference;
    await family.keyboard.insertText(reply);
    await expect.poll(() => family.locator('body').ariaSnapshot()).toContain(reply);
    await button(family, 'Send message').click();
    await staff.getByRole('group', {name: new RegExp(reply)}).last().waitFor();
    await expect.poll(async () => (await parent.api(id)).messages.at(-1).seenBy).toBe(1);
    console.log('Passed mobile reply, live desktop update and read receipt');

    const title = 'Library hours ' + reference;
    const notice = await admin.api('', {
      kind: 'ANNOUNCEMENT', title, audience: 'PARENTS', channels: ['SMS'],
      message: {nonce: randomUUID(), body: 'The library opens at 9 am.'},
    });
    const room = '/' + notice.id;
    await parent.api(room, undefined, 404);
    await admin.api(room + '/decision', {action: 'APPROVE'}, 403);
    await button(head, new RegExp(title)).click();
    await button(head, 'Approve').click();
    await button(family, 'Back').click();
    await button(family, new RegExp(title)).click();
    await button(family, 'Reply privately').waitFor();
    const publication = await parent.api(room);
    assert.equal(publication.canReply, false);
    assert.equal(publication.privateReplyTo, admin.session.userId);
    assert.deepEqual(publication.members, []);
    assert([admin, parent, reviewer].every(user => user.updates > 0));
    assert.deepEqual(errors, []);
    console.log('Passed independent approval, private announcement access and WebSocket refresh');
    await interactions({admin, reviewer, parent, staff, head, family, id, notice: room, reference});
    assert.deepEqual(errors, []);
  } finally {
    await browser.close();
  }
}

run().catch(error => {
  console.error(error.stack || error.message);
  process.exitCode = 1;
});
