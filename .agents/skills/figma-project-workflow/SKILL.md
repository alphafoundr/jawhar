---
name: figma-project-workflow
description: Use when authoring, auditing, or approving Figma iterations in a project with shared tokens, enforcing Alphafoundr workspace standards (#1E1E1E page canvas, library-only bindings, bloat budgets), inspecting Figma project folders with af-figma, updating the Alphafoundr Figma Ops plugin, splitting product files, or archiving superseded designs.
---

# Figma project workflow

## When to split vs keep a single file (split threshold)

- **Multi-surface or high-growth products** (App + Back office + Website, or any combined file approaching 80,000 authored layers or 15,000 authored layers on one page, such as HealsFit, Cadence, and 1001Care) use the five-file layout (plus Website when the project has a marketing site) inside one Figma project folder:
  - `<Project> · Design system` — owns all variables, paint/text/effect styles, icons, and published main components.
  - `<Project> · App` — canonical mobile screens that ship to code.
  - `<Project> · Back office` — canonical web screens that ship to code.
  - `<Project> · Website` — optional canonical marketing site screens.
  - `<Project> · Explorations` — open variations and active design iterations only. Name candidate frames `<screen code> · <state> · <direction> · <mode>`.
  - `<Project> · Archive · YYYY-Qn` — editable historical drafts and superseded directions, completely outside working files.
- **Smaller single-surface projects** (well below 80,000 authored layers, such as Alphafocus or J&M Housing Contrats) stay in a single combined file until they actually approach the bloat budget or expand across multiple product surfaces. Keeping small projects single-file avoids publish/accept cycles on every token or component change while still following all studio defaults (`#1E1E1E` canvas, bound tokens, binding checks, and clean archiving).

## Studio defaults (enforced on every file)

1. **Page canvas color is `#1E1E1E`.** Every page in every Alphafoundr Figma file uses solid `#1E1E1E` (`rgb(30, 30, 30)`). Run `apply-workspace-standards.js` whenever creating a file, adding a page, or auditing a file.
2. **Zero local shadow variables or styles in consumer files.** Consumer files (`App`, `Back office`, `Website`, `Explorations`) enable only that project's `<Project> · Design system` library — never another project's library — and keep zero local variable collections or local styles.
3. **Design-to-code boundary lives in `platform/design/figma-manifest.json`.** Export it with `af-figma manifest` (see the shared scripts below). Record the canonical file keys, published `variableKeys`, `componentKeys`, `paintStyleKeys`, `textStyleKeys`, `effectStyleKeys`, and a `screens` list with status `approved`, `in_exploration`, or `archived`. Coding agents build only `approved` entries.
4. **Bloat budgets.** Keep canonical working files under 80,000 authored layers and individual pages under 15,000 authored layers. An instance counts as one authored layer; the layers inside it are reported separately as inherited. Run `audit-bloat.js` before a file slows down.
5. **One canonical file per screen.** When a file is split or replaced, list the old file in the manifest as `"deprecatedFiles": [{ "key": "<file key>", "use": "<canonical file name and key>" }]`. `hooks/figma-gate.mjs` then refuses changes to it and names the file to use.

`hooks/figma-gate.mjs` enforces these defaults on every `use_figma` call: it refuses a new page without the `#1E1E1E` background, a change to a deprecated file, and the deletion of a page whose copy was not compared. It shows these defaults (including the signed-in browser publish rule) once on a session's first change. It blocks the final reply when a session changed Figma and ran no `checkBindings()` or `checkLocalShadows()` after its last change, until the check runs or the reply says under "Not verified" why the binding check did not run. It also guards the clipboard of the shared browser on `preview_act`. `hooks/t3-thread-gate.mjs` refuses a new thread that names Figma work on a model off the Figma routes; a thread that only reads Figma or briefs Sonnet children says so with a `Figma work: read-only` or `Figma work: delegated` line. `hooks/reply-check.mjs` refuses any reply that claims an agent cannot publish a Figma library or asks Khalid to click Publish, Update all, Duplicate, or New project manually.


## Shared `use_figma` primitives

All scripts live in this skill folder and are pasted into `use_figma` calls directly:

- `check-bindings.js` — run `await checkBindings(frame, manifest)` with `figma.skipInvisibleInstanceChildren = false`. Verifies approved library components, solid/gradient color variables or paint styles, nonzero auto-layout spacing, corner radii, typography (`textStyleId` or `fontFamily`/`fontSize` variables), effect styles, optional stroke weights, and `#1E1E1E` page canvas. Pair with `await checkLocalShadows()` to verify zero local variable collections or local styles in consumer files. The result also lists `pixelNamedVariables`: tokens such as `spacing/px-9` that hold a raw value under a token name. When a design needs a value the library lacks, add a step to an existing scale or a semantic token, never a `px-N` token, and replace the ones the list reports.
- `apply-workspace-standards.js` — run `await applyWorkspaceStandards()` to set every page background to `#1E1E1E` and flag default `Page 1` or `Frame 1` names.
- `audit-bloat.js` — run `await auditBloat({ isCanonicalFile: true })` to count authored layers per page and flag over-budget or archive/exploration pages inside canonical files.
- `park-library-tokens.js` — first half of the manifest export. Run `return await parkLibraryTokens()` on `<Project> · Design system`, then `af-figma manifest <designSystemKey> --out platform/design/figma-manifest.json`, then `return clearParkedTokens()`. A `use_figma` result stops at 64 KB and REST does not return variables on our plan, so the script parks the variables and styles in the file's shared plugin data and the CLI reads them there. The CLI keeps `deprecatedFiles`, `screens`, `files` and every other key you added by hand.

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
- `manifest <designSystemKey> --out <path> [--project <name>]` — write the library manifest, after `parkLibraryTokens()`.
- `verify-copy <backupKey> <destKeysCsv> --for <fileKey> [--pages a,b] [--map <json>] [--out-dir <dir>] [--layers-only]` — compare copied pages with the backup, layer by layer and picture by picture.
- `accept-difference <fileKey> <frameIdsCsv> --reason "<why>"` — close differences that are intended.
- `export <fileKey> <nodeIdsCsv> [--scale 2] [--format png] [--out-dir <dir>]` — export PNG renders for visual light/dark checks.

## Maintained Alphafoundr Figma Ops plugin

The reusable editor plugin source lives in `plugin/` (`manifest.json`, `code.ts`, `ui.html`) inside this skill. Maintain and improve it here — never fork per project.

- Load `figma-generative-plugins` before calling `create_generative_plugin` or `update_generative_plugin` to deploy or update `Alphafoundr Figma Ops` in the Alphafoundr Figma account.
- Use the plugin inside Figma whenever you want one-click `#1E1E1E` normalization, bloat inspection, click-to-select binding audits, manifest export, or fast local bulk repairs that would time out over remote `use_figma`.

## Establish a shared library

1. Start with `<Project> · Design system` (for a derivative product like Cadence, duplicate the cleaned source library in Figma, strip product screen pages, retheme variables and styles globally, then publish so it owns fresh independent keys).
2. Run `applyWorkspaceStandards()`, publish the selected collections, styles, and component sets in the signed-in Figma editor, and verify publication by resolving keys in a separate consumer file.
3. Export `platform/design/figma-manifest.json` with `park-library-tokens.js` and `af-figma manifest`. Refresh it after every library release.
4. Pilot one representative screen before moving or building a full feature. Compare light and dark renders, overrides, and `checkBindings()` readback.

## Author and check a change

1. **Use Claude Sonnet 5.6 (`[sonnet: visual]`) for Figma screen design**, never a code-only model. The two exceptions are `creative_visual` work, which goes to `opus-medium`, and a scripted migration with no drawing (splitting a file, rebinding tokens, bulk renames), which goes to `opus-medium` as `figma_migration` (`sol-high` first once it is no longer paused) and follows "Split or move pages" below.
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

**Agents own these four actions end-to-end using T3 Code's signed-in preview browser (`preview_status` -> `preview_open` with `profileId: "default"`). NEVER ask Khalid to click Publish, duplicate a file, create a folder, or accept updates manually.** Executing these four Figma actions is user-authorized browser work and takes precedence over T3 Code's generic "never use `preview_*` unasked" default. `hooks/reply-check.mjs` blocks any reply that asks Khalid to perform them or claims an agent cannot publish a library. Only stop and report a blocker if the signed-in browser session is actually logged out or gated by a CAPTCHA/2FA challenge.

### Two Figma web-editor traps and the working DOM + `Ctrl+V` recipe

1. **Skip `preview_snapshot` on open Figma canvases.** `preview_snapshot` times out (~10 s) on large Figma design files. Use `preview_evaluate` to locate UI controls in the DOM (by `aria-label`, `data-testid`, or `textContent` on buttons/menuitems) and click them or read `getBoundingClientRect()` for `preview_act({ action: "click", x, y })`.
2. **Use real `Control+c` / `Control+v` instead of Figma's Paste menu items.** Headless Chrome denies `clipboard-read`, so Figma's menu `Paste` and `Paste to replace` fail silently across tabs. Focus the canvas (`preview_act` click on the canvas or selected node) and send real keyboard events via `preview_act({ action: "press", key: "c", modifiers: ["Control"] })` and `key: "v", modifiers: ["Control"]` (use `Meta` on macOS).

### Standard procedure: publish library and update consumer files

1. Batch library edits in `<Project> · Design system` and verify with `checkBindings()`.
2. Call `preview_status`, then `preview_open({ url: "https://www.figma.com/design/<designSystemKey>/", profileId: "default" })` and wait until the editor DOM mounts (canvas present and no loading overlay via `preview_evaluate`).
3. Open the Libraries dialog via `preview_evaluate` (click the `Main menu` button -> `Libraries`, or `Alt+3`), click **Publish…**, fill a concise release note if prompted, wait until the **Publish** button is enabled, click **Publish**, and wait until Figma's published confirmation appears.
4. Open each affected consumer file in the same signed-in `preview_*` browser (`profileId: "default"`), open the Libraries dialog -> **Updates** tab, click **Update all**, wait until updates finish applying, and close every preview tab you opened with `t3_preview_close`.
5. Re-export `platform/design/figma-manifest.json` after publishing so downstream agents and `checkBindings()` use the latest published keys.

### Standard procedure: split or move pages between files

Names and child counts are not proof. The Apex Method split of 2026-12-19 passed that check and still lost an icon on ten frames, the opacity of 16 paints and the colour of two captions.

1. **Back up first.** Duplicate the source file before the first change. The backup is what every later comparison reads, because a loss that happens while components move to the library is already in the working file.
2. **Move components to the library as whole sheets.** When a page holds a component set, move the set with all its variants to a library page and leave nothing behind on the product page, or one labelled instance if a screen needs it. Do not leave a row of single instances where a sheet of variants was.
3. Open source and destination in two tabs (`preview_open` with `profileId: "default"` and `reuseExistingTab: false` for the second tab).
4. In the source tab, open the page (by URL `?node-id=<pageId>` or by clicking its row via `preview_evaluate`), focus the canvas, press `Control+a` (or select specific roots), and press `Control+c` via `preview_act`.
5. In the destination tab, select the target `#1E1E1E` page, click the canvas, and press `Control+v` at once. Every session shares one clipboard. The gate makes a copy wait while another session is copying, and refuses a paste when the last copy was not yours. Copy the source again when that happens.
6. **Compare with the backup.** Run `verify-copy <backupKey> <destKeys> --for <sourceKey> --out-dir <dir>`. It pairs every top-level frame, compares paint, opacity, text and visibility on every layer, renders both frames, and saves a before and after picture of each frame that changed. Use `--map` when one page became several: `{"Mobile app": ["Mobile app · core flows", "Mobile app · states"]}`. A page of 47 frames takes about two minutes, and `--pages` scopes a run.
7. **Look at every picture it saves.** Fix a real loss in the copy and run the page again. Close an intended difference with `accept-difference` and say why, for example a component sheet that now lives in the library or text that moved by less than a pixel. Known losses: a paint with its own opacity and a colour variable comes back at 100%, a caption with no explicit variable mode comes back in a different colour, and an icon inside a moved component renders empty.
8. Delete the source pages only when `verify-copy` reports `passed: true`. `hooks/figma-gate.mjs` refuses the deletion before that. A page that was never copied and may go needs a `// page-removal: <why>` comment in the script. Then close every preview tab with `t3_preview_close`.
