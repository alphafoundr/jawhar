// Render every screens/*.html to PNG with headless Chromium, and fail on layout overflow.
// Usage: PLAYWRIGHT=/path/to/node_modules/playwright node render.mjs
// (PLAYWRIGHT is optional when `playwright` resolves from this folder.)
import { createRequire } from 'node:module';
import { readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const require = createRequire(import.meta.url);
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const directions = ['paper-margin', 'cut-stone'];
const phone = { width: 390, height: 844 };

const browser = await chromium.launch();
let problems = 0;
const jobs = [];
for (const direction of directions) {
  const dir = join(here, direction, 'screens');
  for (const file of readdirSync(dir).filter((f) => f.endsWith('.html')).sort()) {
    jobs.push({ file: join(dir, file), sheet: file === 'sheet.html' });
  }
}
// Phone screens first: the sheets and the comparison embed their PNGs.
jobs.sort((a, b) => a.sheet - b.sheet);
jobs.push({ file: join(here, 'comparison.html'), sheet: true });

for (const job of jobs) {
  const context = await browser.newContext({
    viewport: job.sheet ? { width: 1680, height: 900 } : phone,
    deviceScaleFactor: job.sheet ? 1 : 2,
  });
  const page = await context.newPage();
  await page.goto(pathToFileURL(job.file).href);
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(150);
  if (!job.sheet) {
    const report = await page.evaluate(() => {
      const fonts = [...document.fonts].filter((f) => f.status === 'error').map((f) => f.family);
      const wide = [...document.querySelectorAll(".ql")].filter((l) => l.scrollWidth > l.clientWidth + 1).map((l) => l.dataset.line + ":" + l.scrollWidth + ">" + l.clientWidth);
      const out = [...document.querySelectorAll('[data-fit]')].filter((el) => {
        const r = el.getBoundingClientRect();
        return r.bottom > 844.5 || r.right > 390.5 || r.left < -0.5;
      }).map((el) => el.dataset.fit);
      const d = document.documentElement;
      return { fonts, wide, out, scrollW: d.scrollWidth, scrollH: d.scrollHeight };
    });
    const bad = report.fonts.length || report.wide.length || report.out.length || report.scrollW > 390 || report.scrollH > 844;
    if (bad) { problems += 1; console.log('PROBLEM', job.file.replace(here, '.'), JSON.stringify(report)); }
  }
  await page.screenshot({ path: job.file.replace(/\.html$/, '.png'), fullPage: job.sheet });
  await context.close();
}
await browser.close();
console.log(`${jobs.length} files rendered, ${problems} with layout problems`);
process.exit(problems ? 1 : 0);
