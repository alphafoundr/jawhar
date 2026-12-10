// Run inside use_figma (or the Alphafoundr Figma Ops plugin) to detect file bloat and misplaced pages.
async function auditBloat(options = {}) {
  const pageWarnThreshold = options.pageWarnThreshold ?? 15000;
  const fileWarnThreshold = options.fileWarnThreshold ?? 80000;
  const isCanonicalFile = options.isCanonicalFile ?? true;
  const suspectPagePattern = /\b(archive|old|backup|deprecated|copy|exploration|explorations|wip|scratch|drafts?)\b/i;

  if (figma.loadAllPagesAsync) await figma.loadAllPagesAsync();
  const pages = [];
  const flags = [];
  let totalLayers = 0;

  for (const page of figma.root.children) {
    let layers = 0;
    let instances = 0;
    let components = 0;
    const stack = [...(page.children || [])];
    while (stack.length) {
      const n = stack.pop();
      layers++;
      if (n.type === 'INSTANCE') instances++;
      if (n.type === 'COMPONENT' || n.type === 'COMPONENT_SET') components++;
      if ('children' in n && Array.isArray(n.children)) {
        for (const c of n.children) stack.push(c);
      }
    }
    totalLayers += layers;
    const entry = {
      id: page.id,
      name: page.name,
      topLevelCount: (page.children || []).length,
      layers,
      instances,
      components,
    };
    pages.push(entry);

    if (layers >= pageWarnThreshold) {
      flags.push({ pageId: page.id, pageName: page.name, layers, reason: `Exceeds page budget (${pageWarnThreshold} layers)` });
    }
    if (isCanonicalFile && suspectPagePattern.test(page.name)) {
      flags.push({ pageId: page.id, pageName: page.name, layers, reason: 'Archive or exploration page inside a canonical file' });
    }
  }

  pages.sort((a, b) => b.layers - a.layers);
  const overBudget = totalLayers >= fileWarnThreshold || flags.length > 0;

  return {
    fileName: figma.root.name,
    totalPages: pages.length,
    totalLayers,
    fileWarnThreshold,
    pageWarnThreshold,
    overBudget,
    flags,
    pages,
  };
}
