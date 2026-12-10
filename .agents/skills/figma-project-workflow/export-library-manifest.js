// Run inside use_figma (or the Alphafoundr Figma Ops plugin) on <Project> · Design system
// to export the approved library manifest saved in platform/design/figma-manifest.json.
async function exportLibraryManifest(meta = {}) {
  if (figma.loadAllPagesAsync) await figma.loadAllPagesAsync();

  const collections = figma.variables?.getLocalVariableCollectionsAsync
    ? await figma.variables.getLocalVariableCollectionsAsync()
    : [];
  const collectionNameById = new Map(collections.map(c => [c.id, c.name]));

  const localVars = figma.variables?.getLocalVariablesAsync
    ? await figma.variables.getLocalVariablesAsync()
    : [];
  const variables = localVars
    .filter(v => Boolean(v.key))
    .map(v => ({
      key: v.key,
      name: v.name,
      type: v.resolvedType,
      collection: collectionNameById.get(v.variableCollectionId) || v.variableCollectionId,
    }))
    .sort((a, b) => a.name.localeCompare(b.name));

  const components = [];
  const catalogMap = new Map();
  for (const page of figma.root.children) {
    const stack = [...(page.children || [])];
    while (stack.length) {
      const n = stack.pop();
      if ((n.type === 'COMPONENT' || n.type === 'COMPONENT_SET') && n.key) {
        const isVariant = n.type === 'COMPONENT' && n.parent?.type === 'COMPONENT_SET';
        const componentSetName = isVariant ? n.parent.name : null;
        const componentSetId = isVariant ? n.parent.id : null;
        const fullName = componentSetName ? `${componentSetName} / ${n.name}` : n.name;
        const entry = {
          key: n.key,
          id: n.id,
          name: n.name,
          fullName,
          type: n.type,
          page: page.name,
        };
        if (componentSetName) entry.componentSetName = componentSetName;
        if (componentSetId) entry.componentSetId = componentSetId;
        if (n.variantProperties && Object.keys(n.variantProperties).length) {
          entry.variantProperties = n.variantProperties;
        }
        if (typeof n.width === 'number') entry.width = Math.round(n.width);
        if (typeof n.height === 'number') entry.height = Math.round(n.height);
        if (typeof n.description === 'string' && n.description.trim()) {
          entry.description = n.description.trim();
        }
        components.push(entry);

        const groupName = componentSetName || n.name;
        const catalogKey = `${page.name}::${groupName}`;
        if (!catalogMap.has(catalogKey)) {
          catalogMap.set(catalogKey, {
            page: page.name,
            name: groupName,
            type: isVariant || n.type === 'COMPONENT_SET' ? 'COMPONENT_SET' : 'COMPONENT',
            key: isVariant ? (n.parent.key || n.key) : n.key,
            id: isVariant ? n.parent.id : n.id,
            width: typeof n.width === 'number' ? Math.round(n.width) : null,
            height: typeof n.height === 'number' ? Math.round(n.height) : null,
            variantCount: 0,
            sampleVariants: [],
          });
        }
        const cat = catalogMap.get(catalogKey);
        if (n.type === 'COMPONENT_SET') {
          cat.key = n.key;
          cat.id = n.id;
        } else if (isVariant) {
          cat.variantCount++;
          if (cat.sampleVariants.length < 8) {
            cat.sampleVariants.push({ name: n.name, key: n.key });
          }
        }
      }
      if ('children' in n && Array.isArray(n.children)) {
        for (const c of n.children) stack.push(c);
      }
    }
  }
  components.sort((a, b) => a.fullName.localeCompare(b.fullName));
  const componentCatalog = [...catalogMap.values()].sort((a, b) =>
    a.page.localeCompare(b.page) || a.name.localeCompare(b.name),
  );

  const paintStylesRaw = figma.getLocalPaintStylesAsync ? await figma.getLocalPaintStylesAsync() : [];
  const textStylesRaw = figma.getLocalTextStylesAsync ? await figma.getLocalTextStylesAsync() : [];
  const effectStylesRaw = figma.getLocalEffectStylesAsync ? await figma.getLocalEffectStylesAsync() : [];

  const mapStyle = s => ({ key: s.key, id: s.id || null, name: s.name || '' });
  const paintStyles = paintStylesRaw.filter(s => s.key).map(mapStyle).sort((a, b) => a.name.localeCompare(b.name));
  const textStyles = textStylesRaw.filter(s => s.key).map(mapStyle).sort((a, b) => a.name.localeCompare(b.name));
  const effectStyles = effectStylesRaw.filter(s => s.key).map(mapStyle).sort((a, b) => a.name.localeCompare(b.name));

  return {
    schemaVersion: 2,
    project: meta.project || figma.root.name,
    updatedAt: new Date().toISOString(),
    pageCanvasHex: '#1E1E1E',
    files: {
      designSystem: meta.designSystemFileKey || figma.fileKey || null,
      app: meta.appFileKey || null,
      backOffice: meta.backOfficeFileKey || null,
      website: meta.websiteFileKey || null,
      explorations: meta.explorationsFileKey || null,
      archive: meta.archiveFileKey || null,
    },
    counts: {
      variables: variables.length,
      components: components.length,
      componentSetsAndSingles: componentCatalog.length,
      paintStyles: paintStyles.length,
      textStyles: textStyles.length,
      effectStyles: effectStyles.length,
    },
    variableKeys: variables.map(v => v.key),
    componentKeys: components.map(c => c.key),
    paintStyleKeys: paintStyles.map(s => s.key).sort(),
    textStyleKeys: textStyles.map(s => s.key).sort(),
    effectStyleKeys: effectStyles.map(s => s.key).sort(),
    paintStyles,
    textStyles,
    effectStyles,
    variables,
    componentCatalog,
    components,
    screens: meta.screens || [],
  };
}
