import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import { pathToFileURL } from 'node:url';
import { chromium } from 'playwright-core';
import { measure } from './performance.mjs';

const shared = process.env.INFRA_BROWSER_TOOLS;
const { runCandidate } = await import(pathToFileURL(shared + '/run.mjs'));
const { nativeLogin } = await import(pathToFileURL(shared + '/native-auth.mjs'));
const env = process.env;
const origin = 'https://muzeum.fm';
const issuer = 'https://auth.harvj.com';
const callback = origin + '/oidc/callback';
const identity = JSON.parse(fs.readFileSync('identity.json'));
const binding = JSON.parse(fs.readFileSync('binding.json'));
const hash = path => createHash('sha256').update(fs.readFileSync(path)).digest('hex');
assert.equal(hash('environment.json'), binding.environment_sha256);
const chrome = {
  launch(options) {
    return chromium.launch({ ...options, executablePath: env.CHROME_BINARY,
      proxy: { server: 'http://127.0.0.1:55495' }, args: [...options.args,
        '--ignore-certificate-errors-spki-list=' + fs.readFileSync('spki', 'utf8').trim()] });
  },
};
function permits(method, raw) {
  const url = new URL(raw);
  if (url.username || url.password || ![origin, issuer].includes(url.origin)) return false;
  if (['GET', 'HEAD'].includes(method)) return true;
  if (url.search || url.hash || method !== 'POST') return false;
  return url.origin === issuer ? ['/login', '/otp-auth', '/authorize'].includes(url.pathname) : (['/session', '/resolution/293137/decide', '/resolution/293209/decide', '/resolution/293210/decide', '/resolution/293212/decide', '/resolution/293231/decide', '/resolution/294698/decide'].includes(url.pathname) || /^\/releases\/\d+\/track_listening$/.test(url.pathname) || /^\/resolution\/releases\/\d+\/admit-edition-track$/.test(url.pathname));
}

await runCandidate({ chromium: chrome, artifact: 'candidate.tar.gz', binding, output: 'evidence', permits,
  scenario: async ({ context, page, step, screenshot, viewports }) => {
    const login = page.getByRole('link', { name: /^log in$/i });
    const summaryLink = page.getByRole('link', { name: 'Archive summary', exact: true });
    const trigger = page.locator('.harvj-session > summary');
    const logout = page.getByRole('button', { name: 'Log Out', exact: true });
    await step('anonymous-landing', async () => {
      await page.goto(origin + '/');
      await login.waitFor();
      assert.equal(await summaryLink.count(), 0);
      assert.equal(await page.getByText('Harbor Lights (reported)', { exact: true }).count(), 0);
    });
    await step('native-password-totp-oidc', async () => {
      await nativeLogin(page, { issuer, callback, start: origin + '/', credentials: identity,
        otp: () => execFileSync(env.PILOT_RUBY, ['-rrotp', '-e', 'puts ROTP::TOTP.new(File.read("otp")).now'],
          { encoding: 'utf8' }).trim(),
        verifyAuthorize(raw) {
          const query = new URL(raw).searchParams;
          for (const [name, value] of Object.entries({
            client_id: identity.client_id, redirect_uri: callback, response_type: 'code', code_challenge_method: 'S256',
          })) assert.deepEqual(query.getAll(name), [value]);
          for (const name of ['state', 'nonce', 'code_challenge']) assert.match(query.get(name) ?? '', /^[A-Za-z0-9_-]{32,}$/);
        },
      });
      await page.waitForURL(origin + '/archive');
      await summaryLink.waitFor();
      assert.equal(await login.count(), 0);
    });
    for (const { name, width, height } of viewports) {
      await page.setViewportSize({ width, height });
      for (const [label, id, count, title, candidate] of [
        ['success', 293232, 2, 'Success', '8720aa42-b2aa-4ade-9b58-8e52d6308a4d'],
        ['iron-man', 293207, 7, 'Iron Man', 'a15e2d0a-efcb-4f4f-ad54-22a4879bbcf9'],
        ['paula-deen', 293224, 20, 'Paula Deen', '02ae34ec-cac2-42d9-af01-84a4c9ecb096'],
        ['des-fleurs', 293247, 5, 'des fleurs', 'b6924902-978f-47dc-9b73-0cb0e9cae7b0'],
      ]) {
        await step(name + '-' + label, async () => {
          await page.goto(origin + '/resolution/' + id + '?candidate=' + candidate);
          await page.getByText(count + ' matching observations', { exact: true }).waitFor();
          if (label === 'success') {
            const review = page.getByRole('link', { name: 'Review another recording with a verified release' });
            await review.waitFor();
            assert.match(await review.getAttribute('href'), /candidate=c30a1f91/);
            await review.click();
          }
          const section = page.locator('.resolution-context');
          const highlight = section.locator('.review-track-match:visible').first();
          await highlight.waitFor();
          assert.ok((await highlight.innerText()).toLowerCase().includes(title.toLowerCase()));
          await page.locator('.resolution-confirmation').waitFor();
          assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
          await screenshot(name + '-' + label, [trigger]);
        });
      }
    }
    await step('logout-and-private-boundary', async () => {
      const disclosure = page.locator('.harvj-session');
      if (!(await disclosure.evaluate(el => el.open))) await trigger.click();
      await logout.waitFor();
      await Promise.all([page.waitForURL(origin + '/', { waitUntil: 'load' }), logout.click()]);
      await login.waitFor();
      assert.ok(!(await context.cookies(origin)).some(cookie => cookie.name === 'session_id'));
      for (const path of ['/resolution/293232', '/resolution/293207', '/resolution/293224', '/resolution/293247']) {
        await page.goto(origin + path);
        await login.waitFor();
        assert.equal(await summaryLink.count(), 0);
        assert.equal(await page.locator('.archive-summary, .harvj-session').count(), 0);
        assert.equal(await page.getByText('Harbor Lights (reported)', { exact: true }).count(), 0);
      }
    });
  },
});
