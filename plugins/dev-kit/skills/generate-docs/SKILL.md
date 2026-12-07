---
name: generate-docs
description: >-
  Use when the user asks to "generate the docs", "build the docs site", "refresh/reconcile the
  docs", "publish to GitHub Pages", or "make a docs page" for a repo. Reconciles the WHOLE
  documentation set against the WHOLE codebase every run — catching both drift (docs that no
  longer match the code) and omission (code with no docs) — and authors a bespoke, human-first
  MkDocs Material site (landing page plus per-topic pages, as Markdown + a `mkdocs.yml` nav
  tree) shaped to whatever the repo is: a plugin marketplace, a Copier template, a
  library/CLI, or a generic project. Code is the source of truth; the agent authors the prose.
  Requires an existing `mkdocs.yml`. The `ship` skill runs it automatically.
---

# generate-docs

**Reconcile the entire documentation set against the entire codebase, then author the docs
that are wrong, missing, or badly communicated.** This skill is not a template engine that
prints manifests — *you* are the author. Every run reads the whole repo and the whole
existing docs set, decides what no longer tells the truth and what was never told at all,
and writes Markdown pages + a `mkdocs.yml` `nav:` tree (plus `README.md`) shaped to that
specific repo.

It runs as Phase 5 of `ship`, and stands alone whenever docs need to catch up to code.

**Requires `mkdocs.yml` to already exist.** This skill authors content and navigation; it
does not scaffold the MkDocs mechanism itself (theme, `extra_css`/`extra_javascript` wiring,
the Pages build workflow) — that's the copier-everything template's `include_docs_site`
feature. If a repo has no `mkdocs.yml`, stop and say so rather than authoring content with
nowhere to render: the fix is `copier update` (or hand-authoring a minimal `mkdocs.yml`),
not something this skill does for you.

## Core philosophy

1. **Whole-against-whole, every run.** Reconcile the *entire* docs set against the *whole*
   codebase. Never diff "what changed since last time" — re-derive the truth from the code
   each run, so nothing escapes the check.
2. **Catch drift and omission.** Stale prose (docs say X, code does Y) and undocumented
   surface (code with no docs) are *both* first-class findings.
3. **Humans first, LLMs second.** Optimize every page for human comprehension; machine
   readability is secondary.
4. **Always ask "is this the best way to communicate this?" — and mean it.** You have
   editorial authority to restructure, re-level, and re-present using Material's structural
   tools (see *Structural tools* below). The standard for "best way" is the **shipped
   affordance rubric** ([`reference/affordance-rubric.md`](reference/affordance-rubric.md)) —
   consult it every run for what excellent docs must afford a reader.
5. **Code is the single source of truth.** Where prose and code disagree, the prose is
   wrong. Fix the prose; never invent behavior the code doesn't have. **Exception — a
   deliberately forward-looking page** may declare `doc_mode: target-state` in its
   frontmatter; leave it byte-identical rather than reconciling it back to current code.
6. **Analyze the whole, rewrite only what's wrong.** Whole-codebase *analysis* every run,
   but only drifted / missing / poorly-communicated content gets *rewritten*. Accurate,
   well-communicated pages are left **byte-identical** so diffs stay small and reviewable.
7. **Pre-existing drift is yours to fix — "it was already like that" is never an excuse.**
   Every drifted, missing, or miscommunicated item *within the docs set* is in scope, even if
   it predates this run — while still leaving accurate pages byte-identical.

## Structural tools

Reach for the MkDocs Material tool that fits the content's shape (grid cards for peer items,
content tabs for equivalent install/OS paths, hand-built theme-variable HTML/CSS diagrams for
small ≤10-node relationship graphs rather than Mermaid, Material icons for scanning, tables
for peer comparisons, admonitions for caveats). When a topic has many individually
substantial sub-items, split into a landing page + fixed-anatomy subpages rather than a wall
of `###` sections. Always diff docs after any markdown auto-fixer run (`MD025`/`MD037`/
`MD046` can silently corrupt frontmatter titles or tabbed blocks). Read
[`reference/structural-tools.md`](reference/structural-tools.md) for the full playbook,
anatomy contract, and linter footguns.

## The reconciliation pipeline

One run = one pass through these stages. For a small repo, collapse them into a single inline
pass; for anything larger, fan out so the whole codebase is covered without blowing context.
Route mechanical mapping to a cheap tier; keep reconciliation judgment and synthesis with the
driver.

### Stage 0 — Inventory & classify

Find the repo root (`.git`). Confirm `mkdocs.yml` exists at the root — if not, stop. Walk the
tree and **classify the repo kind** by sentinel files — this *seeds* the site shape, it never
gates:

- `.claude-plugin/marketplace.json` or `plugins/*/.antigravity-plugin/plugin.json` →
  **plugin marketplace / collection**
- `copier.yml` → **Copier template**
- a package manifest (`pyproject.toml`, `package.json`, …) → **library / CLI**
- otherwise → **generic**

Locate the existing docs surface to reconcile against: `mkdocs.yml`'s `docs_dir` (default
`docs`) and its current `nav:` tree, the Markdown pages under it, and `README.md`. The theme,
`extra_css`/`extra_javascript` wiring, and vendored assets (e.g. asciinema-player per
castify's `embedding.md`) are template-owned or hand-wired separately — read them to know
what's available, don't author them.

### Stage 1 — Map the codebase (cheap tier, parallel)

Fan out read-only research/mapper subagents, one per subsystem/slice. Each returns a
**structured facts model** for its slice: the public surface (commands, APIs, skills, config
keys, flags), behavior, examples, and what *should* be documented.

### Stage 2 — Reconcile → work-list (keep with the driver)

Diff the facts model against the current site + `README.md`. Produce a **work-list**:

- **Drift** — docs/README contradict the code → rewrite.
- **Omission** — code surface with no coverage → author.
- **Communication** — covered but poorly (wrong altitude, buried, better as a table/diagram)
  → restructure.
- **Nav needs** — new/moved page missing from `nav:`, or stale `nav:` entry pointing at a
  deleted page.
- Everything accurate and well-said → **leave byte-identical**.

### Stage 3 — Author (mid tier, parallel)

One author per work-listed page: write/update **Markdown**, choosing the best structure for
that topic (raw HTML is fair game where needed, e.g. castify's `<figure class="cast">`).
Maintain `mkdocs.yml`'s `nav:` tree to match, and reconcile `README.md` **as a concise entry
point** — keep it the tight GitHub landing, not a dump of the whole site.

**Default scope is `nav:`** (plus, rarely, an appended `extra_css`/`extra_javascript` entry
for a newly needed asset) — theme and `markdown_extensions` are template-owned and left alone
on routine drift passes. **That default lifts when a *Structural tool* the content now needs
isn't yet enabled** (first grid, tabs, or diagram on a repo-wide docs-quality pass) — enable
it locally and separately propose folding the addition upstream into `copier-everything` (via
`handle-task-tracking`'s cross-repo filing) so the fleet inherits it.

### Stage 4 — Validate

Run this skill's static docs validator ([`scripts/check_docs.py`](scripts/check_docs.py))
against the repo root (broken internal links, missing anchors, nav completeness, non-portable
absolute refs):

```bash
uv run <path-to-this-skill>/scripts/check_docs.py .
```

(On Claude Code `<path-to-this-skill>` is `"${CLAUDE_PLUGIN_ROOT}/skills/generate-docs"`;
on Antigravity it is the directory containing this `SKILL.md`.) Exit 0 = clean; 1 =
violations (fix and re-run until clean).

Then **build the site with `mkdocs build --strict`** (passing `--with` for every plugin
declared in `mkdocs.yml`) and **smoke-check the built output over `file://`** with Playwright
(pages load, assets/embeds resolve, interactive tabs/players/instant-nav work, painted pixels
checked in both light and dark schemes). See
[`reference/validation-and-smoke-check.md`](reference/validation-and-smoke-check.md) for the
exact plugin-package flags, Playwright delegation split, fallback rules, and the `docs/404.md`
trap.

### Stage 5 — Synthesize + reconciliation report

Emit a human-facing **reconciliation report**: what drifted, what was missing, what you
restructured and *why*. Print it in the run; when running inside `ship`, also save it under
`"$(git rev-parse --git-dir)/ship/"` so it survives for review without entering the working
tree. It is **not** part of the published site.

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

Classification seeds a starting shape; re-derive structure from code each run (only
`mkdocs.yml`'s `nav:` persists, kept in sync with code):

- **Plugin marketplace / collection** — landing overview + a page per plugin (manifest facts,
  skills/commands/hooks, rendered overview). Authored, not mechanically templated.
- **Copier template** — landing + template-reference surfacing `copier.yml` questions/defaults
  and generated modules.
- **Library / CLI** — landing + install/usage + API or commands reference from public surface.
- **Generic** — landing from README + `docs/*.md` prose + reference sections for public
  surface.

**Principles override templates:** kind is a starting point, never a straitjacket; an
unrecognized repo degrades to generic.

## What this skill owns (and what it never touches)

A run writes:

- **Markdown pages** under `mkdocs.yml`'s `docs_dir` (default `docs/`),
- `mkdocs.yml`'s **`nav:` list** (plus the rare Stage 3 asset/structural-tool exception),
- the repo **`README.md`** (reconciled as a concise entry point).

A run **never** modifies source code, touches the theme/`markdown_extensions` on routine
drift runs, or touches the Pages build workflow or Pages settings.

**Excluded from reconciliation:** pages declaring `doc_mode: target-state` in frontmatter,
plus the built-in excluded set `docs/superpowers/**` (developer specs and plans). Leave both
byte-identical.

## Licensing & tooling

Do **not** hand-manage SPDX or re-create checks the repo's gate already runs. Every file this
skill writes is frontmatter-first Markdown covered via **`REUSE.toml`** (never an inline
line-1 SPDX comment, which breaks YAML frontmatter). Run the repo's existing gate (e.g.
`uvx prek run --all-files`) and `reuse lint` to enforce licensing, lint, and formatting.

## Publishing (GitHub Pages)

This skill's job ends at authored content. Publishing is two template-owned pieces outside
this skill: `.github/workflows/docs.yml` (calling `repo-management`'s reusable Pages
workflow) and the repo's Pages source (`pages: {enabled: true, build_type: workflow}` via
`repo-management`). If either is missing, fix it at that layer rather than hand-calling the
Pages API from here.
