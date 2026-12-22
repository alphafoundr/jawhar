// Compares pages copied to other Figma files with their source, before the source is deleted.
//
// Matching names and child counts is not enough. On 2026-12-19 the Apex Method split passed that
// check and still lost an icon on ten frames, the opacity of 16 paints and the colour of two
// captions. This compares every layer (paint, opacity, text, visibility) and renders every
// top-level frame from both files, then writes a receipt. hooks/figma-gate.mjs refuses to
// delete pages from the source file until the receipt has no open item.

import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';

const API = 'https://api.figma.com/v1';
const RENDER_MAX = 1200; // longest side of a render, in pixels
const CHANNEL_TOLERANCE = 24;
// A frame counts as changed at either limit. A lost 20 px icon is 154 pixels on its own card and
// 0.02% of a board, so one limit alone misses it.
const MIN_PIXELS = 300;
const MIN_SHARE = 0.0025;

export const receiptPath = (sourceKey, home = os.homedir()) =>
  path.join(home, '.claude', 'state', 'figma-gate', 'verified-copy', `${sourceKey}.json`);

const sleep = ms => new Promise(r => setTimeout(r, ms));

async function api(endpoint, { token, fetchImpl, wait = sleep }) {
  for (let attempt = 0; ; attempt++) {
    const res = await fetchImpl(`${API}${endpoint}`, { headers: { 'X-Figma-Token': token } });
    if (res.ok) return res.json();
    if (res.status === 429 && attempt < 8) {
      await wait(Math.min(Number(res.headers?.get?.('retry-after')) || 20, 90) * 1000);
      continue;
    }
    const err = new Error(`Figma API ${res.status} on ${endpoint.slice(0, 160)}`);
    err.status = res.status;
    throw err;
  }
}

async function pool(items, size, fn) {
  const out = new Array(items.length);
  let next = 0;
  await Promise.all(Array.from({ length: Math.min(size, items.length) }, async () => {
    while (next < items.length) {
      const i = next++;
      out[i] = await fn(items[i], i);
    }
  }));
  return out;
}

// --- layers -----------------------------------------------------------------------------------

const round = v => Math.round((v ?? 1) * 100) / 100;

function paintsDiffer(a = [], b = []) {
  if (a.length !== b.length) return 'paint count';
  for (let i = 0; i < a.length; i++) {
    const f = a[i];
    const g = b[i];
    if ((f.visible ?? true) !== (g.visible ?? true)) return 'paint visibility';
    if (f.visible === false) continue;
    if (round(f.opacity) !== round(g.opacity)) return `paint opacity ${round(f.opacity)} -> ${round(g.opacity)}`;
    if (f.color && g.color && ['r', 'g', 'b'].some(c => Math.abs(f.color[c] - g.color[c]) > 0.02)) return 'paint colour';
  }
  return null;
}

// Siblings are paired by name and by their order among siblings of that name, so a sibling that
// was moved away does not shift the ones after it.
function pairChildren(a = [], b = []) {
  const byName = new Map();
  for (const n of b) byName.set(n.name, [...(byName.get(n.name) || []), n]);
  return a.map(n => [n, byName.get(n.name)?.shift() || null]);
}

export function compareLayers(before, after, limit = 12) {
  const changes = [];
  let count = 0;
  const add = (node, what) => {
    count++;
    if (changes.length < limit) changes.push(`${node.name}: ${what}`);
  };
  const stack = [[before, after]];
  while (stack.length) {
    const [a, b] = stack.pop();
    if ((a.visible ?? true) !== (b.visible ?? true)) add(a, a.visible === false ? 'now visible' : 'now hidden');
    if (round(a.opacity) !== round(b.opacity)) add(a, `layer opacity ${round(a.opacity)} -> ${round(b.opacity)}`);
    if (a.characters !== b.characters) add(a, 'text changed');
    // A component set draws its own dashed outline, which its replacement instance does not have.
    if (a.type !== 'COMPONENT_SET') {
      for (const field of ['fills', 'strokes']) {
        const d = paintsDiffer(a[field], b[field]);
        if (d) add(a, `${field}: ${d}`);
      }
    }
    if (a.type === 'COMPONENT_SET' && b.type !== 'COMPONENT_SET') {
      add(a, `component sheet with ${a.children?.length || 0} variants replaced by one ${b.type.toLowerCase()}`);
      continue;
    }
    for (const [x, y] of pairChildren(a.children, b.children)) {
      if (y) stack.push([x, y]);
      else add(x, 'layer missing');
    }
  }
  return { count, changes };
}

// --- pixels -----------------------------------------------------------------------------------

export function decodePng(buf) {
  let pos = 8;
  let w = 0, h = 0, type = 0, palette = null, alpha = null;
  const idat = [];
  while (pos < buf.length) {
    const len = buf.readUInt32BE(pos);
    const name = buf.toString('latin1', pos + 4, pos + 8);
    const data = buf.subarray(pos + 8, pos + 8 + len);
    if (name === 'IHDR') {
      w = data.readUInt32BE(0);
      h = data.readUInt32BE(4);
      type = data[9];
      if (data[8] !== 8 || data[12] !== 0) throw new Error('Unsupported PNG: only 8-bit, non-interlaced');
    } else if (name === 'PLTE') palette = data;
    else if (name === 'tRNS') alpha = data;
    else if (name === 'IDAT') idat.push(data);
    pos += len + 12;
  }
  const bpp = { 0: 1, 2: 3, 3: 1, 4: 2, 6: 4 }[type];
  const raw = zlib.inflateSync(Buffer.concat(idat));
  const stride = w * bpp;
  const px = Buffer.alloc(stride * h);
  for (let y = 0; y < h; y++) {
    const filter = raw[y * (stride + 1)];
    for (let x = 0; x < stride; x++) {
      const v = raw[y * (stride + 1) + 1 + x];
      const left = x >= bpp ? px[y * stride + x - bpp] : 0;
      const up = y ? px[(y - 1) * stride + x] : 0;
      const corner = y && x >= bpp ? px[(y - 1) * stride + x - bpp] : 0;
      let add = 0;
      if (filter === 1) add = left;
      else if (filter === 2) add = up;
      else if (filter === 3) add = (left + up) >> 1;
      else if (filter === 4) {
        const p = left + up - corner;
        const [dl, du, dc] = [Math.abs(p - left), Math.abs(p - up), Math.abs(p - corner)];
        add = dl <= du && dl <= dc ? left : du <= dc ? up : corner;
      }
      px[y * stride + x] = v + add;
    }
  }
  // Flatten onto the #1E1E1E canvas.
  const rgb = Buffer.alloc(w * h * 3);
  for (let i = 0; i < w * h; i++) {
    const o = i * bpp;
    let c, a = 255;
    if (type === 3) {
      c = [0, 1, 2].map(k => palette[px[o] * 3 + k]);
      a = alpha?.[px[o]] ?? 255;
    } else if (type === 0 || type === 4) {
      c = [px[o], px[o], px[o]];
      if (type === 4) a = px[o + 1];
    } else {
      c = [px[o], px[o + 1], px[o + 2]];
      if (type === 6) a = px[o + 3];
    }
    for (let k = 0; k < 3; k++) rgb[i * 3 + k] = Math.round((c[k] * a + 30 * (255 - a)) / 255);
  }
  return { w, h, rgb };
}

function crc32(buf) {
  let c = ~0;
  for (const b of buf) {
    c ^= b;
    for (let k = 0; k < 8; k++) c = c & 1 ? (c >>> 1) ^ 0xedb88320 : c >>> 1;
  }
  return ~c >>> 0;
}

export function encodePng({ w, h, rgb }) {
  const raw = Buffer.alloc((w * 3 + 1) * h);
  for (let y = 0; y < h; y++) rgb.copy(raw, y * (w * 3 + 1) + 1, y * w * 3, (y + 1) * w * 3);
  const chunk = (name, data) => {
    const body = Buffer.concat([Buffer.from(name, 'latin1'), data]);
    const out = Buffer.alloc(body.length + 8);
    out.writeUInt32BE(data.length, 0);
    body.copy(out, 4);
    out.writeUInt32BE(crc32(body), body.length + 4);
    return out;
  };
  const head = Buffer.alloc(13);
  head.writeUInt32BE(w, 0);
  head.writeUInt32BE(h, 4);
  head.set([8, 2, 0, 0, 0], 8);
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk('IHDR', head), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0)),
  ]);
}

export function comparePixels(a, b) {
  const w = Math.max(a.w, b.w);
  const h = Math.max(a.h, b.h);
  let pixels = 0;
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const inA = x < a.w && y < a.h;
      const inB = x < b.w && y < b.h;
      let changed = inA !== inB;
      for (let k = 0; !changed && k < 3; k++) {
        changed = Math.abs(a.rgb[(y * a.w + x) * 3 + k] - b.rgb[(y * b.w + x) * 3 + k]) > CHANNEL_TOLERANCE;
      }
      if (changed) pixels++;
    }
  }
  const share = pixels / (w * h || 1);
  return { pixels, share, changed: pixels >= MIN_PIXELS || share >= MIN_SHARE };
}

function sideBySide(a, b) {
  const gap = 12;
  const w = a.w + gap + b.w;
  const h = Math.max(a.h, b.h);
  const rgb = Buffer.alloc(w * h * 3);
  for (let i = 0; i < w * h; i++) rgb.set([255, 0, 255], i * 3);
  for (let y = 0; y < a.h; y++) a.rgb.copy(rgb, y * w * 3, y * a.w * 3, (y + 1) * a.w * 3);
  for (let y = 0; y < b.h; y++) b.rgb.copy(rgb, (y * w + a.w + gap) * 3, y * b.w * 3, (y + 1) * b.w * 3);
  return { w, h, rgb };
}

async function renderUrls(fileKey, items, ctx) {
  const groups = new Map();
  for (const { id, scale } of items) groups.set(scale, [...(groups.get(scale) || []), id]);
  const batches = [];
  for (const [scale, ids] of groups) for (let i = 0; i < ids.length; i += 6) batches.push([scale, ids.slice(i, i + 6)]);
  const urls = {};
  const render = async ([scale, ids]) => {
    try {
      const qs = new URLSearchParams({ ids: ids.join(','), scale: String(scale), format: 'png' });
      Object.assign(urls, (await api(`/images/${fileKey}?${qs}`, ctx)).images || {});
    } catch {
      // One heavy frame fails its whole batch, so retry the frames one by one.
      if (ids.length > 1) for (const id of ids) await render([scale, [id]]);
    }
  };
  await pool(batches, 4, render);
  return urls;
}

// --- the check --------------------------------------------------------------------------------

async function loadPage(fileKey, page, ctx) {
  const data = await api(`/files/${fileKey}/nodes?ids=${encodeURIComponent(page.id)}`, ctx);
  const doc = data.nodes?.[page.id]?.document;
  if (!doc) throw new Error(`Figma returned no content for page "${page.name}" (${page.id}) of ${fileKey}. Run the check again.`);
  return doc;
}

// `sourceKey` is best the backup made before the first change: a loss that happened while components
// moved to the library is already in the working file. `receiptKey` is the file whose pages will go.
export async function verifyCopy({ sourceKey, receiptKey = sourceKey, destKeys, pages, map = {}, outDir, layersOnly = false, home, token, fetchImpl = fetch, wait }) {
  const ctx = { token, fetchImpl, wait };
  const listPages = async key => (await api(`/files/${key}?depth=1`, ctx)).document.children;
  const destByName = new Map();
  for (const key of destKeys) for (const p of await listPages(key)) if (!destByName.has(p.name)) destByName.set(p.name, { ...p, fileKey: key });

  const file = receiptPath(receiptKey, home);
  const readReceipt = () => fs.readFile(file, 'utf8').then(JSON.parse).catch(() => ({ pages: {} }));
  const old = await readReceipt();
  const receipt = { receiptKey, sourceKey, destKeys, at: new Date().toISOString(), pages: { ...old.pages } };
  const accepted = new Map(Object.values(old.pages).flatMap(p => (p.open || []).filter(o => o.accepted).map(o => [o.id, o])));
  const notCopied = [];

  const sourcePages = await listPages(sourceKey);
  // Read again before each write: a run on other pages may have saved its open items meanwhile.
  const savePage = async (id, result) => {
    const all = { ...(await readReceipt()).pages, [id]: result };
    receipt.pages = Object.fromEntries(Object.entries(all).filter(([k, p]) => p && sourcePages.some(s => s.id === k)));
    await fs.mkdir(path.dirname(file), { recursive: true });
    await fs.writeFile(`${file}.${process.pid}`, JSON.stringify(receipt, null, 1));
    await fs.rename(`${file}.${process.pid}`, file);
  };
  for (const page of sourcePages) {
    if (pages && !pages.includes(page.name) && !pages.includes(page.id)) continue;
    const targets = (map[page.name] || [page.name]).map(name => destByName.get(name));
    if (targets.some(t => !t)) {
      notCopied.push(page.name);
      await savePage(page.id, null);
      continue;
    }
    const [before, ...copies] = await Promise.all([loadPage(sourceKey, page, ctx), ...targets.map(t => loadPage(t.fileKey, t, ctx))]);
    const after = copies.flatMap((copy, i) => (copy.children || []).map(node => ({ ...node, fileKey: targets[i].fileKey })));

    const frames = pairChildren(before.children, after).map(([a, b]) => ({ a, b, issues: b ? compareLayers(a, b).changes : ['frame missing from the copy'] }));
    if (!layersOnly) {
      const box = n => n.absoluteBoundingBox || { width: RENDER_MAX, height: RENDER_MAX };
      const scaleOf = n => Math.max(0.01, Math.min(1, Math.round((RENDER_MAX / Math.max(box(n).width, box(n).height, 1)) * 100) / 100));
      const drawn = frames.filter(f => f.b && f.a.visible !== false);
      const right = {};
      const [left] = await Promise.all([
        renderUrls(sourceKey, drawn.map(f => ({ id: f.a.id, scale: scaleOf(f.a) })), ctx),
        ...[...new Set(drawn.map(f => f.b.fileKey))].map(async key => {
          right[key] = await renderUrls(key, drawn.filter(f => f.b.fileKey === key).map(f => ({ id: f.b.id, scale: scaleOf(f.a) })), ctx);
        }),
      ]);
      await pool(drawn, 6, async f => {
        const urls = [left[f.a.id], right[f.b.fileKey][f.b.id]];
        if (!urls[0] && !urls[1] && !(f.a.children?.length)) return; // an empty frame renders nothing in both files
        if (!urls[0] || !urls[1]) {
          f.issues.push('not rendered, compare it by eye');
          return;
        }
        const [a, b] = await Promise.all(urls.map(async u => decodePng(Buffer.from(await (await fetchImpl(u)).arrayBuffer()))));
        const d = comparePixels(a, b);
        if (!d.changed) return;
        f.issues.push(`picture changed: ${d.pixels} pixels, ${(d.share * 100).toFixed(2)}%`);
        if (outDir) {
          await fs.mkdir(outDir, { recursive: true });
          f.image = path.join(outDir, `${f.a.id.replace(/\W/g, '-')}.png`);
          await fs.writeFile(f.image, encodePng(sideBySide(a, b)));
        }
      });
    }
    // An accepted difference stays accepted only while it is the same difference.
    const stillAccepted = f => {
      const o = accepted.get(f.a.id);
      return o && JSON.stringify(o.issues) === JSON.stringify(f.issues) ? { accepted: o.accepted } : {};
    };
    const open = frames.filter(f => f.issues.length).map(f => ({
      id: f.a.id, copyId: f.b?.id || null, name: f.a.name, issues: f.issues, ...(f.image ? { image: f.image } : {}), ...stillAccepted(f),
    }));
    await savePage(page.id, { name: page.name, frames: frames.length, at: receipt.at, layersOnly, open });
  }
  return summary(receipt, file, notCopied);
}

function summary(receipt, file, notCopied = []) {
  const pages = Object.entries(receipt.pages).map(([id, p]) => ({ id, ...p, open: p.open.filter(o => !o.accepted) }));
  const open = pages.reduce((n, p) => n + p.open.length, 0);
  return {
    passed: open === 0 && pages.length > 0 && !pages.some(p => p.layersOnly),
    openItems: open,
    framesCompared: pages.reduce((n, p) => n + p.frames, 0),
    notCopied,
    receipt: file,
    pages: pages.map(p => ({ id: p.id, name: p.name, frames: p.frames, open: p.open })),
  };
}

// Records why a difference is fine, for example a component sheet that now lives in the library.
export async function acceptDifference({ receiptKey, frameIds, reason, home }) {
  if (!reason || reason.trim().length < 10) throw new Error('Give a reason of at least 10 characters for accepting a difference.');
  const file = receiptPath(receiptKey, home);
  const receipt = JSON.parse(await fs.readFile(file, 'utf8'));
  const items = Object.values(receipt.pages).flatMap(p => p.open);
  for (const id of frameIds) {
    const item = items.find(o => o.id === id);
    if (!item) throw new Error(`No open item ${id} in ${file}. Nothing was accepted.`);
    item.accepted = reason.trim();
  }
  await fs.writeFile(file, JSON.stringify(receipt, null, 1));
  return summary(receipt, file);
}
