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
  if (url.hash || method !== 'POST') return false;
  if (url.search && (url.origin !== origin || !/^\/resolution\/\d+\/decide$/.test(url.pathname) ||
    [...url.searchParams.keys()].join(',') !== 'plays_review')) return false;
  return url.origin === issuer ? ['/login', '/otp-auth', '/authorize'].includes(url.pathname) : (['/session', '/resolution/293200/investigate', '/resolution/293232/decide', '/resolution/293137/decide', '/resolution/293209/decide', '/resolution/293210/decide', '/resolution/293212/decide', '/resolution/293231/decide', '/resolution/294698/decide'].includes(url.pathname) || /^\/archive\/plays\/\d+$/.test(url.pathname) || /^\/releases\/\d+\/track_listening$/.test(url.pathname) || /^\/resolution\/releases\/\d+\/(?:admit-edition-track|investigate-history)$/.test(url.pathname));
}

await runCandidate({ chromium: chrome, artifact: 'candidate.tar.gz', binding, output: 'evidence', permits,
  scenario: async ({ context, page, step, screenshot, viewports }) => {
    const login = page.getByRole('link', { name: /^log in$/i });
    const summaryLink = page.getByRole('link', { name: 'Plays summary', exact: true });
    const trigger = page.locator('.harvj-session > summary');
    const logout = page.getByRole('button', { name: 'Log Out', exact: true });
    await step('anonymous-landing', async () => {
      await page.goto(origin + '/');
      await login.waitFor();
      await page.getByRole('heading', { name: 'An independent archive of music and listening.' }).waitFor();
      await page.getByRole('progressbar', { name: 'Catalog resolution' }).waitFor();
      assert.equal(await page.locator('.public-landing-legend li').count(), 13);
      assert.equal(await summaryLink.count(), 0);
      assert.equal(await page.getByText('Harbor Lights (reported)', { exact: true }).count(), 0);
    });
    await step('anonymous-guide', async () => {
      await page.goto(origin + '/guide#musical-identity-colors');
      await page.getByRole('heading', { name: 'Your digital music shelf' }).waitFor();
      await page.locator('#musical-identity-colors[open] .guide-palette').waitFor();
      assert.equal(await page.locator('#musical-identity-colors .identity-swatch').count(), 12);
      assert.equal(await page.locator('dialog.musical-identity-dialog').count(), 0);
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
    await step('personal-resolution-dashboard', async () => {
      await page.goto(origin + '/resolution');
      await page.getByRole('progressbar', { name: 'Personal resolution' }).waitFor();
      await page.getByRole('heading', { name: 'Suggested resolutions' }).waitFor();
      await page.getByRole('link', { name: 'View all surfaces' }).click();
      await page.getByRole('heading', { name: 'Surface inventory' }).waitFor();
      await page.goto(origin + '/archive');
    });
    await step('contextual-guide-and-personal-editor', async () => {
      await page.goto(origin + '/archive/summary');
      const reference = page.getByRole('link', { name: 'About listening history' });
      await reference.click();
      const guide = page.locator('dialog.guide-context[open]');
      await guide.getByRole('heading', { name: 'Listening history' }).waitFor();
      await page.keyboard.press('Escape');
      await guide.waitFor({ state: 'hidden' });
      assert.equal(await reference.evaluate(link => document.activeElement === link), true);
      assert.equal(page.url(), origin + '/archive/summary');
      await page.goto(origin + '/recordings?q=Tithe');
      await page.getByRole('link', { name: 'Tithe', exact: true }).first().click();
      await page.locator('.catalog-heading .identity-badge').click();
      const editor = page.locator('dialog.musical-identity-dialog[open]');
      await editor.getByText('Muzeum default', { exact: true }).waitFor();
      await editor.getByRole('button', { name: 'Clear colors' }).waitFor();
      assert.equal(await editor.getByRole('checkbox').count(), 12);
      assert.equal(await editor.getByRole('button', { name: 'Save shared colors' }).count(), 0);
      await page.keyboard.press('Escape');
      await editor.waitFor({ state: 'hidden' });
    });
    for (const { name, width, height } of viewports) {
      await step(name + '-archive-shell', async () => {
        await page.setViewportSize({ width, height });
        await page.goto(origin + '/archive');
        await summaryLink.click();
        await page.waitForURL(origin + '/archive/summary');
        await page.getByRole('heading', { name: 'Plays summary', exact: true }).waitFor();
        assert.equal(await page.locator('.archive-summary .stat').filter({ hasText: 'Included plays' }).locator('strong').textContent(), env.MUZEUM_BROWSER_PERFORMANCE === '1' ? '169' : '167');
        await trigger.getByText(identity.username, { exact: true }).waitFor();
        const geometry = await page.evaluate(() => {
          const wordmark = document.querySelector('.harvj-wordmark').getBoundingClientRect();
          const trigger = document.querySelector('.harvj-session > summary').getBoundingClientRect();
          return { left: wordmark.left, right: innerWidth - trigger.right, height: trigger.height,
            gap: Number.parseFloat(getComputedStyle(document.querySelector('.library-nav')).columnGap),
            fits: document.documentElement.scrollWidth <= innerWidth };
        });
        const inset = width <= 700 ? 28 : width * 0.065;
        assert.ok(Math.abs(geometry.left - inset) <= 1 && Math.abs(geometry.right - inset) <= 1);
        assert.ok(geometry.fits && geometry.height >= 44);
        assert.equal(geometry.gap, width <= 700 ? 12 : 20);
        await trigger.focus();
        await page.keyboard.press('Enter');
        await logout.waitFor();
        await screenshot(name, [trigger, page.locator('.archive-summary')]);
        await logout.focus();
        await page.keyboard.press('Escape');
        await page.locator('.harvj-session:not([open])').waitFor();
        assert.equal(await trigger.evaluate(el => document.activeElement === el), true);
      });
    }
    for (const { name, width, height } of viewports) {
      await step(name + '-birthday-evidence-route', async () => {
        await page.setViewportSize({ width, height });
        await page.goto(origin + '/resolution/293137?section=evidence');
        await page.getByText('8 matching observations', { exact: true }).waitFor();
        const checkbox = page.getByRole('checkbox', { name: /^Birthday/ });
        const release = page.locator('.resolution-release-evidence');
        const action = page.getByRole('button', { name: 'Resolve all 8 observations', exact: true });
        assert.equal(await checkbox.isChecked(), false);
        assert.equal(await action.count(), 0);
        assert.equal(await release.evaluate(el => el.open), false);
        assert.equal(await page.getByText('Proposed original release', { exact: true }).count(), 0);
        await checkbox.scrollIntoViewIfNeeded();
        await screenshot(name + '-recording-unselected', [trigger]);
        await checkbox.press('Space');
        await page.waitForURL(url => url.searchParams.has('candidate'));
        await action.waitFor();
        assert.equal(await action.isDisabled(), true);
        assert.equal(await checkbox.isChecked(), true);
        assert.equal(await checkbox.evaluate(el => getComputedStyle(el).backgroundColor), 'rgb(23, 24, 23)');
        assert.equal(await release.evaluate(el => el.open), false);
        assert.ok(await action.evaluate(el => el.getBoundingClientRect().top <
          document.querySelector('.resolution-release-evidence').getBoundingClientRect().top));
        await checkbox.scrollIntoViewIfNeeded();
        await screenshot(name + '-recording-selected', [trigger]);
        await action.scrollIntoViewIfNeeded();
        await screenshot(name + '-confirmation-preview', [trigger]);
        await release.locator(':scope > summary').click();
        const uk = release.getByText(/Leisure · August 27, 1991/).first();
        await uk.waitFor();
        await release.getByText(/Leisure · September 24, 1991/).first().waitFor();
        await release.getByText(/Leisure · September 20, 1991/).first().waitFor();
        await release.getByText(/Disputed source · August 26, 1991/).waitFor();
        await release.getByText(/She.s So High · October/).first().waitFor();
        assert.equal(await release.locator('details[open]').count(), 0);
        await screenshot(name + '-release-evidence-expanded', [trigger]);
        assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true);
      });
    }
    await step('admit-album-with-configurations-and-singles', async () => {
      await page.goto(origin + '/resolution/293137?section=evidence');
      await page.getByRole('checkbox', { name: /^Birthday/ }).check();
      await page.getByRole('button', { name: 'Resolve all 8 observations', exact: true }).waitFor();
      const release = page.locator('.resolution-release-evidence');
      await release.locator(':scope > summary').click();
      for (const date of ['August 27, 1991', 'September 24, 1991']) {
        const summary = release.locator('summary').filter({ hasText: 'Leisure · ' + date });
        await summary.click();
        await summary.locator('..').getByRole('checkbox', { name: 'Select configuration' }).check();
      }
      const uk = release.locator('summary').filter({ hasText: 'Leisure · August 27, 1991' }).locator('..');
      await uk.getByRole('radio', { name: 'Use as the admitted base and my preferred configuration' }).check();
      for (const program of [/She.s So High · October/, /There.s No Other Way · April/, /Bang · July/]) {
        const summary = release.locator('summary').filter({ hasText: program });
        await summary.click();
        await summary.locator('..').getByRole('checkbox', { name: 'Select independent release' }).check();
      }
      await page.getByText(/Admit one canonical album using the preferred configuration as its base/).waitFor();
      const response = page.waitForResponse(item => item.url() === origin + '/resolution/293137/decide' &&
        item.request().method() === 'POST' && item.status() === 303);
      await page.getByRole('button', { name: 'Resolve all 8 observations', exact: true }).click();
      await response;
      await page.getByText('Recording and release decisions saved.', { exact: true }).waitFor();
      await page.goto(origin + '/artists');
      await page.getByRole('link', { name: 'Blur', exact: true }).click();
      const ranked = page.locator('#artist-releases');
      const album = ranked.getByRole('link', { name: 'Leisure', exact: true });
      await album.waitFor();
      const first = ranked.locator('tbody tr').first();
      assert.match(await first.innerText(), /Leisure/);
      assert.match(await first.innerText(), /8 plays/);
      assert.equal(await ranked.locator('tbody tr').count(), 4);
      for (const { name, width, height } of viewports) {
        await page.setViewportSize({ width, height });
        await ranked.scrollIntoViewIfNeeded();
        await screenshot(name + '-artist-ranked-leisure', [trigger]);
      }
      await album.click();
      await page.getByText('8 distinct resolved observations', { exact: false }).first().waitFor();
      await page.locator('summary').filter({ hasText: 'Compare release configurations' }).click();
      await page.locator('summary').filter({ hasText: 'GB · 1991-08-27' }).filter({ hasText: '(preferred)' }).waitFor();
      await page.locator('summary').filter({ hasText: 'US · 1991-09-24' }).waitFor();
    });
    if (env.MUZEUM_BROWSER_PERFORMANCE === '1') {
      await step('performance-samples', () => measure({ page, origin, viewports, screenshot, trigger, logout }));
      return;
    }
    async function verifyTracklist(list, title, position, count) {
      await list.locator('li').first().waitFor();
      assert.deepEqual(await list.locator('li > span:first-child').allTextContents(),
        Array.from({ length: count }, (_, index) => String(index + 1)));
      const highlighted = list.locator('li.review-track-match');
      assert.equal(await highlighted.count(), 1);
      assert.match(await highlighted.innerText(), new RegExp(title));
      assert.equal(await highlighted.locator('span').first().textContent(), String(position));
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true);
    }

    await step('tithe-original-publications', async () => {
      for (const { name, width, height } of viewports) {
        await page.setViewportSize({ width, height });
        for (const colorScheme of ['light', 'dark']) {
          await page.emulateMedia({ colorScheme });
          await page.goto(origin + '/resolution/293231');
          const additions = page.getByRole('group', { name: 'Additional recordings', exact: true });
          const related = page.getByRole('group', { name: 'Related original release' });
          await verifyTracklist(page.locator('[aria-label="Original release"] .review-tracks'), 'Tithe', 1, 12);
          assert.equal(await related.locator('ol li').count(), 4);
          const choices = additions.getByRole('checkbox');
          assert.equal(await choices.count(), 3);
          assert.equal(await additions.locator('input:checked').count(), 0);
          for (const group of [related, additions]) {
            assert.equal(await group.evaluate(el => getComputedStyle(el).borderTopWidth), '0px');
            for (const row of await group.locator('.publication-admission-row').all()) {
              assert.equal(await row.evaluate(el => {
                const [input, title, metadata] = el.children;
                const mark = input.getBoundingClientRect();
                const heading = title.getBoundingClientRect();
                const details = metadata.getBoundingClientRect();
                return mark.right < heading.left && mark.top >= heading.top &&
                  mark.top < heading.top + 6 && Math.abs(details.left - heading.left) < 1 &&
                  details.top >= heading.bottom - 1;
              }), true);
            }
          }
          await choices.first().focus();
          assert.equal(await choices.first().evaluate(el => el.matches(':focus-visible') &&
            getComputedStyle(el).outlineStyle !== 'none'), true);
          await page.keyboard.press('Space');
          assert.equal(await choices.first().isChecked(), true);
          assert.equal(await choices.first().evaluate(el => getComputedStyle(el).backgroundColor), 'rgb(23, 24, 23)');
          await choices.nth(1).check();
          await choices.nth(2).check();
          await related.getByRole('checkbox').check();
          assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true);
          await related.scrollIntoViewIfNeeded();
          await screenshot(name + '-tithe-related-' + colorScheme, [trigger]);
          await additions.scrollIntoViewIfNeeded();
          await screenshot(name + '-tithe-admission-' + colorScheme, [trigger]);
        }
      }
      await page.getByRole('button', { name: /Resolve all 22/ }).click();
      await page.getByText('Recording decision saved.', { exact: true }).waitFor();
      await page.getByRole('link', { name: 'There Are Rules', exact: true }).first().click();
      await page.waitForURL(/\/releases\/\d+$/);
      const rows = page.locator('.additional-track-table tbody tr');
      await rows.first().waitFor();
      assert.equal(await rows.count(), 3);
      assert.match(await rows.last().innerText(), /Neverending[\s\S]*January 21, 2021/);
      assert.equal(await rows.locator('input:checked').count(), 0);
      const walk = rows.filter({ hasText: /Walk .* With Grace/i });
      const past = rows.filter({ hasText: 'Past Is Past' });
      const tithe = page.locator('.release-tracks').first().locator('tbody tr').filter({ hasText: 'Tithe' });
      const scale = row => row.locator('.listening-bar').getAttribute('data-listening-scale-percent-value').then(Number);
      const chart = plays => page.getByText(new RegExp('·\\s+' + plays + ' distinct resolved observations')).waitFor();
      const preference = response => new URL(response.url()).pathname.endsWith('/track_listening') && response.status() === 303;
      const toggle = async (row, checked, plays) => {
        await Promise.all([page.waitForResponse(preference), row.getByRole('checkbox').click()]);
        await row.getByRole('checkbox', { checked }).waitFor();
        await chart(plays);
      };

      await chart(22);
      assert.equal(await scale(tithe), 100);
      assert.equal(await scale(walk), 100);
      assert.equal(await scale(past), 100);
      assert.equal(await rows.last().locator('.listening-bar').count(), 0);
      assert.equal(await walk.locator('[data-listening-excluded]').count(), 1);
      await toggle(walk, true, 33);
      assert.equal(await scale(tithe), 100);
      assert.equal(await scale(walk), 50);
      assert.equal(await scale(past), 100);
      assert.equal(await walk.locator('[data-listening-excluded]').count(), 0);
      await toggle(past, true, 63);
      assert.ok(Math.abs(await scale(tithe) - 100 * 22 / 30) < .01);
      assert.ok(Math.abs(await scale(walk) - 100 * 11 / 30) < .01);
      assert.equal(await scale(past), 100);
      await toggle(past, false, 33);
      assert.equal(await scale(tithe), 100);
      assert.equal(await scale(walk), 50);
      await page.reload();
      await walk.getByRole('checkbox', { checked: true }).waitFor();
      await chart(33);

      for (const { name, width, height } of viewports) {
        await page.setViewportSize({ width, height });
        for (const colorScheme of ['light', 'dark']) {
          await page.emulateMedia({ colorScheme });
          await rows.first().scrollIntoViewIfNeeded();
          const columnsAligned = await page.locator('.release-tracks').first().locator('th.track-play-count').evaluate(el => {
            const original = el.getBoundingClientRect();
            const additional = document.querySelector('.additional-track-table th.track-play-count').getBoundingClientRect();
            return Math.abs(original.x - additional.x) < 1 && Math.abs(original.width - additional.width) < 1;
          });
          assert.equal(columnsAligned, true);
          assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true);
          await screenshot(name + '-tithe-canonical-' + colorScheme, [trigger]);
        }
      }
      await toggle(walk, false, 22);
      assert.equal(await scale(walk), 100);
      assert.equal(await walk.locator('[data-listening-excluded]').count(), 1);
      await page.reload();
      await walk.getByRole('checkbox', { checked: false }).waitFor();
      await chart(22);
      await walk.scrollIntoViewIfNeeded();
      await screenshot('mobile-tithe-excluded-bar', [trigger]);
      await page.emulateMedia({ colorScheme: 'light' });
    });

    await step('complete-midwest-princess-tracklists', async () => {
      for (const { name, width, height } of viewports) {
        await page.setViewportSize({ width, height });
        await page.goto(origin + '/resolution/293212');
        const original = page.getByRole('region', { name: 'Original release', exact: true });
        const tracklist = original.locator('.release-proposal-tracklist:visible .review-tracks');
        await verifyTracklist(tracklist, 'HOT TO GO!', 7, 14);
        assert.equal(await original.locator('.release-proposal-tracklist:visible').count(), 1);
        assert.equal(await page.locator('input[type="radio"][name="construct_release"]').count(), 0);
        assert.doesNotMatch(await tracklist.innerText(), /\b(?:clean|explicit)\b/i);
        assert.equal(await tracklist.locator('li').filter({ hasText: 'Pink Pony Club' }).locator('span').first().textContent(), '11');
        await tracklist.locator('.review-track-match').scrollIntoViewIfNeeded();
        await screenshot(name + '-midwest-princess-tracklist', [trigger]);

        const sources = original.locator('.release-configuration-sources');
        await sources.getByText('17 verified MusicBrainz sources').click();
        assert.equal(await sources.getByRole('link', { name: /^MusicBrainz release / }).count(), 17);
        const variants = sources.getByText('Different source recording IDs');
        assert.equal(await variants.count(), 2);
        await variants.first().click();
        assert.equal(await sources.locator('details[open] a[href*="/recording/"]').count(), 4);
        await variants.first().scrollIntoViewIfNeeded();
        await screenshot(name + '-midwest-princess-source-ids', [trigger]);
      }
    });
    for (const [id, title, recordingId, count] of [
      [293209, 'Crash', '5639cdb3-7f91-4a04-bf16-b536ff7c040e', 19],
      [293210, 'Heartland', 'a79f2c69-4372-4ac3-a357-8b52764a3373', 4],
    ]) {
      await step('resolve-release-backed-' + title.toLowerCase(), async () => {
        const path = '/resolution/' + id;
        const action = page.locator('#recording-resolution-confirmation').getByRole('button', { name: 'Resolve all ' + count });
        if (title === 'Crash') await page.goto(origin + '/archive?q=Crash&resolution=unresolved');
        else {
          await page.getByRole('searchbox', { name: 'Search plays' }).fill('Heartland');
          await page.getByRole('button', { name: 'Search', exact: true }).click();
        }
        const playLink = page.locator('#archive-play-' + id + ' .play-recording a[data-plays-review]');
        await playLink.click();
        await page.waitForURL(url => url.pathname === path);
        const reviewUrl = new URL(page.url());
        reviewUrl.searchParams.set('candidate', recordingId);
        await page.goto(reviewUrl.href);
        for (const { name, width, height } of viewports) {
          await page.setViewportSize({ width, height });
          await action.waitFor();
          await verifyTracklist(page.locator('[aria-label="Original release"] .review-tracks'), title,
            title === 'Crash' ? 1 : 2, title === 'Crash' ? 12 : 11);
          if (title === 'Heartland') {
            await page.getByText('Retried release verification for 1 recording.', { exact: false }).waitFor();
          }
          await page.getByText('Admit 1 new release', { exact: false }).first().waitFor();
          const releaseTitle = page.locator('.resolution-release-title').first();
          const expectedTitle = title === 'Crash' ? 'CRASH · Charli xcx' : 'Jeopardy · The Sound';
          assert.equal(await releaseTitle.textContent(), expectedTitle);
          const recordingFont = await page.locator('.review-heading h1').evaluate(el => getComputedStyle(el).fontFamily);
          assert.equal(await releaseTitle.evaluate(el => getComputedStyle(el).fontFamily), recordingFont);
          if (title === 'Heartland') {
            for (const colorScheme of ['light', 'dark']) {
              await page.emulateMedia({ colorScheme });
              await releaseTitle.scrollIntoViewIfNeeded();
              await screenshot(name + '-heartland-heading-' + colorScheme, [trigger]);
            }
            await page.emulateMedia({ colorScheme: 'light' });
          }
          assert.equal(await page.locator('input[type="radio"][name="construct_release"]').count(), 0);
          const sources = page.locator('.release-configuration-sources').first();
          const expectedSources = title === 'Crash' ? 16 : 2;
          await sources.locator('summary').getByText(expectedSources + ' verified MusicBrainz source', { exact: false }).waitFor();
          await sources.locator('summary').click();
          assert.equal(await sources.getByRole('link').count(), expectedSources);
          assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true);
          await sources.locator('summary').click();
          await action.scrollIntoViewIfNeeded();
          await screenshot(name + '-release-backed-' + title.toLowerCase(), [trigger]);
        }
        if (title === 'Crash') {
          let send;
          const gate = new Promise(resolve => { send = resolve; });
          await page.route(url => url.pathname === path + '/decide', async route => {
            await gate;
            await route.continue();
          }, { times: 1 });
          await action.focus();
          await page.keyboard.press('Enter');
          try {
            const pending = page.locator('#recording-resolution-confirmation .resolution-primary:disabled');
            await pending.waitFor();
            assert.match(await pending.innerText(), /Saving…/);
            assert.equal(await page.getByText('Recording decision saved.', { exact: true }).count(), 0);
            await screenshot('resolve-pending', [trigger]);
          } finally {
            send();
          }
        } else {
          await action.click();
        }
        await page.waitForURL(url => url.pathname === '/archive' && url.searchParams.get('restore') === 'resolved');
        await page.getByText('Recording decision saved.', { exact: true }).waitFor();
        assert.equal(await page.getByRole('searchbox', { name: 'Search plays' }).inputValue(), title);
        assert.equal(await page.getByRole('button', { name: 'Unresolved only' }).getAttribute('aria-pressed'), 'true');
        assert.equal(await page.locator('#archive-play-' + id).count(), 0);
      });
    }
    await step('consecutive-plays-resolutions-preserve-assignments', async () => {
      await page.getByRole('button', { name: 'Unresolved only' }).click();
      await page.waitForURL(url => url.searchParams.get('resolution') === 'all');
      for (const [id, title, count] of [[293209, 'Crash', 19], [293210, 'Heartland', 4]]) {
        await page.goto(origin + '/resolution/' + id + '?section=observations');
        const table = page.getByRole('table', { name: 'Matching observations' });
        assert.equal(await table.getByRole('link', { name: title, exact: true }).count(), count);
      }
    });
    await step('same-title-observation-remains-ambiguous', async () => {
      await page.goto(origin + '/resolution/293200?section=evidence');
      await page.getByText('Competing recording identities are possible.', { exact: false }).waitFor();
      assert.equal(await page.locator('input[name=candidate]:checked').count(), 0);
      assert.equal(await page.locator('#recording-resolution-confirmation').count(), 0);
      const choices = page.locator('.resolution-choices').first();
      await choices.scrollIntoViewIfNeeded();
      await screenshot('mobile-ambiguous-recordings', [trigger]);
      await page.goto(origin + '/archive');
    });
    await step('refresh-investigation-acknowledges-and-queues', async () => {
      const endpoint = origin + '/resolution/293200/investigate';
      let releaseRequest;
      const pending = new Promise(resolve => { releaseRequest = resolve; });
      const hold = async route => {
        await pending;
        await route.fallback();
      };
      await page.route(endpoint, hold);
      try {
        await page.goto(origin + '/resolution/293200');
        await page.getByRole('button', { name: 'Refresh investigation', exact: true }).press('Enter');
        const submitting = page.getByRole('button', { name: 'Requesting investigation…', exact: true });
        await submitting.waitFor();
        assert.ok(await submitting.isDisabled());
        await screenshot('mobile-refresh-investigation-pending', [trigger]);
      } finally {
        releaseRequest();
      }
      await page.getByText('Investigation requested. Progress appears below.', { exact: true }).waitFor();
      await page.locator('turbo-cable-stream-source').first().waitFor({ state: 'attached' });
      await page.unroute(endpoint, hold);
    });
    await step('additional-recording-admission-and-preference', async () => {
      await page.goto(origin + '/releases?q=Songs%3A+Ohia');
      await page.getByRole('link', { name: 'Songs: Ohia', exact: true }).first().click();
      await page.waitForURL(/\/releases\/\d+$/);
      const reviewLink = page.getByRole('link', { name: 'Review edition evidence in Resolution' });
      await reviewLink.waitFor();
      assert.equal(await page.getByText('Greenbrier', { exact: true }).count(), 0);
      for (const { name, width, height } of viewports) {
        await page.setViewportSize({ width, height });
        await reviewLink.scrollIntoViewIfNeeded();
        await screenshot(name + '-songs-ohia-before-admission', [trigger]);
      }
      await reviewLink.click();
      await page.waitForURL(/\/resolution\/releases\/\d+\/edition-evidence$/);
      await page.getByRole('checkbox', { name: 'Greenbrier', exact: true }).check();
      await page.getByRole('button', { name: 'Admit selected' }).click();
      const checkbox = page.getByRole('checkbox', { name: 'Count Greenbrier in release listening totals' });
      await checkbox.waitFor();
      assert.equal(await checkbox.isChecked(), false);
      const savedPreference = response => new URL(response.url()).pathname.endsWith('/track_listening') && response.status() === 303;
      await checkbox.focus();
      await Promise.all([page.waitForResponse(savedPreference), page.keyboard.press('Space')]);
      await page.getByRole('checkbox', { name: 'Count Greenbrier in release listening totals', checked: true }).waitFor();
      for (const { name, width, height } of viewports) {
        await page.setViewportSize({ width, height });
        await page.reload();
        await page.getByRole('checkbox', { name: 'Count Greenbrier in release listening totals', checked: true }).waitFor();
        const section = page.getByRole('region', { name: 'Additional recordings' });
        await section.getByRole('link', { name: 'Greenbrier', exact: true }).waitFor();
        await section.scrollIntoViewIfNeeded();
        assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true);
        await screenshot(name + '-greenbrier-membership', [trigger]);
      }
      await Promise.all([page.waitForResponse(savedPreference), checkbox.click()]);
      await page.goto(origin + '/archive');
      await summaryLink.waitFor();
    });
    await step('success-keeps-timeline-and-original-recording-visible', async () => {
      for (const { name, width, height } of viewports) {
        await page.setViewportSize({ width, height });
        await page.goto(origin + '/resolution/293232?candidate=c30a1f91-eba5-4672-8a4e-cd97ab7b7753');
        const timeline = page.getByRole('status', { name: 'Investigation progress' });
        await timeline.locator('[aria-current=true]').filter({ hasText: 'Investigation Complete' }).waitFor();
        assert.equal(await timeline.locator('li').count(), 5);
        assert.match(await page.locator('.resolution-choice[aria-current]').getAttribute('href'), /c30a1f91/);
        const original = page.locator('.resolution-choices').first().getByRole('link', { name: /Verified original.*Interpol.*Track 1/ });
        await original.waitFor();
        await page.getByRole('region', { name: 'Review recording equivalence' }).waitFor();
        await screenshot(name + '-success-verified-alternative', [trigger]);
        await original.press('Enter');
        const tracklist = page.locator('.resolution-context .review-tracks');
        await tracklist.locator('li.review-track-match').waitFor();
        assert.equal(await tracklist.locator('li').count(), 10);
        assert.ok((await tracklist.locator('li').first().innerText()).includes('Success'));
        assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
        await screenshot(name + '-success-original-tracklist', [trigger]);
      }
    });
    await step('explicit-success-equivalence-admits-one-original-reference', async () => {
      for (const { name, width, height } of viewports) {
        await page.setViewportSize({ width, height });
        await page.goto(origin + '/resolution/293232?candidate=c30a1f91-eba5-4672-8a4e-cd97ab7b7753');
        const review = page.getByRole('region', { name: 'Review recording equivalence' });
        await review.getByRole('link', { name: /Review linking this recording to track 1/ }).press('Enter');
        const confirm = page.getByRole('checkbox', { name: /Link the selected source recording/ });
        await confirm.waitFor();
        assert.equal(await confirm.isChecked(), false);
        assert.equal(await page.locator('.resolution-context ol li').count(), 10);
        assert.equal(await page.locator('.resolution-context li.review-track-match').count(), 1);
        assert.equal(await page.getByRole('checkbox', { name: 'Gavilan', exact: true }).isChecked(), false);
        await screenshot(name + '-success-equivalence', [trigger]);
      }
      await page.getByRole('checkbox', { name: /Link the selected source recording/ }).check();
      await page.getByRole('button', { name: 'Resolve all 2', exact: true }).click();
      await page.getByText('Recording decision saved.', { exact: true }).waitFor();
      await page.goto(origin + '/resolution/293232?section=observations');
      assert.equal(await page.getByRole('table', { name: 'Matching observations' }).getByRole('link', { name: 'Success', exact: true }).count(), 2);
    });
    await step('retained-iron-man-paranoid-program', async () => {
      for (const { name, width, height } of viewports) {
        await page.setViewportSize({ width, height });
        await page.goto(origin + '/resolution/293207?candidate=a15e2d0a-efcb-4f4f-ad54-22a4879bbcf9');
        const tracks = page.locator('.resolution-context .review-tracks li');
        await tracks.nth(7).waitFor();
        assert.equal(await tracks.count(), 8);
        assert.match(await tracks.nth(3).innerText(), /Iron Man/);
        assert.match(await tracks.nth(3).getAttribute('class'), /review-track-match/);
        await screenshot(name + '-paranoid-iron-man', [trigger]);
      }
    });
    await step('review-interpol-history-without-admission', async () => {
      await page.goto(origin + '/releases');
      await page.getByRole('link', { name: 'Interpol', exact: true }).first().click();
      await page.getByRole('button', { name: 'Investigate release history' }).click();
      await page.getByRole('heading', { name: 'Interpol · Release investigation' }).waitFor();
      for (const { name, width, height } of viewports) {
        await page.setViewportSize({ width, height });
        const gavilan = page.getByRole('checkbox', { name: 'Gavilan', exact: true });
        const crimewaves = page.getByRole('checkbox', { name: 'Crimewaves', exact: true });
        assert.equal(await gavilan.isChecked(), false);
        assert.equal(await crimewaves.count(), 1);
        assert.equal(await page.getByRole('button', { name: 'Admit selected' }).isDisabled(), true);
        await gavilan.check();
        assert.equal(await page.getByRole('button', { name: 'Admit selected' }).isEnabled(), true);
        await gavilan.uncheck();
        assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
        for (const theme of ['light', 'dark']) {
          await page.evaluate(value => document.documentElement.setAttribute('data-appearance', value), theme);
          await screenshot(name + '-interpol-edition-evidence-' + theme, [trigger]);
        }
      }
    });
    await step('exclude-one-play-with-cancel-and-filter-preservation', async () => {
      for (const { name, width, height } of viewports) {
        await page.setViewportSize({ width, height });
        await page.emulateMedia({ colorScheme: name === 'desktop' ? 'light' : 'dark' });
        await page.goto(origin + '/archive?q=Disposable+play+removal');
        await page.getByRole('searchbox', { name: 'Search plays' }).waitFor();
        assert.equal(await page.getByRole('heading', { name: 'Plays', exact: true }).count(), 0);
        const rows = page.locator('.play-row');
        assert.equal(await rows.count(), 2);
        const trash = rows.first().getByRole('button', { name: 'Remove play of Disposable play removal' });
        if (name === 'desktop') {
          assert.equal(await trash.evaluate(el => getComputedStyle(el).opacity), '0');
          await rows.first().hover();
          assert.equal(await trash.evaluate(el => getComputedStyle(el).opacity), '1');
          await page.locator('.plays-controls').hover();
          await trash.focus();
          assert.equal(await trash.evaluate(el => getComputedStyle(el).opacity), '1');
          await trash.press('Enter');
        } else {
          assert.equal(await trash.evaluate(el => getComputedStyle(el).opacity), '1');
          await trash.click();
        }
        const dialog = page.getByRole('dialog', { name: 'Remove this play?' });
        await dialog.waitFor();
        assert.ok((await dialog.innerText()).includes('Disposable artist'));
        assert.ok(await dialog.locator('time').getAttribute('datetime'));
        await screenshot(name + '-remove-play-confirmation', [trigger]);
        await dialog.getByRole('button', { name: 'Cancel', exact: true }).click();
        assert.equal(await rows.count(), 2);
        await screenshot(name + '-play-trash', [trigger]);
      }
      await page.getByRole('button', { name: 'Remove play of Disposable play removal' }).first().click();
      await page.getByRole('button', { name: 'Remove play', exact: true }).click();
      await page.getByText('One play removed from your listening history.', { exact: true }).waitFor();
      assert.equal(await page.locator('.play-row').count(), 1);
      assert.equal(new URL(page.url()).searchParams.get('q'), 'Disposable play removal');
      await page.goto(origin + '/archive/summary');
      assert.equal(await page.locator('.archive-summary .stat').filter({ hasText: 'Included plays' }).locator('strong').textContent(),
        env.MUZEUM_BROWSER_PERFORMANCE === '1' ? '168' : '166');
    });
    await step('plays-scrolls-with-the-page-and-preserves-position', async () => {
      for (const { name, width, height } of viewports) {
        await page.setViewportSize({ width, height });
        await page.goto(origin + '/archive?q=a');
        const table = page.locator('.table-scroll').filter({ has: page.locator('.archive-plays') });
        await table.locator('.play-row').nth(49).waitFor();
        await table.locator('.listening-day').first().waitFor();
        for (const theme of ['light', 'dark']) {
          await page.evaluate(value => document.documentElement.setAttribute('data-appearance', value), theme);
          const metrics = await table.evaluate(el => {
            el.scrollTop = 10;
            return {
              x: getComputedStyle(el).overflowX, y: getComputedStyle(el).overflowY,
              height: el.clientHeight, scrollTop: el.scrollTop, pageHeight: document.scrollingElement.scrollHeight,
              width: el.clientWidth, scrollWidth: el.scrollWidth, pageWidth: document.documentElement.scrollWidth,
            };
          });
          assert.deepEqual([metrics.x, metrics.y, metrics.scrollTop], ['visible', 'visible', 0]);
          assert.ok(metrics.height > height && metrics.pageHeight >= metrics.height);
          assert.ok(metrics.scrollWidth <= metrics.width && metrics.pageWidth <= width);
          await table.locator('.play-row').nth(12).evaluate(el => el.scrollIntoView({ block: 'center' }));
          assert.ok(await page.evaluate(() => window.scrollY > 0));
          await screenshot(name + '-plays-page-scroll-' + theme, [trigger]);
        }
      }

      await page.getByRole('link', { name: 'Older plays', exact: true }).click();
      await page.waitForURL(url => url.searchParams.has('before'));
      const beforeURL = new URL(page.url());
      assert.equal(beforeURL.searchParams.get('q'), 'a');
      const rows = page.locator('.play-row');
      await rows.nth(12).waitFor();
      const row = rows.nth(12);
      const play = await row.locator('.table-time a').getAttribute('href');
      await row.evaluate(el => el.scrollIntoView({ block: 'center' }));
      await row.locator('.play-trash').click();
      const position = await page.evaluate(() => window.scrollY);
      assert.ok(position > 0);
      await page.getByRole('button', { name: 'Remove play', exact: true }).click();
      await page.getByText('One play removed from your listening history.', { exact: true }).waitFor();
      assert.equal(page.url(), beforeURL.href);
      assert.equal(await page.evaluate(() => window.scrollY), position);
      assert.equal(await page.locator(`.play-row .table-time a[href="${play}"]`).count(), 0);
      assert.ok(await page.locator('.listening-day').count() > 0);
    });
    await step('plays-date-filter-and-investigation-return', async () => {
      for (const { name, width, height } of viewports) {
        await page.setViewportSize({ width, height });
        await page.emulateMedia({ colorScheme: name === 'desktop' ? 'light' : 'dark' });
        await page.goto(origin + '/archive?q=a');
        const previous = page.getByRole('link', { name: 'Previous listening day', exact: true });
        await previous.waitFor();
        const target = new URL(await previous.getAttribute('href'), origin);
        await previous.click();
        await page.waitForURL(url => url.searchParams.get('date') === target.searchParams.get('date'));
        const selectedDate = await page.getByLabel('Listening date').inputValue();
        assert.equal(selectedDate, target.searchParams.get('date'));
        const filter = page.getByRole('button', { name: 'Unresolved only' });
        await filter.click();
        await page.waitForURL(url => url.searchParams.get('resolution') === 'unresolved');
        assert.equal(await filter.getAttribute('aria-pressed'), 'true');
        assert.equal(await page.getByRole('searchbox', { name: 'Search plays' }).inputValue(), 'a');
        assert.equal(await page.getByLabel('Listening date').inputValue(), selectedDate);
        assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true);
        const toolbar = await page.locator('.plays-controls').evaluate(el => {
          const search = el.querySelector('input[type=search]').getBoundingClientRect();
          const date = el.querySelector('input[type=date]').getBoundingClientRect();
          const filter = el.querySelector('.plays-resolution-toggle').getBoundingClientRect();
          return { overflow: el.scrollWidth > el.clientWidth, searchLeft: search.left,
            oneRow: Math.abs(search.top - date.top) < 2, dateRight: date.right, filterRight: filter.right };
        });
        assert.equal(toolbar.overflow, false);
        assert.ok(toolbar.filterRight >= toolbar.dateRight);
        if (name === 'desktop') assert.equal(toolbar.oneRow, true);
        await screenshot(name + '-plays-date-and-unresolved', [trigger]);
        const investigation = page.locator('.play-row .play-recording a[data-plays-review]').first();
        await investigation.click();
        await page.getByRole('link', { name: 'Back to Plays', exact: true }).click();
        await page.waitForURL(url => url.pathname === '/archive' && url.searchParams.has('restore'));
        assert.equal(await filter.getAttribute('aria-pressed'), 'true');
        assert.equal(await page.getByLabel('Listening date').inputValue(), selectedDate);
        await page.getByRole('link', { name: 'Artists', exact: true }).click();
        await page.getByRole('link', { name: 'Plays', exact: true }).click();
        await filter.waitFor();
        assert.equal(await filter.getAttribute('aria-pressed'), 'true');
        await filter.click();
        await page.waitForURL(url => url.searchParams.get('resolution') === 'all');
      }
    });
    await step('logout-and-private-boundary', async () => {
      await page.goto(origin + '/releases');
      await page.waitForLoadState('networkidle');
      const disclosure = page.locator('.harvj-session');
      if (!(await disclosure.evaluate(el => el.open))) await trigger.click();
      await logout.waitFor();
      await Promise.all([page.waitForURL(origin + '/', { waitUntil: 'load' }), logout.click()]);
      const remainingSessions = Number(execFileSync('psql', [
        '-XAt', 'postgresql://127.0.0.1:55435/muzeum_browser_acceptance',
        '-c', 'SELECT count(*) FROM sessions WHERE expires_at > now()'
      ], { encoding: 'utf8' }).trim());
      assert.equal(remainingSessions, 0);
      await login.waitFor();
      for (const path of ['/archive', '/archive/summary']) {
        const response = await page.evaluate(async url => {
          const result = await fetch(url, { headers: { 'X-Requested-With': 'XMLHttpRequest' } });
          return { pathname: new URL(result.url).pathname, body: await result.text() };
        }, path);
        assert.equal(response.pathname, '/');
        assert.doesNotMatch(response.body, /Harbor Lights \(reported\)|class="archive-summary"/);
      }
    });
  },
});
