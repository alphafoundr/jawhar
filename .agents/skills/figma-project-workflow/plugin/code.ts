// Alphafoundr Figma Ops — reusable team plugin (source of truth in alphafoundr-skills).
// Deploy or update into the Alphafoundr Figma account via create_generative_plugin / update_generative_plugin.

const STANDARD_CANVAS = { r: 30 / 255, g: 30 / 255, b: 30 / 255 }; // #1E1E1E
const STORAGE_KEY = 'af-figma-ops:manifest';

figma.showUI(__html__, { width: 420, height: 560, themeColors: true });

function rgbMatches(color: RGB | undefined, expected: RGB, tol = 0.005): boolean {
  if (!color) return false;
  return (
    Math.abs(color.r - expected.r) <= tol &&
    Math.abs(color.g - expected.g) <= tol &&
    Math.abs(color.b - expected.b) <= tol
  );
}

async function normalizePages(currentPageOnly: boolean) {
  await figma.loadAllPagesAsync();
  const pages = currentPageOnly ? [figma.currentPage] : [...figma.root.children];
  const updated: string[] = [];
  const unchanged: string[] = [];
  const warnings: Array<{ id: string; name: string; reason: string }> = [];

  for (const page of pages) {
    const visibleBgs = page.backgrounds.filter(b => b.visible !== false);
    const isStandard =
      visibleBgs.length === 1 &&
      visibleBgs[0].type === 'SOLID' &&
      rgbMatches(visibleBgs[0].color, STANDARD_CANVAS);

    if (isStandard) {
      unchanged.push(page.name);
    } else {
      page.backgrounds = [{ type: 'SOLID', color: STANDARD_CANVAS, opacity: 1, visible: true }];
      updated.push(page.name);
    }

    if (/^Page\s+\d+$/i.test(page.name.trim())) {
      warnings.push({ id: page.id, name: page.name, reason: 'Default page name' });
    }
    for (const child of page.children) {
      if (/^(Frame|Rectangle|Group)\s+\d+$/i.test(child.name.trim())) {
        warnings.push({ id: child.id, name: `${page.name} / ${child.name}`, reason: 'Default top-level layer name' });
      }
    }
  }

  return { updated, unchanged, warnings };
}

async function auditBloat() {
  await figma.loadAllPagesAsync();
  const suspect = /\b(archive|old|backup|deprecated|copy|exploration|explorations|wip|scratch|drafts?)\b/i;
  const pages: Array<{ id: string; name: string; layers: number; inherited: number; instances: number; components: number }> = [];
  const flags: Array<{ id: string; name: string; reason: string }> = [];
  let totalLayers = 0;

  for (const page of figma.root.children) {
    // Authored layers only: an instance counts once, its internals count as inherited.
    let layers = 0;
    let inherited = 0;
    let instances = 0;
    let components = 0;
    const stack: SceneNode[] = [...page.children];
    while (stack.length) {
      const n = stack.pop()!;
      layers++;
      if (n.type === 'COMPONENT' || n.type === 'COMPONENT_SET') components++;
      if (n.type === 'INSTANCE') {
        instances++;
        inherited += n.findAll(() => true).length;
        continue;
      }
      if ('children' in n) {
        for (const c of n.children) stack.push(c);
      }
    }
    totalLayers += layers;
    pages.push({ id: page.id, name: page.name, layers, inherited, instances, components });
    if (layers >= 15000) flags.push({ id: page.id, name: page.name, reason: `${layers.toLocaleString()} layers (over 15k budget)` });
    if (suspect.test(page.name)) flags.push({ id: page.id, name: page.name, reason: 'Archive or exploration page name' });
  }

  pages.sort((a, b) => b.layers - a.layers);
  return { totalPages: pages.length, totalLayers, overBudget: totalLayers >= 80000 || flags.length > 0, flags, pages };
}

async function exportManifest() {
  await figma.loadAllPagesAsync();
  const collections = await figma.variables.getLocalVariableCollectionsAsync();
  const colNames = new Map(collections.map(c => [c.id, c.name]));
  const localVars = await figma.variables.getLocalVariablesAsync();
  const variables = localVars
    .filter(v => Boolean(v.key))
    .map(v => ({
      key: v.key,
      name: v.name,
      type: v.resolvedType,
      collection: colNames.get(v.variableCollectionId) || v.variableCollectionId,
    }))
    .sort((a, b) => a.name.localeCompare(b.name));

  const components: Array<{ key: string; id: string; name: string; type: string; page: string }> = [];
  for (const page of figma.root.children) {
    const stack: SceneNode[] = [...page.children];
    while (stack.length) {
      const n = stack.pop()!;
      if ((n.type === 'COMPONENT' || n.type === 'COMPONENT_SET') && n.key) {
        components.push({ key: n.key, id: n.id, name: n.name, type: n.type, page: page.name });
      }
      if ('children' in n) {
        for (const c of n.children) stack.push(c);
      }
    }
  }
  components.sort((a, b) => a.name.localeCompare(b.name));

  const paintStyles = await figma.getLocalPaintStylesAsync();
  const textStyles = await figma.getLocalTextStylesAsync();
  const effectStyles = await figma.getLocalEffectStylesAsync();

  return {
    schemaVersion: 1,
    project: figma.root.name,
    updatedAt: new Date().toISOString(),
    pageCanvasHex: '#1E1E1E',
    files: {
      designSystem: figma.fileKey || null,
      app: null,
      backOffice: null,
      website: null,
      explorations: null,
      archive: null,
    },
    counts: {
      variables: variables.length,
      components: components.length,
      paintStyles: paintStyles.length,
      textStyles: textStyles.length,
      effectStyles: effectStyles.length,
    },
    variableKeys: variables.map(v => v.key),
    componentKeys: components.map(c => c.key),
    paintStyleKeys: paintStyles.filter(s => s.key).map(s => s.key).sort(),
    textStyleKeys: textStyles.filter(s => s.key).map(s => s.key).sort(),
    effectStyleKeys: effectStyles.filter(s => s.key).map(s => s.key).sort(),
    screens: [],
  };
}

async function auditBindings(rawManifest: string) {
  const manifest = JSON.parse(rawManifest);
  if (!manifest.variableKeys?.length || !Array.isArray(manifest.componentKeys)) {
    throw new Error('Manifest must contain variableKeys and componentKeys.');
  }
  figma.skipInvisibleInstanceChildren = false;

  const variables = new Set<string>(manifest.variableKeys);
  const components = new Set<string>(manifest.componentKeys);
  const paintStyles = new Set<string>(manifest.paintStyleKeys || []);
  const textStyles = new Set<string>(manifest.textStyleKeys || []);
  const effectStyles = new Set<string>(manifest.effectStyleKeys || []);
  const checkTypography = Boolean(manifest.checkTypography || manifest.textStyleKeys?.length);
  const checkEffects = Boolean(manifest.checkEffects || manifest.effectStyleKeys?.length);

  const varCache = new Map<string, Variable | null>();
  const pixelNamed = new Map<string, number>();
  const findings: Array<{ id: string; name: string; field: string; reason: string }> = [];
  let checked = 0;
  let nodes = 0;

  async function checkVar(node: BaseNode, field: string, alias: VariableAlias | undefined) {
    checked++;
    if (!alias?.id) {
      findings.push({ id: node.id, name: node.name, field, reason: 'Bind approved variable' });
      return;
    }
    if (!varCache.has(alias.id)) {
      varCache.set(alias.id, await figma.variables.getVariableByIdAsync(alias.id));
    }
    const v = varCache.get(alias.id);
    if (!v?.remote || !variables.has(v.key)) {
      findings.push({ id: node.id, name: node.name, field, reason: 'Use published library variable' });
    }
    // A token named after a pixel value is a raw value under a token name.
    if (v?.name && /(?:^|\/)px-\d/.test(v.name)) pixelNamed.set(v.name, (pixelNamed.get(v.name) || 0) + 1);
  }

  const roots: BaseNode[] = figma.currentPage.selection.length
    ? [...figma.currentPage.selection]
    : [figma.currentPage];

  const pageBgs = figma.currentPage.backgrounds.filter(b => b.visible !== false);
  checked++;
  if (pageBgs.length !== 1 || pageBgs[0].type !== 'SOLID' || !rgbMatches(pageBgs[0].color, STANDARD_CANVAS)) {
    findings.push({ id: figma.currentPage.id, name: figma.currentPage.name, field: 'backgrounds', reason: 'Set page background to #1E1E1E' });
  }

  const localCols = await figma.variables.getLocalVariableCollectionsAsync();
  for (const col of localCols) {
    findings.push({ id: col.id, name: col.name, field: 'localCollection', reason: 'Remove local variable collection from consumer file' });
  }

  const stack: BaseNode[] = [...roots];
  while (stack.length) {
    const n = stack.pop()!;
    nodes++;

    if (n.type === 'INSTANCE') {
      const master = await n.getMainComponentAsync();
      checked++;
      if (!master?.remote || !components.has(master.key)) {
        findings.push({ id: n.id, name: n.name, field: 'mainComponent', reason: 'Use approved library component' });
      }
    }

    const bv = ('boundVariables' in n ? n.boundVariables : undefined) as Record<string, VariableAlias | undefined> | undefined;

    if ('layoutMode' in n && n.layoutMode !== 'NONE') {
      for (const field of ['paddingLeft', 'paddingRight', 'paddingTop', 'paddingBottom', 'itemSpacing', 'counterAxisSpacing'] as const) {
        const val = (n as unknown as Record<string, unknown>)[field];
        if (typeof val === 'number' && val !== 0) {
          await checkVar(n, field, bv?.[field]);
        }
      }
    }

    for (const field of ['topLeftRadius', 'topRightRadius', 'bottomLeftRadius', 'bottomRightRadius'] as const) {
      const val = (n as unknown as Record<string, unknown>)[field];
      if (typeof val === 'number' && val !== 0) {
        await checkVar(n, field, bv?.[field] ?? bv?.cornerRadius);
      }
    }

    for (const [field, styleField] of [['fills', 'fillStyleId'], ['strokes', 'strokeStyleId']] as const) {
      if (!(field in n)) continue;
      const styleId = (n as unknown as Record<string, unknown>)[styleField];
      if (typeof styleId === 'string' && styleId) {
        const style = await figma.getStyleByIdAsync(styleId);
        checked++;
        if (!style?.remote || !paintStyles.has(style.key)) {
          findings.push({ id: n.id, name: n.name, field: styleField, reason: 'Use approved published paint style' });
        }
        continue;
      }
      const paints = (n as unknown as Record<string, unknown>)[field];
      if (!Array.isArray(paints)) {
        findings.push({ id: n.id, name: n.name, field, reason: 'Inspect mixed paint runs' });
        continue;
      }
      for (const [index, paint] of (paints as Paint[]).entries()) {
        if (paint.visible === false) continue;
        if (paint.type === 'SOLID') {
          await checkVar(n, `${field}.${index}`, paint.boundVariables?.color);
        }
      }
    }

    if (checkTypography && n.type === 'TEXT') {
      if (typeof n.textStyleId === 'symbol') {
        checked++;
        findings.push({ id: n.id, name: n.name, field: 'textStyleId', reason: 'Inspect mixed text styles by range' });
      } else if (typeof n.textStyleId === 'string' && n.textStyleId) {
        checked++;
        const style = await figma.getStyleByIdAsync(n.textStyleId);
        if (!style?.remote || !textStyles.has(style.key)) {
          findings.push({ id: n.id, name: n.name, field: 'textStyleId', reason: 'Use approved published text style' });
        }
      } else {
        const ff = bv?.fontFamily;
        const fs = bv?.fontSize;
        if (ff?.id || fs?.id) {
          await checkVar(n, 'fontFamily', ff);
          await checkVar(n, 'fontSize', fs);
        } else {
          checked++;
          findings.push({ id: n.id, name: n.name, field: 'textStyleId', reason: 'Bind approved text style or font variables' });
        }
      }
    }

    if (checkEffects && 'effects' in n && Array.isArray(n.effects) && n.effects.some(e => e.visible !== false)) {
      checked++;
      const esId = n.effectStyleId;
      if (typeof esId === 'string' && esId) {
        const style = await figma.getStyleByIdAsync(esId);
        if (!style?.remote || !effectStyles.has(style.key)) {
          findings.push({ id: n.id, name: n.name, field: 'effectStyleId', reason: 'Use approved published effect style' });
        }
      } else {
        findings.push({ id: n.id, name: n.name, field: 'effectStyleId', reason: 'Use approved published effect style' });
      }
    }

    if ('children' in n) {
      for (const child of n.children) stack.push(child);
    }
  }

  return {
    scope: figma.currentPage.selection.length ? `${figma.currentPage.selection.length} selected node(s)` : `Page: ${figma.currentPage.name}`,
    nodes,
    checked,
    passed: checked > 0 && findings.length === 0,
    findings: findings.slice(0, 200),
    totalFindings: findings.length,
    pixelNamedVariables: [...pixelNamed].map(([name, uses]) => ({ name, uses })).sort((x, y) => y.uses - x.uses),
  };
}

figma.clientStorage.getAsync(STORAGE_KEY).then(saved => {
  if (typeof saved === 'string') {
    figma.ui.postMessage({ type: 'loaded-manifest', manifest: saved });
  }
});

figma.ui.onmessage = async msg => {
  try {
    if (msg.type === 'normalize-pages') {
      const result = await normalizePages(Boolean(msg.currentPageOnly));
      figma.ui.postMessage({ type: 'result', action: 'normalize-pages', result });
    } else if (msg.type === 'audit-bloat') {
      const result = await auditBloat();
      figma.ui.postMessage({ type: 'result', action: 'audit-bloat', result });
    } else if (msg.type === 'export-manifest') {
      const result = await exportManifest();
      figma.ui.postMessage({ type: 'result', action: 'export-manifest', result });
    } else if (msg.type === 'audit-bindings') {
      await figma.clientStorage.setAsync(STORAGE_KEY, msg.manifest);
      const result = await auditBindings(msg.manifest);
      figma.ui.postMessage({ type: 'result', action: 'audit-bindings', result });
    } else if (msg.type === 'select-node') {
      const node = await figma.getNodeByIdAsync(msg.id);
      if (node && node.type !== 'DOCUMENT' && node.type !== 'PAGE') {
        let p: BaseNode | null = node.parent;
        while (p && p.type !== 'PAGE') p = p.parent;
        if (p && p.type === 'PAGE') await figma.setCurrentPageAsync(p);
        figma.currentPage.selection = [node as SceneNode];
        figma.viewport.scrollAndZoomIntoView([node as SceneNode]);
      } else if (node && node.type === 'PAGE') {
        await figma.setCurrentPageAsync(node);
      }
    }
  } catch (err) {
    figma.ui.postMessage({ type: 'error', message: err instanceof Error ? err.message : String(err) });
  }
};
