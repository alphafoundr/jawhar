---
name: visual-parity
description: Prove by image diff that a built screen matches its reference, either the Figma frame or the previous implementation. Use when Khalid says a screen should "look like Figma", before reporting UI work as done, and for migrations that must not change how anything looks.
---

# Visual parity

You own the match. The reference is the spec and you do not touch it. A match is proven by an image diff, not by eye.

1. **Fix the reference first.** For a migration, screenshot the current component in every state before changing anything. For a Figma match, export the frame at the device size and theme under test. No reference, no parity claim.
2. **State the tolerance before you start.** Two builds of the same code should diff to zero. A build against a Figma export will differ in font rendering and anti-aliasing, so name the allowed difference up front (for example a per-pixel threshold and no region larger than a few pixels) and do not move it later.
3. **Hold these rules.** No change to the diff tool to make a diff pass. No edit to the reference. No restructuring of the component only to move pixels. If the reference looks wrong, report it and stop on that screen.
4. **Go one screen at a time.** Shared primitives first, then each screen with one owner. Capture on the real surface: the running app on the device or browser, signed in as a test user, with realistic data.
5. **Diff, fix, repeat.** A difference above the tolerance is a fail. Look at where the pixels differ before changing code. Spacing, wrapping text and missing states are the usual causes.
6. **Keep the proof.** Save reference, capture and diff image for every screen at a path the report links.

Figma work follows the project's routing: reading and judging frames goes to the visual route.

## Report

Each screen with its diff result, the three images, the tolerance used, what is still above it, and where the references live.
