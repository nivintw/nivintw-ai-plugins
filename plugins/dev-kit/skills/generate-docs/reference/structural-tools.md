# Structural tools and page-anatomy playbook

Detailed guidance for choosing Astro Starlight and MDX structural tools, splitting large
references, and keeping markdown linters from damaging docs structure. Consulted by
`generate-docs` whenever authoring or restructuring pages.

## Structural tools

Starlight ships rich built-in components alongside full Astro/MDX support — reach for the
tool that matches the content's actual shape, not the one that's easiest to default to. Each
earns its place with a concrete need already present in the content; don't add one
speculatively. Use `.md` for straightforward prose/tables/asides and `.mdx` when a page
imports Starlight or custom Astro components.

- **Card grids** (`<CardGrid>`, `<Card>`, `<LinkCard>` from `@astrojs/starlight/components`)
  — a set of peer items each worth a glance and a link (a landing page's list of plugins,
  modules, or packages) reads far better as a card grid with a concise blurb each than a
  bulleted list. Use `<LinkCard>` when the entire card navigates to one destination (making
  the whole card the click target automatically); use `<Card title="..." icon="...">` when a
  card carries richer body content or multiple links. When an odd number of cards sits in a
  2-column grid, keep visual balance (e.g. a subtle custom CSS rule or `stagger` only when
  intentional).
- **Content tabs** (`<Tabs>` + `<TabItem label="...">` from `@astrojs/starlight/components`)
  — when a reader picks exactly one of several equivalent paths (install method, harness,
  per-OS commands), tabs let them see their own path without scanning past the others. Add
  `syncKey="..."` when the same choice repeats across pages (e.g. harness or OS).
- **A relationship diagram (hand-built Astro component, not Mermaid)** — when several
  commands/components delegate to, feed into, or gate each other (an orchestrator calling
  sub-skills, a pipeline of stages), *that relationship is the actual point* and prose alone
  under-sells it. For small graphs (≲10 nodes), **hand-build the diagram as a scoped Astro
  component (`docs/src/components/<Name>.astro`) styled with Starlight's CSS custom
  properties** (`--sl-color-bg-nav`, `--sl-color-hairline`, `--sl-color-text`,
  `--sl-color-accent`, `--sl-color-accent-low`, `--sl-color-gray-*`) rather than reaching for
  Mermaid: Mermaid `click` directives override text color with anchor styles, edge labels can
  turn illegible in dark mode, and wide SVGs shrink poorly. A hand-built Astro component
  respects light and dark themes automatically, uses at most one accent-emphasized node (the
  orchestrator), builds real links prefixed with `import.meta.env.BASE_URL`, uses clean
  border/connector geometry, and wraps in `overflow-x: auto` for narrow viewports. Reserve
  Mermaid for genuinely large graphs where auto-layout is unavoidable. Always draw from what
  the code actually does, never an idealized architecture.
- **Icons** (`<Icon name="..." />` from `@astrojs/starlight/components`, or `<Card icon="...">`)
  — use Starlight's built-in icon set to aid scanning cards and callouts, never decorative
  emoji faces on standalone headings.
- **Tables** — comparing several peers across the same few dimensions (command name +
  one-liner, feature matrix, credential-to-capability map). Don't use a table for a flowing
  narrative.
- **Asides** (`:::note`, `:::tip`, `:::caution`, `:::danger`, with optional `[Custom Title]`)
  — built into Starlight Markdown and MDX with zero imports. Use for a caveat, design
  rationale, or gotcha that would otherwise interrupt the main narrative. Not a substitute
  for explaining the main content well.
- **Dynamic build-time data components** — for facts that change on release (e.g. plugin
  versions tracked by release-please), prefer a tiny zero-JS `.astro` component importing a
  typed data module (`docs/src/data/...`) at build time over client-side DOM hydration scripts.

## Auditing markdown linters and auto-fixers

Docs-site conventions can trip general-purpose markdown linters on `.md` files:

- A frontmatter `title:` renders as the page's H1 in Starlight — never repeat a top-level
  `# Title` H1 in the body (Starlight renders `title` as `<h1>`), and configure `MD041` /
  `MD025` per-file if the linter flags frontmatter-first docs pages.
- Starlight serves pages at directory URLs (`../ship/`), which do not exist as directories on
  disk — suppress `MD057` per-file under `docs/src/content/docs/` and rely on `check_docs.py`
  and `mise run docs:build` to validate internal links.
- Adjacent italic runs (`*"try this"*, *"or this"*`) can misparse under `MD037`-style rules
  and delete separator spaces.
- Make sure per-file ignore globs actually cover subdirectories (`docs/src/content/docs/**/*.md`
  — add explicit per-subdirectory globs if a pinned linter version does not expand `**`).

After any gate run whose markdown fixer modified docs files, diff those files before shipping
— never assume an auto-fix was harmless.

## Splitting large references + fixed page anatomy

**When a topic has many enumerable, individually-substantial sub-items — commands,
subcommands, endpoints, config keys each with real detail — split into a landing page
(overview, shared context, summary table linking out) plus one page per sub-item, rather than
defaulting to `###`-per-item on a single page.** A persistent sidebar entry per item beats a
shared on-page TOC, Pagefind search hits land directly on the right page, and no page grows
into a wall of text. Collapsible `<details>` walls hide length without solving navigation.

**Give every split-out page the same fixed anatomy** so short pages still read as complete:

1. **Lead** (1–3 sentences stating the item's role)
2. **Usage** (fenced block of invocation forms plus natural-language equivalents)
3. **What it does** (distilled mechanics — numbered list for a sequence, small table for
   modes/phases; fixed section name)
4. **When to reach for it** (judgment guidance: when, when not, versus which sibling)
5. **Related** (2–4 links with a one-line why each; keep links **bidirectional** — if A cites
   B, sweep to see if B owes A a link back)

Reserve at most one aside per page for *the* gotcha. Distill from the item's source of truth
so each page is readable in under two minutes — never paste source wholesale.

**Don't lock into "minimal" as a permanent stance.** Re-ask "is this the best this can be?"
as content accumulates — a structural tool that would be speculative at 3 pages may be the
right call at 15.
