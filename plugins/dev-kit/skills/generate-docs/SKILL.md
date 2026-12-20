---
name: generate-docs
description: >-
  Use when the user asks to "generate the docs", "build the docs site", "refresh/reconcile the
  docs", "publish to GitHub Pages", or "make a docs page" for a repo. Self-sufficient:
  scaffolds an Astro Starlight + Bun site isolated under `docs/` (with `mise.toml` tasks and
  CI workflow) when absent, and reconciles the WHOLE documentation set against the WHOLE
  codebase every run — catching both drift (docs that no longer match the code) and omission
  (code with no docs). Authors bespoke, human-first Markdown/MDX pages and sidebar navigation
  shaped to the repo (plugin marketplace, Copier template, library/CLI, or generic project).
  Code is the source of truth; the agent authors the prose. The `ship` skill runs it
  automatically.
---

# generate-docs

**Reconcile the entire documentation set against the entire codebase, then author the docs
that are wrong, missing, or badly communicated.** This skill is not a template engine that
prints manifests — *you* are the author. Every run reads the whole repo and the whole
existing docs set, decides what no longer tells the truth and what was never told at all,
and maintains a bespoke **Astro Starlight** site (isolated under `docs/` using **Bun** and
**`mise`**) plus a concise `README.md` shaped to that specific repo.

It runs as Phase 5 of `ship`, and stands alone whenever a repo needs a new docs site or its
existing docs need to catch up to code.

**Self-sufficient — two modes, detected automatically:**

- **`create`** (no `docs/astro.config.*` yet) — scaffold the isolated Starlight + Bun
  project under `docs/`, wire `mise.toml` (`bun` pin, `ASTRO_TELEMETRY_DISABLED = "1"`,
  `docs:dev` / `docs:build` / `docs:preview` tasks) and `.github/workflows/docs.yml`, then
  author the full site.
- **`update`** (`docs/astro.config.*` already exists) — reconcile the whole docs set against
  the whole codebase, rewriting only drifted, missing, or poorly-communicated pages and
  keeping accurate pages byte-identical.

## Core philosophy

1. **Whole-against-whole, every run.** Reconcile the *entire* docs set against the *whole*
   codebase. Never diff "what changed since last time" — re-derive the truth from the code
   each run, so nothing escapes the check.
2. **Catch drift and omission.** Stale prose (docs say X, code does Y) and undocumented
   surface (code with no docs) are *both* first-class findings.
3. **Humans first, LLMs second.** Optimize every page for human comprehension; machine
   readability is secondary. Do **not** generate `llms.txt` or `llms-full.txt`.
4. **Always ask "is this the best way to communicate this?" — and mean it.** You have
   editorial authority to restructure, re-level, and re-present using Starlight and MDX
   structural tools (see *Structural tools* below). The standard for "best way" is the
   **shipped affordance rubric** ([`reference/affordance-rubric.md`](reference/affordance-rubric.md)) —
   consult it every run for what excellent docs must afford a reader.
5. **Code is the single source of truth.** Where prose and code disagree, the prose is
   wrong. Fix the prose; never invent behavior the code doesn't have. **Exception —
   explicitly declared future-state pages:** if a page explicitly states in visible prose
   that it describes a planned or target design rather than current implementation, honor
   that declaration and leave it untouched. Never infer future-state intent silently —
   unannounced behavior the code lacks is drift.
6. **Analyze the whole, rewrite only what's wrong.** Whole-codebase *analysis* every run,
   but only drifted / missing / poorly-communicated content gets *rewritten*. Accurate,
   well-communicated pages are left **byte-identical** so diffs stay small and reviewable.
7. **Pre-existing drift is yours to fix — "it was already like that" is never an excuse.**
   Every drifted, missing, or miscommunicated item *within the docs set* is in scope, even if
   it predates this run — while still leaving accurate pages byte-identical.

## Project layout (`mise` + Bun isolated under `docs/`)

Keep JS/TS tooling isolated under `docs/` so the repo root stays clean and `src/` never
collides with Python or other language packages:

- **`docs/`** — `package.json` (`astro`, `@astrojs/starlight`, `sharp`), `bun.lock`,
  `bunfig.toml` (`minimumReleaseAge = 86400`), `astro.config.mjs` (setting `site`,
  `base: "/<repo>"`, Starlight 0.43+ `social` array, `editLink`, `lastUpdated: true`,
  `sidebar`), `tsconfig.json`, `src/content.config.ts`, `src/content/docs/**/*.{md,mdx}`,
  `public/favicon.svg`, and optional `src/components/*.astro` / `src/styles/custom.css`.
- **`mise.toml`** — pins `bun`, sets `ASTRO_TELEMETRY_DISABLED = "1"`, wires
  `bun install --cwd docs --frozen-lockfile` into `setup`, and defines `docs:dev`,
  `docs:build`, and `docs:preview` (`dir = "docs"`).
- **`.github/workflows/docs.yml`** — builds on PRs and deploys `docs/dist` to GitHub Pages
  on `main` / `workflow_dispatch`.

See [`reference/starlight-scaffold.md`](reference/starlight-scaffold.md) for the exact
file templates, GitHub Pages `base` path rules, licensing config, and workflow shapes.

## Structural tools

Reach for the Starlight / MDX tool that fits the content's shape (`<CardGrid>` / `<Card>` /
`<LinkCard>` for peer items, `<Tabs>` / `<TabItem>` for equivalent install/OS paths,
`:::note` / `:::tip` / `:::caution` / `:::danger` asides for caveats, `<Icon>` for scanning,
hand-built Astro-component HTML/CSS diagrams using `--sl-color-*` theme variables for small
≲10-node relationship graphs rather than Mermaid, and tables for peer comparisons). When a
topic has many individually substantial sub-items, split into a landing page + fixed-anatomy
subpages rather than a wall of `###` sections. Read
[`reference/structural-tools.md`](reference/structural-tools.md) for the full playbook,
anatomy contract, and linter footguns.

## The reconciliation pipeline

One run = one pass through these stages. For a small repo, collapse them into a single inline
pass; for anything larger, fan out so the whole codebase is covered without blowing context.
Route mechanical mapping to a cheap tier; keep reconciliation judgment and synthesis with the
driver.

### Stage 0 — Inventory & classify

Find the repo root (`.git`). Detect mode: if `docs/astro.config.{mjs,ts,js}` exists, run in
**`update`** mode; otherwise run in **`create`** mode. Walk the tree and **classify the repo
kind** by sentinel files — this *seeds* the site shape, it never gates:

- `.claude-plugin/marketplace.json` or `plugins/*/.antigravity-plugin/plugin.json` →
  **plugin marketplace / collection**
- `copier.yml` → **Copier template**
- a package manifest (`pyproject.toml`, `package.json`, …) → **library / CLI**
- otherwise → **generic**

In `update` mode, inventory `docs/astro.config.*` (`base`, `sidebar`), every page under
`docs/src/content/docs/`, any custom `docs/src/components/`, and `README.md`.

### Stage 1 — Map the codebase (cheap tier, parallel)

Fan out read-only research/mapper subagents, one per subsystem/slice. Each returns a
**structured facts model** for its slice: the public surface (commands, APIs, skills, config
keys, flags), behavior, examples, and what *should* be documented.

### Stage 2 — Reconcile → work-list (keep with the driver)

Diff the facts model against the current site + `README.md` (or plan the initial site in
`create` mode). Produce a **work-list**:

- **Scaffold** (`create` mode only) — `docs/` Starlight files, `mise.toml`, `.gitignore`,
  licensing entries, `.github/workflows/docs.yml`.
- **Drift** — docs/README contradict the code → rewrite.
- **Omission** — code surface with no coverage → author.
- **Communication** — covered but poorly (wrong altitude, buried, better as a table/diagram)
  → restructure.
- **Sidebar needs** — new/moved page missing from `sidebar`, or stale `sidebar` entry
  pointing at a deleted page.
- Everything accurate and well-said → **leave byte-identical**.

### Stage 3 — Scaffold & Author (mid tier, parallel)

In `create` mode, scaffold the Starlight project per
[`reference/starlight-scaffold.md`](reference/starlight-scaffold.md) and generate
`docs/bun.lock` (`bun install --cwd docs`).

Then assign one author per work-listed page: write/update **`.md` or `.mdx`** under
`docs/src/content/docs/` (frontmatter starting with `---` on line 1 with `title:` and
`description:`), choosing the best Starlight/MDX structure for that topic. Maintain
`docs/astro.config.mjs`'s `sidebar` to match, and reconcile `README.md` **as a concise entry
point** — keep it the tight GitHub landing, not a dump of the whole site.

### Stage 4 — Validate

Run this skill's static docs validator ([`scripts/check_docs.py`](scripts/check_docs.py))
against the repo root (frontmatter line-1 checks, case-sensitive internal links & assets,
base-path discipline, anchor fragments, and sidebar completeness):

```bash
uv run <path-to-this-skill>/scripts/check_docs.py .
```

(On Claude Code `<path-to-this-skill>` is `"${CLAUDE_PLUGIN_ROOT}/skills/generate-docs"`;
on Antigravity it is the directory containing this `SKILL.md`.) Exit 0 = clean; 1 =
violations (fix and re-run until clean).

Then **build the site with `mise run docs:build`** (`bun install --frozen-lockfile &&
bun run build` inside `docs/`) and **smoke-check `docs/dist/` over HTTP via `bun run preview`
under the configured `base` path** (`/<repo>/`) with Playwright (pages load, zero console/404
errors, interactive tabs/components/navigation work, and painted pixels inspected in both
light and dark schemes). See
[`reference/validation-and-smoke-check.md`](reference/validation-and-smoke-check.md) for the
exact preview, Playwright, and graceful-fallback procedure.

### Stage 5 — Synthesize + reconciliation report

Emit a human-facing **reconciliation report**: what drifted, what was missing, what you
restructured and *why*. Print it in the run; when running inside `ship`, also save it to
`$(<ship-state.sh> path docs-reconcile.md --init)` so it survives for review without entering
the working tree or `.git/`. It is **not** part of the published site.

### Stage 6 — Completeness critic (final) + rubric promotion

Run the shared **completeness critic** ([`../../reference/completeness-critic.md`](../../reference/completeness-critic.md))
as the last stage — an independent pass asking **"what's missing?"** against the affordance
rubric (undocumented surface, wrong altitude, missing modality). Closeable gaps feed back
into Stage 3; open gaps are stated in the reconciliation report as known blind spots.

**Promotion loop:** When the critic finds a *general* docs-affordance gap ("docs like this
should always afford X"), promote it back into this skill's shipped
[`reference/affordance-rubric.md`](reference/affordance-rubric.md) — never a per-repo file —
so every repo inherits it on the next plugin release.

## Repo-kind shaping (zero-config)

Classification seeds a starting shape; re-derive structure from code each run:

- **Plugin marketplace / collection** — landing overview + a page per plugin (manifest facts,
  skills/commands/hooks, rendered overview), splitting large plugins into per-skill subpages.
- **Copier template** — landing + template reference surfacing `copier.yml` questions,
  defaults, override limits, and generated modules.
- **Library / CLI** — landing + install/usage + API or commands reference from public surface.
- **Generic** — landing from README + prose pages + reference sections for public surface.

**Principles override templates:** kind is a starting point, never a straitjacket; an
unrecognized repo degrades to generic.

## What this skill owns (and what it never touches)

A run writes:

- In `create` mode: the `docs/` Starlight + Bun project, `mise.toml` docs tooling/tasks,
  `.github/workflows/docs.yml`, and `.gitignore` / licensing entries for `docs/`.
- Every run: content pages under `docs/src/content/docs/`, supporting `docs/src/components/`
  and `docs/src/styles/` when needed, `docs/astro.config.mjs`'s `sidebar`, and the repo
  `README.md` (reconciled as a concise entry point).

A run **never** modifies application source code, and **never** touches `docs/superpowers/**`
(developer specs and plans stay outside `docs/src/content/docs/` and remain byte-identical)
or pages that explicitly declare themselves forward-looking target-state designs.

## Licensing & tooling

Frontmatter-first content (`docs/src/content/docs/**`), `docs/bun.lock`, `docs/package.json`,
`docs/tsconfig.json`, and binary/SVG assets (`docs/public/**`, `docs/src/assets/**`) must
never get an inline line-1 SPDX comment (frontmatter requires `---` on line 1) — exclude them
from `hawkeye` in `.config/licenserc.toml` and annotate them in `REUSE.toml`. Code files
(`docs/astro.config.mjs`, `docs/bunfig.toml`, `docs/src/content.config.ts`,
`docs/src/components/*.astro`, `docs/src/styles/*.css`, `mise.toml`,
`.github/workflows/docs.yml`) carry standard inline SPDX headers. Run the repo's existing
quality gate (e.g. `uvx prek run --all-files`) and `reuse lint` to verify.

## Publishing (GitHub Pages)

`.github/workflows/docs.yml` builds on PRs (`contents: read`) and deploys `docs/dist/` to
GitHub Pages on `main` / `workflow_dispatch` (`pages: write`, `id-token: write`,
`environment: github-pages`). Enable GitHub Pages workflow deployment via `repo-management`
(`pages: {enabled: true, build_type: workflow}`) rather than hand-calling the Pages API.
