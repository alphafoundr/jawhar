# Output-Layer Verification

## Why source review is blind

When styling is transformed by a compiler, source code is an **intent**, not an artifact. Compilers,
bundlers, and preprocessors (Turbopack, Webpack, PostCSS, Tailwind JIT, CSS-in-JS extractors) rewrite
selectors, prune unused rules, hash class names, and resolve composition chains at build time.

A CSS module can declare valid `composes` directives, pass strict linters, satisfy TypeScript types,
and compile without warnings while the bundler **silently omits global classes from the emitted export**.
Reviewing the source `.module.css` file reveals nothing because the source is completely correct.
**Verification must examine the compiled output layer where final class maps are emitted.**

## The diagnostic: diff a control against the broken one

When a component renders without its base geometry (missing padding, borders, or text transforms), do
not guess at cascade overrides. Locate the emitted JavaScript module dictionary in your build output
(`.next/static/chunks/`, `dist/`, or server bundles) and perform a differential comparison against a
known working control.

```text
BEFORE:
  mediaTypeBadge: "admin-module__4WpgRW__mediaTypeBadge badge"                      <- control: global present, works
  badgeActive:    "admin-module__4WpgRW__badgeActive admin-module__4WpgRW__badge"   <- collision: global dropped
AFTER:
  badgeActive: "...badgeActive ...badgeBase badge"
  btnDanger:   "...btnDanger ...btnSecondary btn btn-tertiary btn-small"
```

In this production case, `mediaTypeBadge` functioned as the control: it composed the global `badge`
class without sharing its identifier name, and the emitted bundle preserved `"admin-module__...__mediaTypeBadge badge"`.
In contrast, `badgeActive` declared `composes: badge from global` while a local `.badge` rule existed;
the compiler resolved the identifier locally, omitting the global string entirely.

**The export dictionary is the single source of truth for class delivery.** If the global class string
is absent from the exported object, no browser runtime behavior or CSS rule can restore it.

## Inspecting the compiled export map

To inspect the emitted class mappings in a built artifact:

1. **Trigger a production build:** Run `next build` or `vite build` to generate compiled assets.
2. **Search the client chunk output:** In Next.js, search `.next/static/chunks/` for the module's export
   object or unique class hash prefix (e.g. `4WpgRW`).
3. **Diff the string values:** Verify that the string value associated with each key contains the expected
   space-separated list of scoped hashes and global token identifiers.

```javascript
// Example emitted module map in client chunk
export const styles = {
  // CORRECT: contains local hash, parent hash, and all global primitives
  btnDanger: "button_btnDanger__8x1a button_btnSecondary__8x1a btn btn-tertiary btn-small",
  // BROKEN: local collision dropped the global 'badge' class silently
  badgeActive: "admin_badgeActive__4Wpg admin_badge__4Wpg"
};
```

## The panic-masking trap, and why you census first

Compilers like Turbopack fail-fast: when encountering a syntax violation (such as `composes` inside a
non-simple selector like `.a, .b` or `.parent .child`), the compiler aborts on the **first offender**.

```text
Error: composes is only allowed within single class selectors
  --> src/styles/admin.module.css:42:3
```

Fixing that single file and immediately re-running the build creates a fatal false impression: the count
appears to be 1 when the true count across the codebase is 2 or 20. In production, this error mode
escaped staging and took deploys down for an entire day while all static type and token gates passed.

**Never execute a fix-and-rerun loop against a panicking compiler.** Run a dedicated static census
script across all stylesheets to enumerate every non-simple selector before applying the first patch.

## The detector bug, and the pre-processing rule

Automated gates that audit source files with regular expressions are vulnerable to syntax masking. In
production, an initial collision detector reported **67 rules** where the ground truth was **130 rules**,
because multi-line CSS comments preceding rules broke regex line anchors (`^` and `\s*`).

Two non-negotiable rules govern every static detector:

1. **Strip comments and literals while preserving line breaks.** Replace comment contents `/* ... */`
   and string literals with whitespace of identical character length and preserve every `\n`. Never
   strip characters or collapse lines, or line numbers in diagnostics will desynchronise from source.
2. **Validate every detector against a known positive.** Inject a synthetic defect into a test fixture,
   run the detector, verify that the failure count increases by exactly 1, and only then trust the tool.

```javascript
// Pre-processing pipeline for CSS source scanning
function sanitizeCssSource(source) {
  // Blank comments while preserving exact character offsets and line endings
  return source.replace(/\/\*[\s\S]*?\*\//g, (match) => {
    return match.replace(/[^\r\n]/g, ' ');
  });
}
```

## Generalising past CSS Modules

This failure mode is not unique to CSS Modules. Any build tool that transforms styling source into
runtime artifacts can silently drop rules or classes:

- **Tailwind CSS Content Purging:** Dynamic class generation (`text-${status}-600`) passes source review
  and runtime tests, but Tailwind's regex extractor fails to parse the interpolation, purging the class
  from the production stylesheet.
- **CSS-in-JS Static Extraction (Vanilla Extract, Linaria, Pigment):** Zero-runtime CSS extractors hoist
  static rules at build time. Dynamic expressions or unflattened style arrays can be dropped if closures
  cannot be resolved at compile time.
- **Sass `@extend` and PostCSS `@apply`:** Compilers silently drop selectors or generate invalid
  combinators when `@extend` is applied to complex nesting trees across module boundaries.

In every architecture, **assert against the compiled output bundle**, not the authored source files.

## Writing the gate

Automated gates must verify emitted build artifacts directly in CI pipelines. An effective output-layer
gate executes the production build, extracts exported class maps from bundle files, and verifies that:

1. Every composed molecule exports a non-empty string with all expected global and local tokens.
2. The total count of verified rules matches the expected static census number exactly.
3. Gates exit non-zero on missing global tokens and print explicit scan statistics to stdout.
