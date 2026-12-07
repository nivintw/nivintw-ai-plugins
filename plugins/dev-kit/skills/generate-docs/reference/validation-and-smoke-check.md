# Stage 4 — MkDocs build and browser smoke check

Detailed validation procedure for `generate-docs` Stage 4: building the MkDocs site locally,
exercising it in a real browser over `file://`, and avoiding known MkDocs Material traps.

## Building the site with `mkdocs build --strict`

`check_docs.py` catches broken links, missing anchors, and orphaned pages *statically*
against Markdown source, but only a real build catches broken `nav:` references, plugin
misconfigurations, or assets that fail once MkDocs processes them:

```bash
uvx --with mkdocs-material mkdocs build --strict -d /tmp/mkdocs-build-check
```

That bare form only works when `mkdocs.yml`'s `plugins:` list is just `search`. Read
`mkdocs.yml` first — for every other plugin entry, add a matching `--with <package>`, and
don't assume the plugin ID and PyPI package share a name (e.g. `git-revision-date-localized`
ships in `mkdocs-git-revision-date-localized-plugin`). For a fleet docs site using Material
imaging, git dates, and llms.txt:

```bash
uvx --with "mkdocs-material[imaging]" \
  --with mkdocs-git-revision-date-localized-plugin \
  --with mkdocs-llmstxt \
  mkdocs build --strict -d /tmp/mkdocs-build-check
```

`[imaging]` (not bare `mkdocs-material`) is required by Material's `social` plugin for
cairosvg/Pillow — and `social` also needs native cairo/freetype libraries that don't reliably
load via Homebrew on macOS. Expect `social` to build cleanly in Linux CI rather than locally,
and don't treat that macOS native-lib quirk as a local-verification failure.

`--strict` turns MkDocs' own warnings (broken `nav:` entries, unresolved cross-references)
into a hard failure.

## Browser smoke check over `file://`

Smoke-check the **built** output (not raw Markdown) from a `file://` path with no server,
using the available Playwright tooling (Playwright MCP browser tools or the Playwright CLI).

Route the mechanical checks (first three bullets below) to a **cheap tier or subagent**; keep
the **pixel-judgment** check on the driver (judging rendering across both color schemes needs
a capable vision model).

- **Pages load.** Navigate to the built `index.html` and each key per-topic page it links;
  confirm each renders content, not a blank page or error.
- **Assets and embeds resolve.** Inspect browser network requests and console messages for
  failed loads — over `file://` a missing local asset surfaces as `ERR_FILE_NOT_FOUND`, not
  HTTP 404. Theme CSS/JS, search, and embedded media (e.g. asciinema casts) must actually
  load.
- **Interact with anything interactive.** Click every content tab (confirm content swaps),
  click any embedded player's Play control, and click through an instant-nav transition (a
  real link click, not a fresh navigate) then re-check the console — hydration scripts that
  only run on initial load or cast asset paths that break under MkDocs directory URLs only
  surface when interacted with.
- **Judge rendering by painted pixels, in both color schemes.** Capture real screenshots and
  inspect them — `getComputedStyle` can probe the wrong element in a cascade (e.g. an
  anchor's inherited link color beating a declared text color). When the theme ships a
  light/dark toggle, verify styled components in **both** schemes, paying special attention to
  the default scheme every new visitor sees. If the user says something looks wrong, their
  eyes are ground truth — reproduce what they see before arguing with instruments.

## Known MkDocs Material trap: `docs/404.md`

Material registers `404.html` as a "static template" rendered directly from the theme, not
from `docs/404.md` — a `docs/404.md` builds without error and its output is silently
overwritten. A custom 404 page requires a theme override (`theme.custom_dir` +
`overrides/404.html`, extending `main.html`), not a docs page.

## Blockers and graceful fallback

A blank page, failed asset load, missing embed, or broken interactive control is a **hand-off
blocker**: fix the source and rebuild. This is a **load and interaction smoke check, not
visual regression** — confirm pages, assets, and interactions work; don't diff pixels. If no
Playwright tooling is available, say so and fall back to the static check + `mkdocs build
--strict` rather than skipping silently; if `uvx`/network access is unavailable, say so and
fall back to the static check alone.
