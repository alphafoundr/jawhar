---
name: scoring-model
description: Mathematical formulas, layer weightings, hard-gate capping rules, census derivation methods, and reproducibility contracts for the design system scorecard.
---

# Scoring model and arithmetic

## Principles of measurement

A scorecard score is **a derived fact, never a stored value**. Two independent agents executing this
model against the same commit SHA must produce identical numbers and identical boards.

### Census vs. stored budget
Stored budget files (`budget.json`, gate configurations, historical audit logs) represent the
project's target claims, not its real state. Every number in the scoring model must be derived
directly from source files via mechanical census commands executed during the evaluation run.

```text
layer score % = tokenised references / (tokenised references + raw literals) * 100
```

A file that contains 10 token references and 90 raw hex codes scores 10%, regardless of whether an
allowlist budget permits 90 raw values.

## Layer metrics and calculation

| Layer | Census metric | Measurement method | Weight in composite |
|---|---|---|---|
| **L0: Hard Gates** | Build exit code, test exit code, gate mutation | Binary (0 / 1) | Gating Cap |
| **L1: Primitives** | Primitive token usages vs unbound literals (`#hex`, `px`, bare ms) | Mechanical grep / AST | 20% |
| **Icons** | Forked/vendored primitive icon usages vs package imports/raw SVGs | Mechanical grep / AST | 10% |
| **L2: Semantics** | Semantic token usages vs raw primitive tokens in UI | Mechanical grep / AST | 20% |
| **L3: Theme Parity** | Resolving semantic keys per mode / total semantic keys | Key matrix diff | 15% |
| **L4: Molecules** | Component base adoption vs detached / custom leaf styling | Call-site AST census | 15% |
| **L5: Organisms** | Structural composition compliance across views | Call-site pattern audit | 5% |
| **L6: Accessibility** | Computed contrast pass rate across both light and dark modes | Runtime / static DOM scan | 15% |

### Census derivations by layer

- **L1 Primitives:** Count raw literals across stylesheets and JSX `style={{ }}` objects. Classify
  chromatic vs neutral paints. Exclude non-UI assets (logos, animations, brand art).
- **Icons:** Count unvendored icon package imports and stray inline SVGs on the icon grid.
- **L2 Semantics:** Grep all CSS variable references (`var(--*)`). A direct call to a primitive token
  (e.g., `var(--color-blue-500)`) inside a component declaration is counted as an un-aliased defect.
- **L3 Theme Parity:** Extract all semantic token keys across `light.css`, `dark.css`, and contrast
  themes. Parity is the size of the intersection divided by the size of the union — keys defined in
  every mode, over keys defined in any mode.
- **L4 Molecules:** Count call sites of core primitives (Button, Input, Card) against raw HTML tags
  or detached styled wrappers that duplicate primitive logic.

### Handling UNVERIFIED layers
If a layer cannot be mechanically evaluated and has not undergone an explicit judgment pass:
- The layer score is recorded as `UNVERIFIED`.
- It contributes 0 to the numerator and its weight is removed from the denominator of the composite
  average.
- The headline score is marked with a `* (Incomplete)` suffix.
- If more than two layers are `UNVERIFIED`, the composite score is superseded by `UNVERIFIED`.

## Hard-gate capping rules

Hard gates do not average into the score. They act as **upper bounds (caps)** on the final
headline figure. Even if every design token and component is 100% compliant, a failure at the
foundation limits what can be trusted. The capped value must be low enough that no reader mistakes
the project for healthy.

Caps are applied in strict precedence order:

1. **Production Build Red (Cap = low bound, e.g. 40%):** If `npm run build`, `flutter build`, or the
   production bundler exits non-zero, the overall score is capped to a failing baseline (40%),
   regardless of layer scores. Nothing below a failing build is reliably measurable.
2. **Gate Execution Failure / Vacuous Gate (Cap = 50%):** If automated gates cannot run, error out,
   or pass vacuously (fail to catch an injected synthetic defect), the score is capped at **50%**.
3. **Severe Accessibility / Contrast Failure (Cap = 60%):** If core navigation or primary actions
   fail WCAG AA / APCA contrast in either shipping mode, the score is capped at **60%**.
4. **Theme Parity Failure (Cap = 70%):** If a shipping theme mode has missing token bindings that
   cause fallback to undefined CSS variables, the score is capped at **70%**.

```text
final score = min( composite layer average, lowest active hard-gate cap )
```

## Worked example: 94% vs. 40%

Consider a project with healthy token adoption and component libraries, but with a broken CSS
bundling configuration:

```
Primitives (L1):     96% (weight 0.20 -> 19.20)
Icons:               100% (weight 0.10 -> 10.00)
Semantics (L2):      98% (weight 0.20 -> 19.60)
Theme Parity (L3):   100% (weight 0.15 -> 15.00)
Molecules (L4):      91% (weight 0.15 -> 13.65)
Organisms (L5):      89% (weight 0.05 -> 4.45)
Accessibility (L6):  88% (weight 0.15 -> 13.20)

Naive Weighted Average: 95.10% -> 95% (or 94% unweighted)
```

**Hard Gate Status:**
- `npm run check:tokens`: PASS (every token gate green)
- `npm run test`: PASS (lint and unit tests green)
- `npm run build`: FAIL (Bundler panic: CSS `composes` on non-simple selector)

**Evaluation:**
- The naive calculation yields 94%, presenting a dangerous illusion of production readiness.
- Cap Rule 1 applies: Production Build is RED.
- **Reported Score: 40% [CAPPED BY BUILD FAILURE]**
- **Dispatch Action:** Stop all token and component work. Fix the production build first.

## Total voiding conditions

A scorecard evaluation is completely VOID (returns `INVALID_RUN`) under any of the following:

- **Dirty Working Tree:** Quoting a score from a dirty tree without the `PROVISIONAL` tag.
- **Stored Count Reliance:** Any metric loaded from a cache or JSON summary rather than computed.
- **Untestable Harness:** The test harness cannot execute on the host machine.
- **Vacuous Gate Suite:** Verification passes when an unmapped token is injected into source.

## Reproducibility contract

To ensure reproducibility across agents and CI runners:
- All file listings must be sorted alphabetically before computing ratios (`git ls-files | sort`).
- Shell commands must use exact regexes with explicit file inclusion flags.
- Every count must be accompanied by its generating command in the board artifact.
- Two runs on the same Git commit must yield identical numbers down to the single digit.
