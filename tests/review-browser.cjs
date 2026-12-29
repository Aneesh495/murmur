const assert = require('node:assert/strict');
const path = require('node:path');
const { createRequire } = require('node:module');
const { pathToFileURL } = require('node:url');
const { chromium } = createRequire(path.resolve(
  process.env.PLAYWRIGHT_ROOT || __dirname, 'package.json'
))('playwright');

async function check() {
  const review = pathToFileURL(path.resolve(process.argv[2] || 'build/demo/review/review.html'));
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM || undefined });
  try {
    const page = await browser.newPage({ viewport: { width: 390, height: 820 } });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.goto(review.href);
    await page.locator('#selection-start').fill('');
    await page.locator('#selection-end').fill('0.5');
    await page.locator('#set-selection').click();
    assert.equal(await page.locator('#selection').textContent(), 'No selection');
    assert.equal(await page.locator('#patch').isDisabled(), true);
    assert.match(await page.locator('#selection-status').textContent(), /Enter a positive range/);
    await page.locator('#selection-start').fill('0');
    await page.locator('#set-selection').click();
    assert.equal(await page.locator('#selection').textContent(), '00:00.000 / 00:00.500');
    assert.equal(await page.locator('#patch').isEnabled(), true);
    assert.equal(await page.locator('#range-provenance').isVisible(), true);
    const rate = await page.locator('#review-data').evaluate(el => JSON.parse(el.textContent).plan.rate);
    assert.match(await page.locator('#range-frame-summary').textContent(), /contributing clips/);
    assert.equal(await page.locator('#range-command').textContent(), `murmur explain-range edit.mur 0 ${rate/2}`);
    assert.ok(await page.locator('#range-source-summary li').count() > 0);
    await page.locator('#selection-start').fill('0.1');
    await page.locator('#selection-end').fill('0.5');
    await page.locator('#set-selection').click();
    await page.locator('#loop').click();
    await page.waitForFunction(() => Math.abs(document.querySelector('#audio').currentTime - 0.1) < 0.001);
    assert.equal(await page.locator('#loop').getAttribute('aria-pressed'), 'true');
    await page.locator('#reset').click();
    assert.equal(await page.locator('#selection').textContent(), 'No selection');
    assert.equal(await page.locator('#selection-start').inputValue(), '');
    assert.equal(await page.locator('#selection-end').inputValue(), '');
    assert.equal(await page.locator('#patch').isDisabled(), true);
    assert.equal(await page.locator('#selection-status').textContent(), '');
    assert.equal(await page.locator('#range-provenance').isVisible(), false);
    await page.locator('#selection-start').fill('0.1');
    await page.locator('#selection-end').fill('0.5');
    await page.locator('#set-selection').click();
    const wave = page.locator('#wave');
    await wave.scrollIntoViewIfNeeded();
    const rect = await wave.boundingBox();
    assert.ok(rect && rect.width > 0 && rect.height > 0);
    await page.evaluate(() => {
      const wave = document.querySelector('#wave');
      wave.addEventListener('pointerdown', event => {
        wave.dataset.testPointerId = String(event.pointerId);
      }, {once: true});
    });
    await page.keyboard.down('Shift');
    await page.mouse.move(rect.x + rect.width * 0.45, rect.y + rect.height / 2);
    await page.mouse.down();
    await page.mouse.move(rect.x + rect.width * 0.75, rect.y + rect.height / 2, { steps: 5 });
    assert.equal(await page.locator('#selection').textContent(), '00:00.100 / 00:00.500');
    await wave.evaluate(element => element.dispatchEvent(new PointerEvent('pointercancel', {
      pointerId: Number(element.dataset.testPointerId), bubbles: true,
    })));
    await page.mouse.up();
    await page.keyboard.up('Shift');
    assert.equal(await page.locator('#selection').textContent(), '00:00.100 / 00:00.500');
    assert.equal(await page.locator('#patch').isEnabled(), true);
    assert.deepEqual(errors, []);
    console.log('Rendered review bundle rejects blank start and accepts explicit zero.');
  } finally {
    await browser.close();
  }
}

check().catch(error => { console.error(error); process.exitCode = 1; });
