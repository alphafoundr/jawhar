// Run inside use_figma (or the Alphafoundr Figma Ops plugin) with a manifest from the project's approved library.
const STANDARD_PAGE_CANVAS_RGB = { r: 30 / 255, g: 30 / 255, b: 30 / 255 }; // #1E1E1E

function rgbMatches(color, expected, tolerance = 0.005) {
  if (!color) return false;
  return (
    Math.abs((color.r ?? -1) - expected.r) <= tolerance &&
    Math.abs((color.g ?? -1) - expected.g) <= tolerance &&
    Math.abs((color.b ?? -1) - expected.b) <= tolerance
  );
}

function checkPageCanvas(page) {
  if (!page) return { ok: false, reason: 'Missing page node' };
  const bgs = Array.isArray(page.backgrounds) ? page.backgrounds.filter(b => b.visible !== false) : [];
  if (bgs.length !== 1 || bgs[0].type !== 'SOLID' || !rgbMatches(bgs[0].color, STANDARD_PAGE_CANVAS_RGB)) {
    return {
      ok: false,
      pageId: page.id,
      pageName: page.name,
      reason: 'Set page background to Alphafoundr standard #1E1E1E',
    };
  }
  return { ok: true, pageId: page.id, pageName: page.name };
}

async function checkLocalShadows() {
  const localCollections = figma.variables?.getLocalVariableCollectionsAsync
    ? await figma.variables.getLocalVariableCollectionsAsync()
    : [];
  const localPaintStyles = figma.getLocalPaintStylesAsync ? await figma.getLocalPaintStylesAsync() : [];
  const localTextStyles = figma.getLocalTextStylesAsync ? await figma.getLocalTextStylesAsync() : [];
  const localEffectStyles = figma.getLocalEffectStylesAsync ? await figma.getLocalEffectStylesAsync() : [];
  const issues = [];
  for (const c of localCollections) issues.push({ kind: 'localVariableCollection', id: c.id, name: c.name });
  for (const s of localPaintStyles) issues.push({ kind: 'localPaintStyle', id: s.id, name: s.name });
  for (const s of localTextStyles) issues.push({ kind: 'localTextStyle', id: s.id, name: s.name });
  for (const s of localEffectStyles) issues.push({ kind: 'localEffectStyle', id: s.id, name: s.name });
  return { clean: issues.length === 0, issues };
}

async function checkBindings(frame, manifest) {
  if (!frame || !manifest.variableKeys?.length || !Array.isArray(manifest.componentKeys)) {
    throw Error('Supply the approved frame, variable keys and component keys.');
  }
  const variables = new Set(manifest.variableKeys);
  const components = new Set(manifest.componentKeys);
  const paintStyles = new Set(manifest.paintStyleKeys || []);
  const textStyles = new Set(manifest.textStyleKeys || []);
  const effectStyles = new Set(manifest.effectStyleKeys || []);
  const checkTypography = Boolean(manifest.checkTypography || manifest.textStyleKeys?.length);
  const checkEffects = Boolean(manifest.checkEffects || manifest.effectStyleKeys?.length);
  const checkStrokeWeights = Boolean(manifest.checkStrokeWeights);
  const checkRawIcons = Boolean(manifest.checkRawIcons);
  const minLibraryInstances = typeof manifest.minLibraryInstances === 'number' ? manifest.minLibraryInstances : 0;
  const exceptions = manifest.exceptions || [];
  const variableCache = new Map();
  const pixelNamed = new Map();
  const findings = [];
  const libraryComponentsUsed = new Set();
  let instanceCount = 0;
  let checked = 0;
  let nodes = 0;

  function flag(node, field, reason) {
    if (exceptions.some(e => e.id === node.id && e.field === field && e.reason?.trim())) return;
    findings.push({ id: node.id, name: node.name, field, reason });
  }

  async function checkVar(node, field, alias) {
    checked++;
    if (!alias?.id) return flag(node, field, 'Bind the approved variable');
    if (!variableCache.has(alias.id)) {
      variableCache.set(alias.id, await figma.variables.getVariableByIdAsync(alias.id));
    }
    const v = variableCache.get(alias.id);
    if (!v?.remote || !variables.has(v.key)) flag(node, field, 'Use the published variable key');
    // A token named after a pixel value (spacing/px-9, size/px-12-5) is a raw value under a
    // token name. It passes the binding check, so it is reported on its own list.
    if (v?.name && /(?:^|\/)px-\d/.test(v.name)) pixelNamed.set(v.name, (pixelNamed.get(v.name) || 0) + 1);
  }

  if (frame.type === 'PAGE' || manifest.checkPageCanvas) {
    let page = frame.type === 'PAGE' ? frame : frame.parent;
    while (page && page.type !== 'PAGE') page = page.parent;
    if (page) {
      checked++;
      const canvasCheck = checkPageCanvas(page);
      if (!canvasCheck.ok) flag(page, 'backgrounds', canvasCheck.reason);
    }
  }

  const stack = [{ node: frame, insideInstance: false }];
  while (stack.length) {
    const { node: n, insideInstance } = stack.pop();
    nodes++;

    let nowInsideInstance = insideInstance;
    if (n.type === 'INSTANCE') {
      const master = await n.getMainComponentAsync();
      checked++;
      if (!master?.remote || !components.has(master.key)) {
        flag(n, 'mainComponent', 'Use an approved library component');
      } else {
        instanceCount++;
        libraryComponentsUsed.add(master.name || master.key);
      }
      nowInsideInstance = true;
    }

    if (checkRawIcons && !insideInstance && (n.type === 'VECTOR' || n.type === 'BOOLEAN_OPERATION') && n.visible !== false) {
      checked++;
      flag(n, 'type', 'Use a published library icon or component instance instead of a raw vector');
    }

    if ('layoutMode' in n && n.layoutMode !== 'NONE') {
      for (const field of ['paddingLeft', 'paddingRight', 'paddingTop', 'paddingBottom', 'itemSpacing', 'counterAxisSpacing']) {
        if (typeof n[field] === 'number' && n[field] !== 0) {
          await checkVar(n, field, n.boundVariables?.[field]);
        }
      }
    }

    for (const field of ['topLeftRadius', 'topRightRadius', 'bottomLeftRadius', 'bottomRightRadius']) {
      if (typeof n[field] === 'number' && n[field] !== 0) {
        await checkVar(n, field, n.boundVariables?.[field] ?? n.boundVariables?.cornerRadius);
      }
    }

    for (const [field, styleField] of [['fills', 'fillStyleId'], ['strokes', 'strokeStyleId']]) {
      if (!(field in n)) continue;
      const styleId = n[styleField];
      if (typeof styleId === 'string' && styleId) {
        const style = await figma.getStyleByIdAsync(styleId);
        if (style?.remote && paintStyles.has(style.key)) {
          checked++;
          continue;
        }
        flag(n, styleField, 'Use an approved published paint style');
        continue;
      }
      const paints = n[field];
      if (!Array.isArray(paints)) {
        flag(n, field, 'Inspect mixed paint runs');
        continue;
      }
      for (const [index, paint] of paints.entries()) {
        if (paint.visible === false) continue;
        if (paint.type === 'SOLID') await checkVar(n, field + '.' + index, paint.boundVariables?.color);
        for (const [i, stop] of (paint.gradientStops || []).entries()) {
          await checkVar(n, field + '.' + index + '.stop.' + i, stop.boundVariables?.color);
        }
      }
    }

    if (checkStrokeWeights && Array.isArray(n.strokes) && n.strokes.some(s => s.visible !== false)) {
      const sideFields = ['strokeTopWeight', 'strokeRightWeight', 'strokeBottomWeight', 'strokeLeftWeight'];
      const hasAllSideBindings = sideFields.every(sf => Boolean(n.boundVariables?.[sf]?.id));
      if (typeof n.strokeWeight === 'number' && n.strokeWeight !== 0 && !hasAllSideBindings) {
        await checkVar(n, 'strokeWeight', n.boundVariables?.strokeWeight);
      } else {
        for (const side of sideFields) {
          if ((typeof n[side] === 'number' && n[side] !== 0) || n.boundVariables?.[side]?.id) {
            await checkVar(n, side, n.boundVariables?.[side]);
          }
        }
      }
    }

    if (checkTypography && n.type === 'TEXT') {
      const tsId = n.textStyleId;
      if (typeof tsId === 'symbol') {
        checked++;
        flag(n, 'textStyleId', 'Inspect mixed text styles by range');
      } else if (typeof tsId === 'string' && tsId) {
        checked++;
        const style = await figma.getStyleByIdAsync(tsId);
        if (!style?.remote || !textStyles.has(style.key)) {
          flag(n, 'textStyleId', 'Use an approved published text style');
        }
      } else {
        const ff = n.boundVariables?.fontFamily;
        const fs = n.boundVariables?.fontSize;
        if (ff?.id || fs?.id) {
          await checkVar(n, 'fontFamily', ff);
          await checkVar(n, 'fontSize', fs);
        } else {
          checked++;
          flag(n, 'textStyleId', 'Bind an approved text style or font variables');
        }
      }
    }

    if (checkEffects && Array.isArray(n.effects) && n.effects.some(e => e.visible !== false)) {
      const esId = n.effectStyleId;
      checked++;
      if (typeof esId === 'string' && esId) {
        const style = await figma.getStyleByIdAsync(esId);
        if (!style?.remote || !effectStyles.has(style.key)) {
          flag(n, 'effectStyleId', 'Use an approved published effect style');
        }
      } else {
        flag(n, 'effectStyleId', 'Use an approved published effect style');
      }
    }

    if ('children' in n) for (const child of n.children) stack.push({ node: child, insideInstance: nowInsideInstance });
  }

  if (minLibraryInstances > 0) {
    checked++;
    if (instanceCount < minLibraryInstances) {
      flag(
        frame,
        'libraryInstances',
        `Expected at least ${minLibraryInstances} approved library instances, found ${instanceCount}. Instantiate published library components instead of hand-drawing UI chrome`,
      );
    }
  }

  return {
    nodes,
    checked,
    instanceCount,
    uniqueLibraryComponents: [...libraryComponentsUsed].sort(),
    findings,
    pixelNamedVariables: [...pixelNamed].map(([name, uses]) => ({ name, uses })).sort((x, y) => y.uses - x.uses),
    passed: checked > 0 && findings.length === 0,
  };
}
