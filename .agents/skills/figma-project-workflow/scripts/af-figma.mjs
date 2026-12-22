#!/usr/bin/env node
// Alphafoundr Figma REST API CLI (zero dependencies, Node 24+).
// Covers the workspace/folder operations Figma MCP does not expose:
//   whoami                                 - verify FIGMA_TOKEN
//   projects <teamId>                      - list all project folders in a team
//   files <projectId>                      - list all files in a project folder
//   audit-folder <projectId> <projectName> - check 5-file Alphafoundr split completeness
//   comments <fileKey> [--unresolved]      - read file comments before archiving frames
//   export <fileKey> <idsCsv> [--scale 2] [--format png] [--out-dir <dir>]
//   manifest <designSystemKey> --out <path> [--project <name>] - write the library manifest
//   verify-copy <backupKey> <destKeysCsv> --for <fileKey> [--pages a,b] [--map <json file>] [--out-dir <dir>] [--layers-only]
//   accept-difference <fileKey> <frameIdsCsv> --reason "<why>"   - close verify-copy items
//
// Auth: pass FIGMA_TOKEN via Alphafoundr vault:
//   node ~/alphafoundr-skills/vault/vault.mjs run --env FIGMA_TOKEN=figma-personal-access-token -- node af-figma.mjs <cmd>

import fs from 'node:fs/promises';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

import { buildManifest } from './library-manifest.mjs';
import { acceptDifference, verifyCopy } from './verify-copy.mjs';

const API_V1 = 'https://api.figma.com/v1';
const API_V2 = 'https://api.figma.com/v2';
const DEFAULT_TEAM_ID = '1164594343267950801'; // Alphafoundr team

export function parseArgs(argv) {
  const positional = [];
  const flags = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg.startsWith('--')) {
      const key = arg.slice(2);
      const next = argv[i + 1];
      if (!next || next.startsWith('--')) {
        flags[key] = true;
      } else {
        flags[key] = next;
        i++;
      }
    } else {
      positional.push(arg);
    }
  }
  return { command: positional[0], args: positional.slice(1), flags };
}

export async function figmaFetch(endpoint, { token, fetchImpl = fetch, version = 'v1' } = {}) {
  if (!token) {
    throw new Error('FIGMA_TOKEN is missing. Run through vault.mjs with figma-personal-access-token.');
  }
  const base = version === 'v2' ? API_V2 : API_V1;
  const url = endpoint.startsWith('http') ? endpoint : `${base}${endpoint}`;
  const res = await fetchImpl(url, {
    headers: { 'X-Figma-Token': token },
  });
  if (!res.ok) {
    const body = await res.text().catch(() => '');
    throw new Error(`Figma API ${res.status} on ${endpoint}: ${body.slice(0, 300)}`);
  }
  return res.json();
}

export function auditProjectFiles(files, projectName, { includeWebsite = false } = {}) {
  const normalized = (files || []).map(f => ({
    key: f.key,
    name: f.name,
    lastModified: f.last_modified,
  }));
  const expectedRoles = [
    { role: 'designSystem', expected: `${projectName} · Design system`, pattern: new RegExp(`^${escapeRe(projectName)}\\s*[·\\-|]\\s*Design system$`, 'i') },
    { role: 'app', expected: `${projectName} · App`, pattern: new RegExp(`^${escapeRe(projectName)}\\s*[·\\-|]\\s*App$`, 'i') },
    { role: 'backOffice', expected: `${projectName} · Back office`, pattern: new RegExp(`^${escapeRe(projectName)}\\s*[·\\-|]\\s*Back[-\\s]?office$`, 'i') },
    { role: 'explorations', expected: `${projectName} · Explorations`, pattern: new RegExp(`^${escapeRe(projectName)}\\s*[·\\-|]\\s*Explorations?$`, 'i') },
    { role: 'archive', expected: `${projectName} · Archive · YYYY-Qn`, pattern: new RegExp(`^${escapeRe(projectName)}\\s*[·\\-|]\\s*Archive\\b`, 'i') },
  ];
  if (includeWebsite) {
    expectedRoles.splice(3, 0, {
      role: 'website',
      expected: `${projectName} · Website`,
      pattern: new RegExp(`^${escapeRe(projectName)}\\s*[·\\-|]\\s*Website$`, 'i'),
    });
  }

  const matched = {};
  const missing = [];
  const matchedKeys = new Set();

  for (const spec of expectedRoles) {
    const found = normalized.filter(f => spec.pattern.test(f.name.trim()));
    if (found.length) {
      matched[spec.role] = found.length === 1 ? found[0] : found;
      for (const f of found) matchedKeys.add(f.key);
    } else {
      missing.push({ role: spec.role, suggestedName: spec.expected });
    }
  }

  const extra = normalized.filter(f => !matchedKeys.has(f.key));
  return {
    project: projectName,
    totalFiles: normalized.length,
    complete: missing.length === 0,
    matched,
    missing,
    extra,
  };
}

function escapeRe(s) {
  return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

export async function runCli(argv, { env = process.env, fetchImpl = fetch } = {}) {
  const { command, args, flags } = parseArgs(argv);
  const token = env.FIGMA_TOKEN || env.FIGMA_PERSONAL_ACCESS_TOKEN;

  if (!command || command === 'help' || flags.help) {
    return {
      usage: [
        'af-figma whoami',
        'af-figma folders [teamId]              (alias: projects)',
        'af-figma files <folderId>',
        'af-figma audit-folder <folderId> <projectName> [--website]',
        'af-figma comments <fileKey> [--unresolved]',
        'af-figma export <fileKey> <nodeIdsCsv> [--scale 2] [--format png] [--out-dir <dir>]',
        'af-figma manifest <designSystemKey> --out platform/design/figma-manifest.json [--project <name>]',
        'af-figma verify-copy <backupKey> <destKeysCsv> --for <fileKey> [--pages a,b] [--map <json file>] [--out-dir <dir>] [--layers-only]',
        'af-figma accept-difference <fileKey> <frameIdsCsv> --reason "<why>"',
      ],
    };
  }

  if (command === 'whoami') {
    const me = await figmaFetch('/me', { token, fetchImpl });
    return { id: me.id, handle: me.handle, email: me.email };
  }

  if (command === 'folders' || command === 'projects') {
    const teamId = args[0] || env.FIGMA_TEAM_ID || DEFAULT_TEAM_ID;
    const data = await figmaFetch(`/teams/${encodeURIComponent(teamId)}/folders`, { token, fetchImpl, version: 'v2' });
    const folders = data.folders || data.projects || [];
    return { teamId, name: data.name, folders, projects: folders };
  }

  if (command === 'files') {
    const folderId = args[0];
    if (!folderId) throw new Error('Pass <folderId>.');
    const data = await figmaFetch(`/folders/${encodeURIComponent(folderId)}/files`, { token, fetchImpl, version: 'v2' });
    return {
      folderId,
      projectId: folderId,
      name: data.name,
      files: (data.files || []).map(f => ({
        key: f.key,
        name: f.name,
        lastModified: f.last_modified,
      })),
    };
  }

  if (command === 'audit-folder') {
    const [folderId, projectName] = args;
    if (!folderId || !projectName) throw new Error('Pass <folderId> <projectName>.');
    const data = await figmaFetch(`/folders/${encodeURIComponent(folderId)}/files`, { token, fetchImpl, version: 'v2' });
    return {
      folderId,
      projectId: folderId,
      folderName: data.name,
      ...auditProjectFiles(data.files, projectName, { includeWebsite: Boolean(flags.website) }),
    };
  }

  if (command === 'comments') {
    const fileKey = args[0];
    if (!fileKey) throw new Error('Pass <fileKey>.');
    const data = await figmaFetch(`/files/${encodeURIComponent(fileKey)}/comments`, { token, fetchImpl });
    let comments = data.comments || [];
    if (flags.unresolved) comments = comments.filter(c => !c.resolved_at);
    return {
      fileKey,
      total: comments.length,
      comments: comments.map(c => ({
        id: c.id,
        nodeId: c.client_meta?.node_id || null,
        author: c.user?.handle || null,
        createdAt: c.created_at,
        resolvedAt: c.resolved_at || null,
        message: c.message,
      })),
    };
  }

  if (command === 'export') {
    const [fileKey, idsCsv] = args;
    if (!fileKey || !idsCsv) throw new Error('Pass <fileKey> <nodeIdsCsv>.');
    const scale = Number(flags.scale || 2);
    const format = flags.format || 'png';
    const qs = new URLSearchParams({ ids: idsCsv, scale: String(scale), format });
    const data = await figmaFetch(`/images/${encodeURIComponent(fileKey)}?${qs.toString()}`, { token, fetchImpl });
    const images = data.images || {};
    const saved = [];
    if (flags['out-dir']) {
      await fs.mkdir(flags['out-dir'], { recursive: true });
      for (const [nodeId, imgUrl] of Object.entries(images)) {
        if (!imgUrl) continue;
        const imgRes = await fetchImpl(imgUrl);
        if (!imgRes.ok) throw new Error(`Failed downloading render for ${nodeId}: ${imgRes.status}`);
        const buf = Buffer.from(await imgRes.arrayBuffer());
        const safeName = `${nodeId.replace(/[^a-zA-Z0-9_-]/g, '-')}.${format}`;
        const outPath = path.join(flags['out-dir'], safeName);
        await fs.writeFile(outPath, buf);
        saved.push({ nodeId, path: outPath, bytes: buf.length });
      }
    }
    return { fileKey, format, scale, images, saved };
  }

  if (command === 'manifest') {
    const key = args[0];
    if (!key || typeof flags.out !== 'string') throw new Error('Pass <designSystemKey> --out <path>.');
    const existing = await fs.readFile(flags.out, 'utf8').then(JSON.parse).catch(err => {
      if (err.code === 'ENOENT') return {};
      throw new Error(`Cannot read the existing manifest at ${flags.out}: ${err.message}`);
    });
    const file = await figmaFetch(`/files/${encodeURIComponent(key)}?plugin_data=shared`, { token, fetchImpl });
    const manifest = buildManifest(file, key, existing, { project: flags.project });
    await fs.mkdir(path.dirname(flags.out), { recursive: true });
    await fs.writeFile(flags.out, JSON.stringify(manifest, null, 2) + '\n');
    return { out: flags.out, project: manifest.project, counts: manifest.counts };
  }

  if (command === 'verify-copy') {
    const [sourceKey, destCsv] = args;
    if (!sourceKey || !destCsv) throw new Error('Pass <sourceKey> <destKeysCsv>.');
    return verifyCopy({
      sourceKey,
      receiptKey: typeof flags.for === 'string' ? flags.for : sourceKey,
      destKeys: destCsv.split(','),
      pages: typeof flags.pages === 'string' ? flags.pages.split(',').map(s => s.trim()) : null,
      map: flags.map ? JSON.parse(await fs.readFile(flags.map, 'utf8')) : {},
      outDir: flags['out-dir'],
      layersOnly: Boolean(flags['layers-only']),
      token,
      fetchImpl,
    });
  }

  if (command === 'accept-difference') {
    const [receiptKey, idsCsv] = args;
    if (!receiptKey || !idsCsv) throw new Error('Pass <fileKey> <frameIdsCsv> --reason "<why>".');
    return acceptDifference({ receiptKey, frameIds: idsCsv.split(','), reason: typeof flags.reason === 'string' ? flags.reason : '' });
  }

  throw new Error(`Unknown command: ${command}`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  runCli(process.argv.slice(2))
    .then(result => {
      process.stdout.write(JSON.stringify(result, null, 2) + '\n');
    })
    .catch(err => {
      process.stderr.write(`af-figma error: ${err.message}\n`);
      process.exit(1);
    });
}
