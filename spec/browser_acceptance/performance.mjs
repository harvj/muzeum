import assert from 'node:assert/strict';
import fs from 'node:fs';

export async function measure({ page, origin, viewports, screenshot, trigger, logout }) {
  const runs = [], resolves = [];
  let actionSample;
  await page.exposeFunction('recordMuzeumTiming', (key, value) => {
    if (actionSample) actionSample[key] = value;
  });
  await page.addInitScript(() => {
    window.muzeumMeasure = { lcp: null, longTasks: [], click: null, feedback: null };
    const observe = (type, callback) => {
      if (PerformanceObserver.supportedEntryTypes.includes(type)) {
        new PerformanceObserver(list => list.getEntries().forEach(callback)).observe({ type, buffered: true });
      }
    };
    observe('largest-contentful-paint', entry => { window.muzeumMeasure.lcp = entry.startTime; });
    observe('longtask', entry => { window.muzeumMeasure.longTasks.push(entry.duration); });
    document.addEventListener('click', async event => {
      const button = event.target.closest('.resolution-primary');
      if (!button) return;
      const data = window.muzeumMeasure;
      data.click = performance.now();
      window.recordMuzeumTiming("clickEpoch", performance.timeOrigin + data.click);
      const paint = () => {
        if (data.feedback === null && button.textContent.includes('Saving')) {
          data.feedback = performance.now() - data.click;
          window.recordMuzeumTiming("clickToFeedback", data.feedback);
        }
        if (data.feedback === null && button.isConnected) requestAnimationFrame(paint);
      };
      requestAnimationFrame(paint);
    }, true);
  });

  await page.goto(origin + '/artists');
  const artist = page.getByRole('link', { name: 'Blur', exact: true }).first();
  const artistPath = await artist.getAttribute('href');
  await page.goto(origin + artistPath);
  const releasePath = await page.getByRole('link', { name: 'Leisure', exact: true }).first().getAttribute('href');
  const recordingPath = await page.getByRole('link', { name: 'Birthday', exact: true }).first().getAttribute('href');
  const surfaces = [
    ['home', '/', 'main'], ['artist', artistPath, 'main table'], ['release', releasePath, '.release-tracks'],
    ['recording', recordingPath, 'main h1'], ['hot-to-go', '/resolution/293212', '.release-proposal-tracklist'],
    ['heartland', '/resolution/293210?candidate=a79f2c69-4372-4ac3-a357-8b52764a3373', '.release-proposal-tracklist'],
    ['crash', '/resolution/293209?candidate=5639cdb3-7f91-4a04-bf16-b536ff7c040e', '.release-proposal-tracklist'],
    ['incomplete', '/resolution/293299', '.review-heading']
  ];
  for (const { name, width, height } of viewports) {
    await page.setViewportSize({ width, height });
    for (const [surface, path, content] of surfaces) {
      for (let sample = 0; sample < 3; sample++) {
        await page.goto(origin + path, { waitUntil: 'commit' });
        await page.locator(content).first().waitFor();
        const visible = await page.evaluate(() => performance.now());
        const controls = page.locator('main button.resolution-primary:enabled, main button[type=submit]:enabled, main a[href]:visible');
        const controlsEnabled = await controls.count() ? await page.evaluate(() => performance.now()) : null;
        await page.waitForLoadState('load');
        await page.waitForTimeout(300);
        const result = await page.evaluate(() => {
          const nav = performance.getEntriesByType('navigation')[0];
          const slowRequests = performance.getEntriesByType('resource')
            .sort((left, right) => right.duration - left.duration).slice(0, 5)
            .map(entry => ({ path: new URL(entry.name).pathname, duration: entry.duration, bytes: entry.transferSize }));
          return { ttfb: nav.responseStart, domContentLoaded: nav.domContentLoadedEventEnd, load: nav.loadEventEnd,
            lcp: window.muzeumMeasure.lcp, longTasks: window.muzeumMeasure.longTasks, slowRequests,
            background: Boolean(document.querySelector('.site-art-background')?.complete) };
        });
        runs.push({ viewport: name, surface, sample, visible, controlsEnabled, ...result });
      }
    }
  }

  for (const [size, path] of [[19, surfaces[6][1]], [65, '/resolution/293212'], [1, '/resolution/293298']]) {
    await page.goto(origin + path);
    const action = page.locator('#recording-resolution-confirmation .resolution-primary');
    const request = page.waitForResponse(response => response.request().method() === 'POST' && new URL(response.url()).pathname.endsWith('/decide'));
    actionSample = { size, clickToFeedback: null };
    await action.click();
    const response = await request;
    await page.getByText('Recording decision saved.', { exact: true }).waitFor();
    const timing = response.request().timing();
    resolves.push({ ...actionSample, postDuration: timing.responseEnd,
      clickToRequest: timing.startTime + timing.requestStart - actionSample.clickEpoch,
      clickToCompletion: await page.evaluate(() => performance.timeOrigin + performance.now()) - actionSample.clickEpoch });
    actionSample = null;
    await screenshot('completed-resolve-' + size, [trigger]);
  }
  fs.writeFileSync('performance.json', JSON.stringify({ runs, resolves }, null, 2) + '\n', { mode: 0o600 });
  await trigger.click();
  await logout.click();
  await page.getByRole('link', { name: /^log in$/i }).waitFor();
  assert.equal(await page.locator('.harvj-session').count(), 0);
}
