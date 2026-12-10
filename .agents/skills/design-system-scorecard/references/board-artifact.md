---
name: board-artifact
description: Schema, rendering standards, command assertion requirements, and full worked examples for the scannable scorecard board deliverable.
---

# Scorecard board artifact

## The deliverable contract

The scorecard board is the primary deliverable of this skill. The headline percentage is merely its
summary. A valid scorecard consists of **a scannable table of asserted rows**, where every finding
links directly to an executable command.

A working audit board across an enterprise codebase comprises dozens of scannable rows covering
every layer from build gates to typography and interaction states. The headline sits on top of
these rows as a fast index, never as a substitute.

### Governing rule
**Every status must be ASSERTED by a command, never typed by the agent that writes the board.** A
hand-typed status is an unverified claim, and a board that lies is worse than no board. If a command
was not executed in the current session, its row status must be marked `UNVERIFIED`.

## Row schema

Each row in the scorecard board must carry exactly these six fields:

| Field | Description | Constraint |
|---|---|---|
| `Layer` | Stack tier (L0–L6) | Fixed enumeration: `Hard Gates`, `Primitives`, `Icons`, `Semantics`, `Theme Parity`, `Molecules`, `Organisms`, `A11y` |
| `Check / item` | Specific property or component checked | Verifiable target name |
| `Census` | Verified ratio or literal count | Format: `N / M (X%)` or raw count |
| `Status` | Verification outcome | Exactly one of: `PASS`, `FAIL`, `UNVERIFIED`, `CAPPED` |
| `Proof command` | Exact command that generated the number | Reproducible shell command |
| `Next action / skill` | Target skill to resolve failure | Valid skill name from the dispatch router |

## Status definitions

- **PASS**: Mechanical census confirms 100% compliance or exceeds layer threshold (≥90%).
- **FAIL**: Verified raw values, missing tokens, broken build, or failed test assertions.
- **UNVERIFIED**: Check requires human judgment or AST tools unavailable in the current pass.
- **CAPPED**: Layer is otherwise passing but held down by a foundational hard-gate failure.

## Handling unverified rows

When a check cannot be executed (e.g., missing headless browser for computed contrast, or missing
AST parser for JSX slots):
- Set `Status` to `UNVERIFIED`.
- Record the exact failure reason in the `Census` column (e.g., `Harness not configured`).
- Do not interpolate or guess a pass percentage. An honest unverified row protects the team from
  false confidence.

## Worked board example

Below is a complete scorecard board artifact evaluated on a clean throwaway worktree:

```markdown
# Design System Scorecard: Project Alpha
Commit: `8f3b21c` | Tree: Clean worktree (`/tmp/ds-scorecard-8f3b21c`) | Date: 2026-08-28

### Headline Score: 40% (CAPPED)
> **HARD GATE ACTIVE:** Production build failed. Score is capped at 40% until resolved.
> **Next Immediate Action:** Run `component-composition` or inspect bundler config to resolve build error.

| Layer | Check / item | Census | Status | Proof command | Next action / skill |
|---|---|---|---|---|---|
| L0: Hard Gates | Production Build | Exit Code 1 | FAIL | `npm run build` | `component-composition` |
| L0: Hard Gates | Token Gate Harness | 0 failures | PASS | `npm run check:tokens` | None (Passing) |
| L1: Primitives | Raw Hex Colors | 12 / 1,420 (99%) | PASS | `grep -rohE '#[0-9a-fA-F]{3,8}' src \| wc -l` | `design-tokens` |
| L1: Primitives | Bare Pixel Spacing | 45 / 890 (95%) | PASS | `grep -rohE ':\s*[0-9]+px' src/styles \| wc -l` | `design-tokens` |
| L1: Primitives | Raw Line Heights | 180 raw / 1,074 tok | FAIL | `grep -rohE 'line-height:\s*[0-9]+' src \| wc -l` | `design-tokens` |
| Icons | Icon Set Ownership | 3 unvendored | FAIL | `grep -rn 'lucide-react' src \| wc -l` | `icon-system` |
| L2: Semantics | Semantic Aliasing | 312 / 340 (92%) | PASS | `grep -rohE 'var\(--color-[a-z]+' src \| wc -l` | `interface-inventory` |
| L2: Semantics | Elevation / Shadows | 8 raw box-shadows | FAIL | `grep -rohE 'box-shadow:\s*0' src \| wc -l` | `interface-inventory` |
| L3: Theme Parity | Dark Mode Parity | 48 / 48 keys | PASS | `node scripts/check-theme-parity.js` | None (Passing) |
| L4: Molecules | Button Base Reach | 18 / 18 sites | PASS | `grep -rn '<Button' src \| wc -l` | None (Passing) |
| L4: Molecules | Card Base Reach | 8 / 22 (36%) | FAIL | `node scripts/audit-card-composition.js` | `component-composition` |
| L5: Organisms | Modal Slot Binding | 4 / 6 (67%) | UNVERIFIED | `node scripts/audit-modal-slots.js` | *No skill yet; report gap* |
| L6: Accessibility | Light Contrast (AA) | 100% pass | PASS | `node scripts/check-contrast.js --mode=light` | None (Passing) |
| L6: Accessibility | Dark Contrast (AA) | 2 failures | FAIL | `node scripts/check-contrast.js --mode=dark` | `accessibility-testing` |
| L6: Accessibility | Focus Ring Coverage | Unverified | UNVERIFIED | `npm run test:a11y:focus (no script)` | `accessibility-testing` |
```

If evaluated against an uncommitted working tree upon explicit request, the header must be
prefixed with `PROVISIONAL — DIRTY TREE` and include the output of `git status --porcelain`.

## Board integrity verification

Before presenting the board artifact to a user or downstream agent:
1. **Spot-check proof commands:** Re-execute at least three proof commands at random and verify the
   outputs match the table verbatim.
2. **Reject hand-typed claims:** Confirm no row contains placeholder strings, TODO markers, or
   un-executed claims.
3. **Verify dispatch alignment:** Confirm that the dispatch recommendation points strictly to the
   lowest failed or capped layer in the stack.
4. **Preserve scannability:** Maintain fixed column formatting so a reader can scan all checks
   without horizontal drift.
