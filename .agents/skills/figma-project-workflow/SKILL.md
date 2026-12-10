---
name: figma-project-workflow
description: Use when authoring, auditing, or approving Figma iterations in a project with shared tokens, enforcing Alphafoundr workspace standards (#1E1E1E page canvas, library-only bindings, bloat budgets), inspecting Figma project folders with af-figma, updating the Alphafoundr Figma Ops plugin, splitting product files, or archiving superseded designs.
---

# Figma project workflow

Standardize every Alphafoundr product across five file roles (plus Website when the project has a marketing site) inside one Figma project folder:

- `<Project> · Design system` — owns all variables, paint/text/effect styles, icons, and published main components.
- `<Project> · App` — canonical mobile screens that ship to code.
- `<Project> · Back office` — canonical web screens that ship to code.
- `<Project> · Website` — optional canonical marketing site screens.
- `<Project> · Explorations` — open variations and active design iterations only. Name candidate frames `<screen code> · <state> · <direction> · <mode>`.
- `<Project> · Archive · YYYY-Qn` — editable historical drafts and superseded directions, completely outside working files.

## Studio defaults (enforced on every file)

1. **Page canvas color is `#1E1E1E`.** Every page in every Alphafoundr Figma file uses solid `#1E1E1E` (`rgb(30, 30, 30)`). Run `apply-workspace-standards.js` whenever creating a file, adding a page, or auditing a file.
2. **Zero local shadow variables or styles in consumer files.** Consumer files (`App`, `Back office`, `Website`, `Explorations`) enable only that project's `<Project> · Design system` library — never another project's library — and keep zero local variable collections or local styles.
3. **Design-to-code boundary lives in `platform/design/figma-manifest.json`.** Export it from `<Project> · Design system` with `export-library-manifest.js`. Record the canonical file keys, published `variableKeys`, `componentKeys`, `paintStyleKeys`, `textStyleKeys`, `effectStyleKeys`, and a `screens` list with status `approved`, `in_exploration`, or `archived`. Coding agents build only `approved` entries.
4. **Bloat budgets.** Keep canonical working files under 80,000 authored layers and individual pages under 15,000 layers. Run `audit-bloat.js` before a file slows down.

## Shared `use_figma` primitives

All scripts live in this skill folder and are pasted into `use_figma` calls directly:

- `check-bindings.js` — run `await checkBindings(frame, manifest)` with `figma.skipInvisibleInstanceChildren = false`. Verifies approved library components, solid/gradient color variables or paint styles, nonzero auto-layout spacing, corner radii, typography (`textStyleId` or `fontFamily`/`fontSize` variables), effect styles, optional stroke weights, and `#1E1E1E` page canvas. Pair with `await checkLocalShadows()` to verify zero local variable collections or local styles in consumer files.
- `apply-workspace-standards.js` — run `await applyWorkspaceStandards()` to set every page background to `#1E1E1E` and flag default `Page 1` or `Frame 1` names.
- `audit-bloat.js` — run `await auditBloat({ isCanonicalFile: true })` to count authored layers per page and flag over-budget or archive/exploration pages inside canonical files.
- `export-library-manifest.js` — run inside `<Project> · Design system` via `await exportLibraryManifest({ project: '<Project>' })` to produce `platform/design/figma-manifest.json`.

## Workspace & folder CLI (`af-figma`)

Figma's MCP operates per `fileKey` and cannot list team projects or read an entire project folder. Use `scripts/af-figma.mjs` with the vault credential `figma-personal-access-token`:

```bash
node ~/alphafoundr-skills/vault/vault.mjs run --env FIGMA_TOKEN=figma-personal-access-token -- \
  node skills/figma-project-workflow/scripts/af-figma.mjs <command>
```

Commands (uses Figma REST API v2 folders endpoints, defaulting to Alphafoundr team `1164594343267950801`):
- `whoami` — verify token access.
- `folders [teamId]` (alias `projects`) — list all project folders in the Alphafoundr team.
- `files <folderId>` — list all files in a project folder with keys and timestamps.
- `audit-folder <folderId> <ProjectName> [--website]` — verify which of the standard project files exist and list missing ones so `create_new_file` with `projectId` can create them.
- `comments <fileKey> [--unresolved]` — check unresolved comments before archiving or deleting frames.
- `export <fileKey> <nodeIdsCsv> [--scale 2] [--format png] [--out-dir <dir>]` — export PNG renders for visual light/dark checks.

## Maintained Alphafoundr Figma Ops plugin

The reusable editor plugin source lives in `plugin/` (`manifest.json`, `code.ts`, `ui.html`) inside this skill. Maintain and improve it here — never fork per project.

- Load `figma-generative-plugins` before calling `create_generative_plugin` or `update_generative_plugin` to deploy or update `Alphafoundr Figma Ops` in the Alphafoundr Figma account.
- Use the plugin inside Figma whenever you want one-click `#1E1E1E` normalization, bloat inspection, click-to-select binding audits, manifest export, or fast local bulk repairs that would time out over remote `use_figma`.

## Establish a shared library

1. Start with `<Project> · Design system` (for a derivative product like Cadence, duplicate the cleaned source library in Figma, strip product screen pages, retheme variables and styles globally, then publish so it owns fresh independent keys).
2. Run `applyWorkspaceStandards()`, publish the selected collections, styles, and component sets in the signed-in Figma editor, and verify publication by resolving keys in a separate consumer file.
3. Run `exportLibraryManifest()` and save the result to `platform/design/figma-manifest.json`. Refresh it after every library release.
4. Pilot one representative screen before moving or building a full feature. Compare light and dark renders, overrides, and `checkBindings()` readback.

## Author and check a change

1. **Use Claude Sonnet 5.5 (`[sonnet: visual]`) for Figma screen design**, never a code-only model.
2. **Explore the published library BEFORE drawing.** Read `componentCatalog`, `variables`, and `textStyles` in `platform/design/figma-manifest.json` (and inspect the component pages of `<Project> · Design system`). Instantiate published library components via `importComponentByKeyAsync` for shells, headers, tab bars, buttons, inputs, chips, badges, cards, tables, and icons. Never hand-draw UI chrome or raw vector icons when a library component exists; place genuinely missing components in a `Proposed components` section on the exploration page instead.
3. **Research Mobbin BEFORE drawing.** Search Mobbin (`search_screens`, `search_sections`, `search_flows`) for 2 to 3 structural references per key screen. Take structural hierarchy only (never copy styling or content) and cite the exact Mobbin ID in every frame's canvas label (`<screen> · <A|B|C> · Mobbin <id>`).
4. **Explore three structural layouts in `Explorations`, never in canonical files.** Draw three structurally distinct layouts (`A`, `B`, `C`) per key screen in `<Project> · Explorations`, plus Light/Dark/empty/attention states on the recommended layout. Never put unapproved exploration drafts directly into canonical `<Project> · App` or `<Project> · Back office`.
5. **Run the binding and library-instance gate before reporting.** Read back each changed frame with `checkBindings(frame, { ...manifest, minLibraryInstances: 3, checkRawIcons: true, checkPageCanvas: true })` and `checkLocalShadows()`, then inspect full screenshots of every frame. Require zero findings and zero unreviewed exceptions before promoting a candidate to `approved`.

## Close an iteration on approval

1. Check open comments via `af-figma.mjs comments <fileKey> --unresolved` before removing any frame.
2. Record the approval, winning frame, replaced frame, and archive link.
3. Move losing directions and replaced canonical frames into `<Project> · Archive · YYYY-Qn` (batched per milestone via the signed-in browser when editable cross-file copy is required), verify trees and both modes in the archive, then delete the obsolete roots from `Explorations`.
4. Update the canonical screen in place when possible to preserve node IDs, refresh `platform/design/figma-manifest.json` (`status: "approved"`), and re-read both active and exploration files to confirm cleanup landed.

## Four actions agents execute via the signed-in Figma browser (NEVER ask Khalid to click)

Figma's MCP, REST API, and Plugin API intentionally block four workspace actions: creating a new team project folder, duplicating an existing file, publishing a library or accepting library updates in consumer files, and copying editable frames across two files.

**Agents own these four actions end-to-end using T3 Code's signed-in preview browser (`preview_status` -> `preview_open` with `profileId: "default"`). NEVER ask Khalid to click Publish, duplicate a file, create a folder, or accept updates manually.** Only stop and report a blocker if the signed-in browser session is actually logged out or gated by a CAPTCHA/2FA challenge.

Standard procedure for publishing a library and updating consumer files:
1. Batch library edits in `<Project> · Design system`, verify with `checkBindings()`, then open `<Project> · Design system` in the signed-in `preview_*` browser (`profileId: "default"`).
2. Open the Libraries dialog (`Alt+3` or Assets -> Libraries icon), click **Publish...**, write a concise release note, click **Publish**, and wait until Figma confirms publication completed.
3. Open each affected consumer file in the same signed-in `preview_*` browser, open the Libraries / Updates modal, click **Update all**, verify updates apply, and close the preview tab when done.
4. Re-export `platform/design/figma-manifest.json` after publishing so downstream agents and `checkBindings()` use the latest published keys.
