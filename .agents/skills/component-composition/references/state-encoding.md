# State Encoding and Selector Ladders

## Overview

At the molecule tier, interactive components (inputs, selects, buttons) must encode multiple concurrent
states: empty, filled, hover, focus, error, disabled, and readonly. State encoding fails when mechanisms
are overloaded or when visual signals collide.

Two fundamental laws govern state representation across all design system components:

## Law 1 — one mechanism per job

A visual mechanism (border, outline, background, shadow) must perform exactly one architectural role.

### The doubled-ring defect
In a production form audit, a focused text input displayed a border, a 3px brand-colored `box-shadow`,
and the browser's global `:focus-visible` outline at `outline-offset: 2px` simultaneously. The 3px
shadow filled the exact 2px gap between border and outline, welding the decorative shadow and the
accessibility ring into a single thick, doubled ring.

Meanwhile, empty inputs and filled inputs looked completely identical. The loudest state in the entire
component carried the least information.

```css
/* elsewhere — the global accessibility affordance, correct and not the component's to set */
:focus-visible { outline: 2px solid var(--focus-ring); outline-offset: 2px; }

/* BROKEN: the component adds two more rings on top of the one it already gets */
.input:focus {
  border-color: var(--border-focus);
  box-shadow: 0 0 0 3px var(--brand-subtle); /* fills the outline's 2px offset — this is the weld */
}
```

Note where the outline comes from. The component never declared it; it inherited it from the global
rule, which is correct. The defect is that the component then added a shadow sized to close the gap
the offset deliberately opened.

### The assignment
Assign unambiguous responsibilities to each CSS mechanism:

- **Border:** Encodes the component's own state exclusively (`empty`, `filled`, `hover`, `focus`, `error`).
- **Outline:** Encodes keyboard focus ONLY via the global `:focus-visible` rule (`outline: 2px solid; outline-offset: 2px;`).
  Never decorative, this is the dedicated accessibility affordance.
- **Shadow:** Retired completely as a state device.

Removing the `box-shadow` is what separates the rings. The shadow was the weld, not the border.

## Law 2 — orthogonal states must not share a mechanism

States that exist independently must not compete for the same visual property. For example, `empty-vs-filled`
is orthogonal to `focus-vs-error`. If both attempt to control the `border-color`, two distinct semantic
meanings fight for the exact same pixel.

## Measurement inverts the design

The initial visual design proposal dictated that an empty input's border should recede to create a cleaner
canvas. When measured against the input's surface background, the candidate token resolved to a contrast
ratio of **1.17:1** — an invisible boundary and a direct failure of WCAG 2.1 SC 1.4.11 (Non-text Contrast,
requiring 3:1 against adjacent surfaces).

```text
CANDIDATE CONTRAST AUDIT:
  Empty border candidate:   1.17:1   -> FAIL (WCAG 1.4.11 requires 3.0:1)
  Filled value contrast:    4.50:1 (dark) / 3.02:1 (light) -> PASS
```

**Measurement inverted the design model.** Instead of the empty field receding, the **filled state
steps back**. When a field is filled, the user's entered text provides the primary visual anchor and
satisfies content contrast. The empty field retains the full-strength 3:1+ boundary so users can identify
the input target.

**Measure the candidate token before committing to the visual treatment.** Let the contrast numbers
choose which state recedes.

## Source order is the ladder

When every state selector shares the same specificity class weight `(0, 2, 0)`, CSS source order
strictly determines cascade precedence. Equal specificity is not an issue to resolve; it is what keeps
the cascade predictable and inspectable.

Selectors must be written and commented as an explicit ladder:

```css
/* Specificity Ladder (0,2,0) — evaluated top to bottom */
.input:placeholder-shown { border-color: var(--border-empty); }     /* 1. Empty */
.input:not(:placeholder-shown) { border-color: var(--border-fill); } /* 2. Filled */
.input:hover { border-color: var(--border-hover); }                 /* 3. Hover */
.input:focus { border-color: var(--border-focus); }                 /* 4. Focus */
.input[aria-invalid="true"] { border-color: var(--border-error); }   /* 5. Error */
.input:disabled { border-color: var(--border-disabled); }           /* 6. Disabled */
.input[readonly] { border-color: var(--border-readonly); }          /* 7. Readonly */
```

## A state needs a selector that can reach it

A state cannot be styled if the browser cannot select it. The `:placeholder-shown` pseudo-class is the
only native CSS mechanism to detect an empty field, but it matches nothing unless a `placeholder`
attribute is present in the DOM.

A single whitespace string (`" "`) serves as the standard carrier attribute:

- It renders no visible text in the browser.
- It introduces no translatable strings into application bundles.
- It is not announced as an accessible label by screen readers.

In React primitives, spread the fallback placeholder **before** the caller's props:

```tsx
export function TextInput({ className, ...props }: TextInputProps) {
  return (
    <input
      type="text"
      placeholder=" " /* State carrier fallback */
      {...props}      /* Real placeholder overrides fallback */
      className={clsx(styles.input, className)}
    />
  );
}
```

**If a state cannot be selected natively, give it a structural selector.** Never force consuming
developers to manually manage `.isEmpty` utility classes in caller code.

## Retiring a mechanism retires its dependents

When a visual mechanism like `box-shadow` is retired from state indication, audit and remove all
secondary code that depended on it:

1. **Transition Lists:** Remove `box-shadow` from `transition: border-color 0.15s, box-shadow 0.15s`.
   Animating a property that is never modified wastes GPU cycles.
2. **Cancellation Overrides:** Delete overrides like `[readonly]:focus { box-shadow: none; }` that
   existed solely to suppress shadows introduced by the base rule.

An override whose only job was canceling a deleted declaration is dead weight. Sweep and eliminate it.

## Disabled controls are exempt

Under WCAG 2.1 SC 1.4.3 and 1.4.11, **controls in a disabled state are explicitly exempt from minimum
contrast requirements**. Do not attempt to artificially increase the contrast of disabled borders or text
to meet 3:1 or 4.5:1. Raising disabled contrast confuses users by making inactive inputs appear interactive.
