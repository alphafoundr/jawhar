// Run inside use_figma (or the Alphafoundr Figma Ops plugin) to apply Alphafoundr studio defaults.
// Enforces #1E1E1E page background on every page and flags unnamed/default pages or stray frames.
async function applyWorkspaceStandards(options = {}) {
  const hex = (options.pageCanvasHex || '#1E1E1E').replace('#', '');
  const r = parseInt(hex.slice(0, 2), 16) / 255;
  const g = parseInt(hex.slice(2, 4), 16) / 255;
  const b = parseInt(hex.slice(4, 6), 16) / 255;
  const targetPaint = { type: 'SOLID', color: { r, g, b }, opacity: 1, visible: true };
  const tolerance = 0.005;

  if (figma.loadAllPagesAsync) await figma.loadAllPagesAsync();
  const pages = options.currentPageOnly ? [figma.currentPage] : [...figma.root.children];

  const updatedPages = [];
  const alreadyStandardPages = [];
  const warnings = [];

  for (const page of pages) {
    const bgs = Array.isArray(page.backgrounds) ? page.backgrounds.filter(p => p.visible !== false) : [];
    const matches =
      bgs.length === 1 &&
      bgs[0].type === 'SOLID' &&
      Math.abs((bgs[0].color?.r ?? -1) - r) <= tolerance &&
      Math.abs((bgs[0].color?.g ?? -1) - g) <= tolerance &&
      Math.abs((bgs[0].color?.b ?? -1) - b) <= tolerance;

    if (matches) {
      alreadyStandardPages.push({ id: page.id, name: page.name });
    } else {
      if (!options.dryRun) page.backgrounds = [targetPaint];
      updatedPages.push({ id: page.id, name: page.name });
    }

    if (/^Page\s+\d+$/i.test(page.name.trim())) {
      warnings.push({ id: page.id, name: page.name, reason: 'Rename default page name' });
    }
    for (const child of page.children || []) {
      if (/^(Frame|Rectangle|Group)\s+\d+$/i.test(child.name.trim())) {
        warnings.push({ id: child.id, name: child.name, page: page.name, reason: 'Rename default top-level layer' });
      }
    }
  }

  return {
    pageCanvasHex: '#' + hex.toUpperCase(),
    dryRun: Boolean(options.dryRun),
    totalPages: pages.length,
    updatedPages,
    alreadyStandardPages,
    warnings,
  };
}
