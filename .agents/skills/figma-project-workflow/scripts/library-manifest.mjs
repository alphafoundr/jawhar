// Builds platform/design/figma-manifest.json from the design system file read over REST, plus the
// variables and styles that park-library-tokens.js left in its shared plugin data. Replaces the
// in-editor export, whose result is far past the 64 KB a use_figma call can return.
// Everything the export does not own (deprecatedFiles, screens, protectedNodes, files) is kept.

export function readParkedTokens(document) {
  const data = document?.sharedPluginData?.alphafoundr || {};
  const parts = Number(data.tokensParts);
  if (!parts) {
    throw new Error(
      'The library file holds no parked tokens. Paste park-library-tokens.js into use_figma on the design system file, ' +
        'run `return await parkLibraryTokens()`, then run this command again.',
    );
  }
  let text = '';
  for (let i = 0; i < parts; i++) {
    if (typeof data[`tokens${i}`] !== 'string') throw new Error(`Parked token part ${i} of ${parts} is missing. Run parkLibraryTokens() again.`);
    text += data[`tokens${i}`];
  }
  return JSON.parse(text);
}

const byName = (a, b) => a.name.localeCompare(b.name);

function variantProperties(name) {
  const pairs = name.split(',').map(p => p.split('=').map(s => s.trim())).filter(p => p.length === 2);
  return pairs.length ? Object.fromEntries(pairs) : null;
}

export function buildManifest(file, designSystemKey, existing = {}, { project, now = new Date() } = {}) {
  const tokens = readParkedTokens(file.document);
  const meta = { ...file.components, ...file.componentSets };
  const components = [];
  const catalog = new Map();
  for (const page of file.document.children) {
    const stack = (page.children || []).map(n => [n, null]);
    while (stack.length) {
      const [n, parentSet] = stack.pop();
      const info = meta[n.id];
      if ((n.type === 'COMPONENT' || n.type === 'COMPONENT_SET') && info?.key && !info.remote) {
        const set = n.type === 'COMPONENT' ? parentSet : null;
        const size = n.absoluteBoundingBox || {};
        const variants = set ? variantProperties(n.name) : null;
        components.push({
          key: info.key, id: n.id, name: n.name, fullName: set ? `${set.name} / ${n.name}` : n.name, type: n.type, page: page.name,
          ...(set ? { componentSetName: set.name, componentSetId: set.id } : {}),
          ...(variants ? { variantProperties: variants } : {}),
          ...(size.width ? { width: Math.round(size.width), height: Math.round(size.height) } : {}),
          ...(info.description?.trim() ? { description: info.description.trim() } : {}),
        });
        const owner = set || n;
        const size0 = owner.absoluteBoundingBox || {};
        if (!catalog.has(owner.id)) {
          catalog.set(owner.id, {
            page: page.name, name: owner.name, type: owner.type, key: meta[owner.id]?.key || info.key, id: owner.id,
            width: size0.width ? Math.round(size0.width) : null, height: size0.height ? Math.round(size0.height) : null,
            variantCount: 0, sampleVariants: [],
          });
        }
        if (set) {
          const entry = catalog.get(set.id);
          entry.variantCount++;
          if (entry.sampleVariants.length < 8) entry.sampleVariants.push({ name: n.name, key: info.key });
        }
      }
      for (const c of n.children || []) stack.push([c, n.type === 'COMPONENT_SET' ? n : null]);
    }
  }
  components.sort((a, b) => a.fullName.localeCompare(b.fullName));
  const componentCatalog = [...catalog.values()].sort((a, b) => a.page.localeCompare(b.page) || byName(a, b));
  const variables = tokens.variables.map(([key, name, type, collection]) => ({ key, name, type, collection })).sort(byName);
  const styles = list => list.map(([key, id, name]) => ({ key, id, name })).sort(byName);
  const [paintStyles, textStyles, effectStyles] = [tokens.paint, tokens.text, tokens.effect].map(styles);
  const keys = list => list.map(x => x.key);
  return {
    ...existing,
    schemaVersion: 2,
    project: project || existing.project || file.name,
    updatedAt: now.toISOString(),
    pageCanvasHex: '#1E1E1E',
    files: { app: null, backOffice: null, website: null, explorations: null, archive: null, ...existing.files, designSystem: designSystemKey },
    counts: {
      variables: variables.length, components: components.length, componentSetsAndSingles: componentCatalog.length,
      paintStyles: paintStyles.length, textStyles: textStyles.length, effectStyles: effectStyles.length,
    },
    variableKeys: keys(variables), componentKeys: keys(components),
    paintStyleKeys: keys(paintStyles).sort(), textStyleKeys: keys(textStyles).sort(), effectStyleKeys: keys(effectStyles).sort(),
    paintStyles, textStyles, effectStyles, variables, componentCatalog, components,
    screens: existing.screens || [],
  };
}
