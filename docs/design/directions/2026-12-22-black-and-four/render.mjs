// Usage: PLAYWRIGHT=/path/to/node_modules/playwright node render.mjs
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
const { chromium } = createRequire(import.meta.url)(process.env.PLAYWRIGHT || 'playwright');
const at = (f) => fileURLToPath(new URL(f, import.meta.url));
const b = await chromium.launch(process.env.CHROME ? { executablePath: process.env.CHROME } : {});
const p = await b.newPage({ viewport: { width: 2140, height: 900 } });
await p.goto('file://' + at('board.html'));
await p.evaluate(() => document.fonts.ready);
const over = await p.evaluate(() => [...document.querySelectorAll('.ph,.fc,.mini,.btn,.sw')].filter((e) => e.scrollHeight > e.clientHeight + 1 || e.scrollWidth > e.clientWidth + 1).map((e) => e.className + ' ' + e.scrollHeight + '/' + e.clientHeight));
console.log('overflow', over);
await p.screenshot({ path: at('board.png'), fullPage: true });
await b.close();
