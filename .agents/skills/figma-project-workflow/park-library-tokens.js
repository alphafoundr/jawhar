// Run inside use_figma on <Project> · Design system, before `af-figma manifest`.
//
// The REST API does not return variables on our plan, and a use_figma result stops at 64 KB, so a
// large library cannot be returned to the agent. This parks the variables and styles in the file's
// shared plugin data, where `af-figma manifest` reads them over REST. Run clearParkedTokens() after.
const PARK_NS = 'alphafoundr';
const PARK_SIZE = 20000;

async function parkLibraryTokens() {
  const collections = await figma.variables.getLocalVariableCollectionsAsync();
  const names = new Map(collections.map(c => [c.id, c.name]));
  const style = s => [s.key, s.id, s.name];
  const data = JSON.stringify({
    variables: (await figma.variables.getLocalVariablesAsync())
      .filter(v => v.key)
      .map(v => [v.key, v.name, v.resolvedType, names.get(v.variableCollectionId) || v.variableCollectionId]),
    paint: (await figma.getLocalPaintStylesAsync()).filter(s => s.key).map(style),
    text: (await figma.getLocalTextStylesAsync()).filter(s => s.key).map(style),
    effect: (await figma.getLocalEffectStylesAsync()).filter(s => s.key).map(style),
  });
  clearParkedTokens();
  const parts = Math.ceil(data.length / PARK_SIZE);
  for (let i = 0; i < parts; i++) {
    figma.root.setSharedPluginData(PARK_NS, `tokens${i}`, data.slice(i * PARK_SIZE, (i + 1) * PARK_SIZE));
  }
  figma.root.setSharedPluginData(PARK_NS, 'tokensParts', String(parts));
  return { parts, characters: data.length };
}

function clearParkedTokens() {
  for (const key of figma.root.getSharedPluginDataKeys(PARK_NS)) {
    if (key.startsWith('tokens')) figma.root.setSharedPluginData(PARK_NS, key, '');
  }
  return figma.root.getSharedPluginDataKeys(PARK_NS);
}
