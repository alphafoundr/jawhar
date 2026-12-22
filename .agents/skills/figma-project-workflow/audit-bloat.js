// Run inside use_figma (or the Alphafoundr Figma Ops plugin) to detect file bloat and misplaced pages.
function countDescendants(node) {
  let count = 0;
  const stack = 'children' in node && Array.isArray(node.children) ? [...node.children] : [];
  while (stack.length) {
    const n = stack.pop();
    count++;
    if ('children' in n && Array.isArray(n.children)) for (const c of n.children) stack.push(c);
  }
  return count;
}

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
    // Authored layers are the ones a person or agent placed. An instance counts as one
    // authored layer; the layers inside it come from its main component and are counted
    // separately as inherited, so a page of library instances is not reported as bloated.
    let layers = 0;
    let inherited = 0;
    let instances = 0;
    let components = 0;
    const stack = [...(page.children || [])];
    while (stack.length) {
      const n = stack.pop();
      layers++;
      if (n.type === 'COMPONENT' || n.type === 'COMPONENT_SET') components++;
      if (n.type === 'INSTANCE') {
        instances++;
        inherited += countDescendants(n);
        continue;
      }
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
      inherited,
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
