# Starlight + `mise` + Bun scaffold reference

Canonical layout, config templates, licensing wiring, and CI workflow shapes for
`generate-docs` when creating or verifying an isolated Starlight site under `docs/`.

## Directory layout

```text
mise.toml                        # pins bun, ASTRO_TELEMETRY_DISABLED, docs:* tasks
.github/workflows/docs.yml       # PR build verification + Pages deploy on main
docs/
  package.json                   # astro, @astrojs/starlight, sharp (private, ESM)
  bun.lock                       # committed lockfile (`bun install --cwd docs`)
  bunfig.toml                    # minimumReleaseAge = 86400
  astro.config.mjs               # site, base: "/<repo>", Starlight 0.43+ config
  tsconfig.json                  # extends astro/tsconfigs/strict
  public/
    favicon.svg                  # static assets served under <base>/
  src/
    content.config.ts            # docsLoader() + docsSchema()
    content/docs/                # .md and .mdx pages (frontmatter --- on line 1)
      index.mdx
    components/                  # optional Astro components (diagrams, badges, embeds)
    styles/
      custom.css                 # optional Starlight CSS variable overrides
```

- **No `llms.txt` / `llms-full.txt`:** do not install or configure any `llms.txt` plugin.
- **Coexistence with `docs/superpowers/`:** developer specs/plans under `docs/superpowers/**`
  sit outside `docs/src/content/docs/`, so Astro ignores them completely.

## `mise.toml`

Pin `bun`, disable Astro telemetry, wire frozen-lockfile install into `setup`, and expose
`docs:dev`, `docs:build`, and `docs:preview` with `dir = "docs"`:

```toml
[env]
ASTRO_TELEMETRY_DISABLED = "1"

[tools]
bun = "1.5.0"

[tasks.setup]
description = "Install docs dependencies"
run = "bun install --cwd docs --frozen-lockfile"

[tasks."docs:dev"]
description = "Start the local Astro Starlight docs dev server"
dir = "docs"
run = "bun run dev"

[tasks."docs:build"]
description = "Build the Astro Starlight docs site into docs/dist/"
dir = "docs"
run = "bun run build"

[tasks."docs:preview"]
description = "Preview the built Astro Starlight docs site locally"
dir = "docs"
run = "bun run preview"
```

If the repo already has a `mise.toml`, merge these keys into the existing `[env]`, `[tools]`,
and `[tasks]` tables rather than overwriting unrelated project tasks.

## `docs/` config files

### `docs/package.json`

```json
{
  "name": "<repo>-docs",
  "type": "module",
  "private": true,
  "scripts": {
    "dev": "astro dev",
    "build": "astro build",
    "preview": "astro preview",
    "astro": "astro"
  },
  "dependencies": {
    "@astrojs/starlight": "^0.43.3",
    "astro": "^7.5.2",
    "sharp": "^0.35.6"
  }
}
```

### `docs/bunfig.toml`

```toml
[install]
minimumReleaseAge = 86400
```

### `docs/tsconfig.json`

```json
{
  "extends": "astro/tsconfigs/strict",
  "include": [".astro/types.d.ts", "**/*"],
  "exclude": ["dist"]
}
```

### `docs/src/content.config.ts`

```ts
import { defineCollection } from "astro:content";
import { docsLoader } from "@astrojs/starlight/loaders";
import { docsSchema } from "@astrojs/starlight/schema";

export const collections = {
  docs: defineCollection({ loader: docsLoader(), schema: docsSchema() }),
};
```

### `docs/astro.config.mjs`

Always set **`site`** and **`base: "/<repo>"`** for project GitHub Pages sites (omit `base`
only for custom-domain or `<owner>.github.io` root sites). Starlight 0.43+ uses an **array**
for `social` (objects with `{ icon, label, href }`):

```js
// @ts-check
import { defineConfig } from "astro/config";
import starlight from "@astrojs/starlight";

export default defineConfig({
  site: "https://<owner>.github.io",
  base: "/<repo>",
  integrations: [
    starlight({
      title: "<Project Title>",
      description: "<One-line project description>",
      favicon: "/favicon.svg",
      social: [
        {
          icon: "github",
          label: "GitHub",
          href: "https://github.com/<owner>/<repo>",
        },
      ],
      editLink: {
        baseUrl: "https://github.com/<owner>/<repo>/edit/main/docs/",
      },
      lastUpdated: true,
      customCss: ["./src/styles/custom.css"],
      sidebar: [
        { label: "Overview", link: "/" },
      ],
    }),
  ],
});
```

**Base-path rule for internal links:**

- In `astro.config.mjs` `sidebar`, Starlight automatically prepends `base` to `slug` and
  `link: "/"`.
- In Markdown/MDX body prose and components, prefer **relative links** (`./guide/`,
  `../reference/`) or prefix with `import.meta.env.BASE_URL` inside `.astro` components.
  Never write bare root-relative `/guide/` in Markdown/MDX when `base: "/<repo>"` is set —
  it resolves to `https://<owner>.github.io/guide/` and 404s on GitHub Pages.

## `.gitignore` and licensing (`licenserc.toml` + `REUSE.toml`)

Add build artifacts to `.gitignore`:

```gitignore
### Astro / Starlight docs ###
docs/node_modules/
docs/dist/
docs/.astro/
```

Frontmatter-first content pages (`docs/src/content/docs/**`) must begin with `---` on line 1,
and `docs/bun.lock`, JSON files, and binary/SVG assets cannot take inline comment headers:

- **`.config/licenserc.toml`:** exclude `docs/src/content/docs/**`, `docs/bun.lock`,
  `docs/public/**`, and `docs/src/assets/**` (alongside `**/*.json`). Keep `.mjs`, `.ts`,
  `.astro`, `.css`, `docs/bunfig.toml`, and `mise.toml` with inline SPDX headers.
- **`REUSE.toml`:** add `[[annotations]]` covering `docs/src/content/docs/**`,
  `docs/bun.lock`, `docs/public/**`, and `docs/src/assets/**` (and `**/*.mdx` if not already
  covered).

## GitHub Actions workflow (`.github/workflows/docs.yml`)

Split PR build verification (`contents: read`) from GitHub Pages deployment (`main` /
`workflow_dispatch` only, `pages: write`, `id-token: write`, `environment: github-pages`).
Use full-SHA pins, `fetch-depth: 0` (so Starlight's `lastUpdated` reads real git commit
dates), `persist-credentials: false`, `cache: false` on `jdx/mise-action` (prevents
`zizmor` `cache-poisoning` on deploy workflows), and `minimum_release_age: "3d"`.

When the organization's reusable `mise` + Bun docs workflow is available (e.g.
`nivintw/repo-management/.github/workflows/docs.yml`), prefer a thin caller passing
`docs-dir: docs` and `permissions: { contents: read, pages: write, id-token: write }`.
Otherwise author the standalone workflow directly:

```yaml
name: docs

on:
  push:
    branches: [main]
    paths: ["docs/**", "mise.toml", ".github/workflows/docs.yml"]
  pull_request:
    paths: ["docs/**", "mise.toml", ".github/workflows/docs.yml"]
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: ${{ github.event_name == 'pull_request' && format('docs-{0}', github.ref) || 'pages' }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}

jobs:
  build:
    runs-on: ubuntu-latest
    env:
      ASTRO_TELEMETRY_DISABLED: "1"
    steps:
      - uses: actions/checkout@<full-sha>
        with:
          persist-credentials: false
          fetch-depth: 0
      - name: Set up Bun (from mise.toml)
        uses: jdx/mise-action@<full-sha>
        with:
          install_args: bun
          cache: false
          minimum_release_age: "3d"
      - name: Install docs dependencies (frozen lockfile)
        working-directory: docs
        run: bun install --frozen-lockfile
      - name: Build site (astro build -> docs/dist/)
        working-directory: docs
        run: bun run build
      - name: Upload GitHub Pages artifact
        if: github.event_name != 'pull_request'
        uses: actions/upload-pages-artifact@<full-sha>
        with:
          path: docs/dist

  deploy:
    if: github.event_name != 'pull_request'
    needs: build
    runs-on: ubuntu-latest
    permissions:
      pages: write
      id-token: write
    environment:
      name: github-pages
      url: ${{ steps.deployment.outputs.page_url }}
    steps:
      - name: Configure Pages
        uses: actions/configure-pages@<full-sha>
      - name: Deploy to GitHub Pages
        id: deployment
        uses: actions/deploy-pages@<full-sha>
```
