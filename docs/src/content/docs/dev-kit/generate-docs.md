---
title: dev-kit generate-docs
description: Scaffolds and reconciles an Astro Starlight + mise + Bun docs site against the whole codebase.
---

Reconcile the entire documentation set against the entire codebase, then author the docs
that are wrong, missing, or badly communicated. Self-sufficient: when a repo has no docs
site yet, it scaffolds an isolated **Astro Starlight** project under `docs/` using **Bun**
and **`mise.toml`**; when a site exists, it reconciles whole-against-whole and rewrites only
what drifted or was missed. (This page was authored by it.)

## Usage

```text
/dev-kit:generate-docs
```

Natural-language forms work too: *"generate the docs"*, *"build the docs site"*, *"refresh
the docs"*, *"reconcile the docs"*, *"publish to GitHub Pages"*.

## What it does

One reconciliation pipeline, whole-against-whole every run — never a "what changed since
last time" diff:

1. **Inventory & classify** — detect `create` (no `docs/astro.config.*` yet) vs. `update`
   (existing Starlight site), then classify the repo kind by sentinel files: plugin
   marketplace, Copier template, library/CLI, or generic. Kind seeds the site shape; it
   never gates.
2. **Map the codebase** — fan out cheap read-only mappers, one per slice, so the whole repo
   is covered without blowing context.
3. **Reconcile into a work-list** — scaffold needs (`create` mode), drift (docs contradict
   code), omission (surface with no docs), communication (covered but badly), and `sidebar`
   gaps. Accurate, well-said pages are left byte-identical — that's what keeps the diff
   reviewable.
4. **Scaffold & author** — in `create` mode, scaffold `docs/` (`package.json`, `bun.lock`,
   `bunfig.toml`, `astro.config.mjs` with `site` + `base: "/<repo>"`, `tsconfig.json`,
   `src/content.config.ts`), `mise.toml`, licensing entries, and `.github/workflows/docs.yml`.
   Author `.md`/`.mdx` pages under `docs/src/content/docs/` using Starlight components,
   maintain `sidebar`, and reconcile `README.md` as a concise entry point.
5. **Validate for real** — run static checks (`scripts/check_docs.py`), build with
   `mise run docs:build` (`bun install --frozen-lockfile && bun run build`), then smoke-test
   `docs/dist/` over HTTP via `bun run preview` under the configured `base` path with
   Playwright in both dark and light schemes.
6. **Report & completeness critic** — emit a reconciliation report (saved via `ship-state.sh`
   when running inside `ship`) and run the independent completeness critic against the
   shipped affordance rubric.

## When to reach for it

It runs by default as Phase 5 of [`ship`](../ship/)'s flow, and stands alone whenever a repo
needs a new docs site or existing docs need to catch up to code — a docs-only refresh needs
no ship run. What a run never touches:

- **Source code** — read-only source of truth; where prose and code disagree, the prose is
  wrong.
- **Dev-only specs** — `docs/superpowers/**` sits outside `docs/src/content/docs/` and is
  never reconciled or published.
- **Explicitly declared future-state pages** — pages that state in visible prose that they
  describe a planned design are left untouched (never inferred silently).

:::note[No `llms.txt` generation]
Docs are optimized for human readers first. `generate-docs` deliberately does not generate
`llms.txt` or `llms-full.txt`, and isolates all JS/TS docs dependencies under `docs/` so the
repo root stays clean.
:::

## Related

- [`ship`](../ship/) — runs this automatically as Phase 5, so shipped code never outruns its
  docs.
- [`dry-dock-overhaul`](../dry-dock-overhaul/) — runs `generate-docs` as one of its
  whole-repo passes.
- [`handle-task-tracking`](../handle-task-tracking/) — tracks follow-ups when a site refresh
  surfaces upstream template or workflow work.
