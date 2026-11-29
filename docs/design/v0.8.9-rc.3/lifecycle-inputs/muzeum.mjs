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
  return url.origin === issuer ? ['/login', '/otp-auth', '/authorize'].includes(url.pathname) : (['/session', '/resolution/293200/investigate', '/resolution/293232/investigate', '/resolution/293137/decide', '/resolution/293209/decide', '/resolution/293210/decide', '/resolution/293212/decide', '/resolution/293231/decide', '/resolution/294698/decide'].includes(url.pathname) || /^\/releases\/\d+\/track_listening$/.test(url.pathname) || /^\/resolution\/releases\/\d+\/admit-edition-track$/.test(url.pathname));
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
    await step('success-live-queue-retry-and-terminal-morph', async () => {
      page.on('websocket', ws => {
        ws.on('framereceived', ({ payload }) => {
          try {
            const frame = JSON.parse(payload.toString());
            if (frame.type !== 'ping') console.log('cable frame', frame.type || 'update');
          } catch {}
        });
      });
      await page.setViewportSize({ width: 390, height: 844 });
      const candidate = '8720aa42-b2aa-4ade-9b58-8e52d6308a4d';
      await page.goto(origin + '/resolution/293232?candidate=' + candidate);
      const state = page.locator('.investigation-progress [aria-current=true]');
      const refresh = page.getByRole('button', { name: 'Refresh investigation', exact: true });
      await state.filter({ hasText: /^Investigation Complete$/ }).waitFor();
      const advance = status => execFileSync(env.PILOT_RUBY, [env.PILOT_RUBY.replace(/ruby$/, 'bundle'), 'exec', 'rails', 'runner', env.REVIEW_LIFECYCLE, status], {
        cwd: env.REVIEW_RELEASE, stdio: ['ignore', 'pipe', 'inherit'], env: { ...env,
          RAILS_ENV: 'production', MUZEUM_CATALOG_WORKER: '1', BUNDLE_IGNORE_CONFIG: '1',
          BUNDLE_GEMFILE: env.MUZEUM_RUNTIME_GEMFILE, SECRET_KEY_BASE: 'disposable-shell-qualification-avatar',
          DATABASE_URL: 'postgres://jim@127.0.0.1:55435/muzeum_browser_acceptance',
          CACHE_DATABASE_URL: 'postgres://jim@127.0.0.1:55435/muzeum_browser_acceptance_cache',
          CABLE_DATABASE_URL: 'postgres://jim@127.0.0.1:55435/muzeum_browser_acceptance_cable',
          QUEUE_DATABASE_URL: 'postgres://jim@127.0.0.1:55435/muzeum_browser_acceptance_queue',
          OIDC_CLIENT_ID: identity.client_id, OIDC_CLIENT_SECRET: identity.secret,
          OIDC_REDIRECT_URI: 'https://muzeum.fm/oidc/callback'
        }
      });
      const queue = async () => {
        await refresh.press('Enter');
        await state.filter({ hasText: /^Queued$/ }).waitFor();
        await page.locator('turbo-cable-stream-source[connected]').first().waitFor({ state: 'attached' });
        assert.match(page.url(), new RegExp('candidate=' + candidate));
      };
      await queue();
      for (const [status, label] of [['refreshing', 'Investigating'], ['retry', 'Waiting to Retry'], ['incomplete', 'Investigation incomplete']]) {
        await page.waitForLoadState('networkidle');
        await page.locator('turbo-cable-stream-source[connected]').first().waitFor({ state: 'attached' });
        advance(status);
        await state.filter({ hasText: label }).waitFor();
        await screenshot('mobile-success-' + status, [trigger]);
      }
      await page.getByText('MusicBrainz HTTP 503 during release verification.', { exact: true }).waitFor();
      await page.getByText(/Previous completed investigation/).waitFor();
      await queue();
      advance('imported');
      await state.filter({ hasText: /^Investigation Complete$/ }).waitFor();
      assert.equal(await page.locator('.investigation-progress').count(), 1);
      await screenshot('mobile-success-completed-morph', [trigger]);
    });
    await step('logout-after-lifecycle', async () => {
      const disclosure = page.locator('.harvj-session');
      if (!(await disclosure.evaluate(el => el.open))) await trigger.click();
      await logout.waitFor();
      await Promise.all([page.waitForURL(origin + '/', { waitUntil: 'load' }), logout.click()]);
      await login.waitFor();
    });
  },
});
