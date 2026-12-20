# Stage 4 — Starlight build and browser smoke check

Detailed validation procedure for `generate-docs` Stage 4: running static checks, building
the Starlight site with `mise` + Bun, and exercising the built `docs/dist/` output in a real
browser under its configured `base` path.

## 1. Static validation (`check_docs.py`)

Run the fast offline pre-check first:

```bash
uv run <path-to-this-skill>/scripts/check_docs.py .
```

This verifies line-1 YAML frontmatter + `title`, case-sensitive internal links and asset
paths, base-path discipline (catching bare `/...` links when `base: "/<repo>"` is set),
anchor fragments, and `sidebar` completeness. Fix every violation before building.

## 2. Production build (`mise run docs:build`)

Only a real Astro build verifies MDX compilation, component imports, Starlight content
collection schemas, Pagefind search indexing, and asset bundling:

```bash
bun install --cwd docs --frozen-lockfile
mise run docs:build
```

(Equivalently `bun --cwd docs run build` with `ASTRO_TELEMETRY_DISABLED=1` if `mise` is not
on PATH.) A non-zero exit is a hard blocker — fix the underlying issue and rebuild.

## 3. Browser smoke check over HTTP under `base`

Serve the built `docs/dist/` over local HTTP using `astro preview` (never `file://` —
Starlight sites configured with `base: "/<repo>"` resolve root-relative assets and Pagefind
indexes under `/<repo>/`, which only works over HTTP):

```bash
mise run docs:preview -- --host 127.0.0.1 --port 4321
```

(Or `bun --cwd docs run preview -- --host 127.0.0.1 --port 4321`.) Navigate Playwright to
`http://127.0.0.1:4321/<repo>/` (matching `base` in `docs/astro.config.mjs`) — exercising
the site **under its real Pages base path** catches the classic footgun where assets work at
`/` locally but 404 once deployed to `https://<owner>.github.io/<repo>/`.

Route the mechanical checks (first three bullets below) to a **cheap tier or subagent**; keep
the **pixel-judgment** check on the driver (judging rendering across both color schemes needs
a capable vision model).

- **Pages load.** Navigate to `http://127.0.0.1:4321/<repo>/` and each key per-topic page it
  links; confirm every page returns HTTP 200 and renders real content, not a blank screen or
  404.
- **Assets, search, and embeds resolve.** Inspect browser network requests and console
  messages for failed loads (HTTP ≥400) or uncaught runtime errors. Stylesheets, favicon,
  Pagefind assets, custom components, and embedded media (e.g. asciinema casts) must load
  cleanly under `/<repo>/`.
- **Interact with anything interactive.** Click every `<Tabs>` control (confirm panel
  content swaps), click links inside custom diagrams/cards, click through sidebar links, and
  trigger any embedded player's Play control — then re-check console and network logs.
- **Judge rendering by painted pixels, in both color schemes.** Capture real screenshots in
  both **dark** and **light** schemes (toggling Starlight's theme selector or emulating color
  scheme) and inspect them visually. `getComputedStyle` can probe the wrong element in a
  cascade; painted pixels catch contrast issues, clipped cards, broken borders, and diagram
  overflow immediately. If the user says something looks wrong, their eyes are ground truth —
  reproduce what they see before arguing with instruments.

Tear down the preview server when finished.

## Blockers and graceful fallback

A failed build, blank page, HTTP 404 asset/link, broken base path, console error, or broken
interactive control is a **hand-off blocker**: fix the source and rebuild. This is a **load
and interaction smoke check, not visual regression** — confirm pages, assets, layout, and
interactions work; don't diff pixels. If Playwright is unavailable, state that explicitly and
fall back to `check_docs.py` + `mise run docs:build` rather than skipping silently; if `bun`
is unavailable in the environment, state that and fall back to `check_docs.py`.
