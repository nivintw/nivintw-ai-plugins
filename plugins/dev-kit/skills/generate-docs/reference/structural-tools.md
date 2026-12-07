# Structural tools and page-anatomy playbook

Detailed guidance for choosing MkDocs Material structural tools, splitting large references,
and keeping markdown auto-fixers from damaging docs structure. Consulted by `generate-docs`
whenever authoring or restructuring pages.

## Structural tools

Material ships far more than paragraphs, tables, and admonitions — reach for the tool that
matches the content's actual shape, not the one that's easiest to default to. Each earns its
place with a concrete need already present in the content; don't add one speculatively.

- **Grid cards** (`<div class="grid cards" markdown>` + `attr_list`) — a set of peer items
  each worth a glance and a link (a landing page's list of plugins/modules/packages) reads
  far better as a card grid with a one-line blurb each than a bulleted list. Needs
  `attr_list` + `md_in_html` in `markdown_extensions`. Two finish details users notice:
  make the **whole card** the click target, not just the title text (stretched-link pattern:
  the title link grows an `::after` overlay with the card as positioned ancestor; other links
  in the card stay clickable above it via `z-index`), and when the item count leaves a dead
  cell in the grid (3 cards, 2 columns), let the last card span the row
  (`li:last-child:nth-child(odd) { grid-column: 1 / -1 }`) so the block closes cleanly.
- **Content tabs** (`=== "label"`, `pymdownx.tabbed` with `alternate_style: true`) — when a
  reader picks exactly one of several equivalent paths (marketplace install vs. local clone;
  per-OS commands), tabs let them see their own path without scanning past the others.
  **Real footgun:** tab content nests like a list continuation (4-space indent) — a linter
  that doesn't know this convention (rumdl's `MD046`, in this fleet) will "fix" the
  indentation by wrapping the tab's prose in stray fences, destroying the structure. If the
  repo's markdown linter flags this, suppress it per-file (`per-file-ignores`), not by
  breaking the tab markup.
- **A relationship diagram (hand-built HTML/CSS, not Mermaid)** — when several
  commands/components delegate to, feed into, or gate each other (an orchestrator calling
  sub-skills, a pipeline of stages), *that relationship is the actual point* and prose alone
  under-sells it. For small graphs (≲10 nodes), **hand-build the diagram as HTML/CSS styled
  from the theme's own CSS custom properties** rather than reaching for Mermaid: Mermaid
  `click` directives wrap node labels in `<a>` so the site's link color overrides declared
  text color, edge labels hardcode a light background while inheriting page text color
  (illegible in dark schemes), and Material force-shrinks wide SVGs. A hand-built component
  uses theme CSS variables (working in both color schemes automatically), at most one
  accent-emphasized node (the orchestrator), real links, border/pseudo-element connectors,
  and `overflow-x: auto` for narrow screens. Reserve Mermaid for genuinely large graphs where
  auto-layout is unavoidable — and never combine `click` directives with colored `classDef`
  fills. Always draw from what the code actually does, never an idealized architecture.
- **Icons** (`pymdownx.emoji` scoped to Material's own `material.extensions.emoji` index —
  `:material-*:`/`:octicons-*:` glyphs, never literal emoji faces) — use to aid scanning a
  card grid or nav tree, not to decorate standalone headings.
- **Tables** — comparing several peers across the same few dimensions (command name +
  one-liner, feature matrix). Don't use a table for a flowing narrative.
- **Admonitions** (`!!! note`/`!!! tip`, `??? note` for collapsible) — a caveat, design
  rationale, or aside that would otherwise interrupt the main narrative. Not a substitute for
  explaining the main content well.

## Auditing markdown auto-fixers

Docs-site conventions trip general-purpose markdown linters in predictable ways, and an
auto-fix can silently destroy structure:

- A frontmatter `title:` can count as an implicit H1 so the fixer demotes every real heading
  on the page (`MD025`-style).
- Adjacent italic runs (`*"try this"*, *"or this"*`) can misparse so the fixer deletes
  separator spaces (`MD037`-style).
- Tab-content indentation gets rewrapped in stray fences (`MD046`).

Suppress these per-file for the docs tree — and make sure globs actually cover
**subdirectories** (`docs/*.md` silently misses `docs/section/*.md`; a pinned linter version
may not support `**`, so add explicit per-subdirectory globs when in doubt). After any gate
run whose markdown fixer modified docs files, diff those files before shipping — never assume
an auto-fix was harmless.

## Splitting large references + fixed page anatomy

**When a topic has many enumerable, individually-substantial sub-items — commands,
subcommands, endpoints, config keys each with real detail — split into a landing page
(overview, shared context, summary table linking out) plus one page per sub-item, rather than
defaulting to `###`-per-item on a single page.** A persistent sidebar entry per item beats a
shared on-page TOC, search hits land directly on the right page, and no page grows into a
wall of text. Collapsible sections (`??? note` per item on one page) were tried and
rejected: they hide the wall of text without removing it.

**Give every split-out page the same fixed anatomy** so short pages still read as complete:

1. **Lead** (1–3 sentences stating the item's role)
2. **Usage** (fenced block of invocation forms plus natural-language equivalents)
3. **What it does** (distilled mechanics — numbered list for a sequence, small table for
   modes/phases; fixed section name)
4. **When to reach for it** (judgment guidance: when, when not, versus which sibling)
5. **Related** (2–4 links with a one-line why each; keep links **bidirectional** — if A cites
   B, sweep to see if B owes A a link back)

Reserve at most one boxed admonition per page for *the* gotcha. Distill from the item's
source of truth so each page is readable in under two minutes — never paste source wholesale.

**Don't lock into "minimal" as a permanent stance.** Re-ask "is this the best this can be?"
as content accumulates — a structural tool that would be speculative at 3 pages may be the
right call at 15.
