# SPDX-FileCopyrightText: © 2026 Tyler Nivin
# SPDX-License-Identifier: MIT

# /// script
# requires-python = ">=3.11"
# dependencies = ["pyyaml"]
# ///
"""Validate an Astro Starlight docs site's Markdown/MDX source and sidebar config.

Discovers `<repo_root>/docs/astro.config.{mjs,ts,js}` (preferred isolated `docs/` layout)
or `<repo_root>/astro.config.{mjs,ts,js}`, then validates every `*.md` and `*.mdx` page
under `<starlight_root>/src/content/docs/`:
  1. frontmatter validity — every content page must begin on line 1 with YAML frontmatter
     (`---` ... `---`) containing a non-empty `title` string.
  2. internal link & asset integrity (case-sensitive) — Markdown links/images, HTML/JSX
     `href`/`src` attributes, and `srcset` candidates must resolve to an existing content
     page slug, source asset, or `public/` file on disk (case-sensitively, catching macOS
     case-folding mismatches before GitHub Pages). Dangerous schemes (`javascript:`,
     `vbscript:`, `file:`), protocol-relative (`//...`) refs, and escaping `..` paths are
     rejected.
  3. base-path discipline — when `astro.config.*` declares a non-empty `base` (e.g.
     `base: "/<repo>"`), root-relative `/...` links in Markdown/MDX that omit `base` are
     flagged because Astro does not rewrite bare root-relative links in content bodies.
  4. anchor integrity — `#fragment` refs (same-page or cross-page) must match a heading
     slug (github-slugger rules: lowercase, punctuation stripped, spaces -> hyphens,
     duplicates suffixed `-1`, `-2`, ...) or an explicit `id` attribute on the target page.
  5. sidebar completeness — when `sidebar: [...]` is declared in `astro.config.*`, every
     `slug`, internal `link`, and `autogenerate.directory` must resolve, and every
     non-index/non-404 content page must be reachable from `sidebar`.

External refs (`http://`, `https://`, `mailto:`, `tel:`, `data:`) are ignored.
Exit 0 = clean, 1 = violations found, 2 = usage / setup error.
"""

from __future__ import annotations

import os
import re
import sys
from pathlib import Path
from urllib.parse import unquote, urlparse

import yaml

DANGEROUS_SCHEMES = ("javascript:", "vbscript:", "file:")
EXTERNAL_SCHEMES = ("http", "https", "mailto", "tel", "data")
CONFIG_CANDIDATES = (
    "docs/astro.config.mjs",
    "docs/astro.config.ts",
    "docs/astro.config.js",
    "astro.config.mjs",
    "astro.config.ts",
    "astro.config.js",
)
CONTENT_EXTS = (".md", ".mdx")

FENCED_CODE_RE = re.compile(
    r"^[ \t]*(`{3,}|~{3,})[^\n]*\n.*?^[ \t]*\1[ \t]*$",
    re.MULTILINE | re.DOTALL,
)
INLINE_CODE_RE = re.compile(r"(`+)([^`]|(?<!`)\1(?!`))+?\1")
MD_LINK_RE = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
HTML_ATTR_RE = re.compile(
    r'\b(?:href|src)\s*=\s*"([^"]+)"|\b(?:href|src)\s*=\s*\'([^\']+)\''
)
SRCSET_RE = re.compile(r'\bsrcset\s*=\s*"([^"]+)"|\bsrcset\s*=\s*\'([^\']+)\'')
HEADING_RE = re.compile(r"^(#{1,6})\s+(.+?)\s*#*$", re.MULTILINE)
HTML_ID_RE = re.compile(r'\bid\s*=\s*"([^"]+)"|\bid\s*=\s*\'([^\']+)\'')
MDX_IMPORT_EXPORT_RE = re.compile(r"^[ \t]*(?:import|export)\s+.*$", re.MULTILINE)


def strip_js_comments(source: str) -> str:
    """Remove // and /* */ comments while preserving string/template literals."""
    out: list[str] = []
    i = 0
    n = len(source)
    quote: str | None = None
    while i < n:
        ch = source[i]
        nxt = source[i + 1] if i + 1 < n else ""
        if quote is not None:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(nxt)
                i += 2
                continue
            if ch == quote:
                quote = None
            i += 1
            continue
        if ch in ('"', "'", "`"):
            quote = ch
            out.append(ch)
            i += 1
        elif ch == "/" and nxt == "/":
            i += 2
            while i < n and source[i] != "\n":
                i += 1
        elif ch == "/" and nxt == "*":
            i += 2
            while i + 1 < n and not (source[i] == "*" and source[i + 1] == "/"):
                i += 1
            i += 2
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def extract_balanced_bracket(text: str, open_idx: int) -> str | None:
    """Return substring from `[` at open_idx to its matching `]`, respecting quotes."""
    depth = 0
    quote: str | None = None
    i = open_idx
    n = len(text)
    while i < n:
        ch = text[i]
        if quote is not None:
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == quote:
                quote = None
            i += 1
            continue
        if ch in ('"', "'", "`"):
            quote = ch
        elif ch == "[":
            depth += 1
        elif ch == "]":
            depth -= 1
            if depth == 0:
                return text[open_idx : i + 1]
        i += 1
    return None


def parse_astro_config(
    config_path: Path,
) -> tuple[str, list[str] | None, list[str], list[str]]:
    """Return (base, sidebar_slugs_or_None, sidebar_links, autogenerate_dirs).

    If `sidebar:` is not present in config, sidebar_slugs_or_None is None.
    """
    raw = config_path.read_text(encoding="utf-8")
    cleaned = strip_js_comments(raw)

    base = ""
    base_match = re.search(r"""\bbase\s*:\s*(["'])([^"']*)\1""", cleaned)
    if base_match:
        raw_base = base_match.group(2).strip()
        if raw_base and raw_base != "/":
            base = "/" + raw_base.strip("/")

    sidebar_match = re.search(r"\bsidebar\s*:\s*\[", cleaned)
    if not sidebar_match:
        return base, None, [], []

    block = extract_balanced_bracket(cleaned, sidebar_match.end() - 1)
    if block is None:
        raise ValueError(f"unterminated sidebar array in {config_path}")

    slugs: list[str] = []
    links: list[str] = []
    autogen_dirs: list[str] = []

    for m in re.finditer(r"""\bslug\s*:\s*(["'])([^"']*)\1""", block):
        slugs.append(normalize_slug(m.group(2)))

    for m in re.finditer(r"""\blink\s*:\s*(["'])([^"']+)\1""", block):
        link = m.group(2).strip()
        parsed = urlparse(link)
        if parsed.scheme.lower() in EXTERNAL_SCHEMES:
            continue
        links.append(link)

    for m in re.finditer(
        r"""\bautogenerate\s*:\s*\{[^}]*\bdirectory\s*:\s*(["'])([^"']+)\1""",
        block,
        re.DOTALL,
    ):
        autogen_dirs.append(m.group(2).strip().strip("/"))

    return base, slugs, links, autogen_dirs


def normalize_slug(raw: str) -> str:
    s = raw.strip().strip("/")
    if s == "index":
        return ""
    if s.endswith("/index"):
        return s[: -len("/index")]
    return s


def exists_case_sensitive(path: Path, root: Path, *, expect_dir: bool = False) -> bool:
    """Verify every path component below root exists with exact casing on disk."""
    try:
        rel = path.resolve().relative_to(root.resolve())
    except ValueError:
        return False
    cur = root.resolve()
    for part in rel.parts:
        if not cur.is_dir():
            return False
        try:
            entries = os.listdir(cur)
        except OSError:
            return False
        if part not in entries:
            return False
        cur = cur / part
    return cur.is_dir() if expect_dir else cur.is_file()


def parse_frontmatter(text: str) -> tuple[dict | None, str, str | None]:
    """Return (frontmatter_dict, body, error_message). Frontmatter must start on line 1."""
    if not (text.startswith("---\n") or text.startswith("---\r\n")):
        return None, text, "missing line-1 YAML frontmatter (`---`)"
    lines = text.splitlines(keepends=True)
    end_idx = None
    for idx in range(1, len(lines)):
        if lines[idx].strip() == "---":
            end_idx = idx
            break
    if end_idx is None:
        return None, text, "unterminated YAML frontmatter (missing closing `---`)"
    fm_text = "".join(lines[1:end_idx])
    body = "".join(lines[end_idx + 1 :])
    try:
        data = yaml.safe_load(fm_text)
    except yaml.YAMLError as exc:
        return None, body, f"invalid YAML frontmatter: {exc}"
    if not isinstance(data, dict):
        return None, body, "YAML frontmatter must be a mapping"
    title = data.get("title")
    if not isinstance(title, str) or not title.strip():
        return None, body, "frontmatter missing non-empty `title`"
    return data, body, None


def strip_fenced_and_imports(body: str, *, is_mdx: bool = False) -> str:
    text = FENCED_CODE_RE.sub("", body)
    if is_mdx:
        text = MDX_IMPORT_EXPORT_RE.sub("", text)
    return text


def clean_heading_text(raw: str) -> str:
    # Strip markdown links [label](url) -> label and HTML tags, then strip emphasis markers
    # outside inline code spans so underscores inside `my_var` are preserved.
    s = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", raw)
    s = re.sub(r"<[^>]+>", "", s)
    parts: list[str] = []
    pos = 0
    for m in re.finditer(r"`([^`]*)`", s):
        parts.append(re.sub(r"[*_~]", "", s[pos : m.start()]))
        parts.append(m.group(1))
        pos = m.end()
    parts.append(re.sub(r"[*_~]", "", s[pos:]))
    return "".join(parts).strip()


def github_slugify(heading: str) -> str:
    text = clean_heading_text(heading).lower()
    # Match github-slugger: keep unicode word chars, whitespace, and hyphens; drop punctuation.
    text = re.sub(r"[^\w\s-]", "", text)
    return text.replace(" ", "-")


def collect_anchors(body: str, *, is_mdx: bool = False) -> set[str]:
    cleaned = strip_fenced_and_imports(body, is_mdx=is_mdx)
    # Starlight automatically renders id="_top" on every page's frontmatter H1.
    anchors: set[str] = {"_top"}
    counts: dict[str, int] = {}
    for m in HEADING_RE.finditer(cleaned):
        base_slug = github_slugify(m.group(2))
        if not base_slug:
            continue
        if base_slug in counts:
            counts[base_slug] += 1
            anchors.add(f"{base_slug}-{counts[base_slug]}")
        else:
            counts[base_slug] = 0
            anchors.add(base_slug)
    for m in HTML_ID_RE.finditer(cleaned):
        val = m.group(1) or m.group(2)
        if val:
            anchors.add(val)
    return anchors


def extract_refs(body: str, *, is_mdx: bool = False) -> list[str]:
    cleaned = strip_fenced_and_imports(body, is_mdx=is_mdx)
    # Remove inline code spans so illustrative `[link](...)` inside backticks is ignored.
    cleaned = INLINE_CODE_RE.sub("", cleaned)
    refs: list[str] = []
    for m in MD_LINK_RE.finditer(cleaned):
        target = m.group(1).strip()
        if target.startswith("<") and target.endswith(">"):
            target = target[1:-1].strip()
        else:
            # Strip optional Markdown link title: path "title"
            target = target.split()[0] if target.split() else ""
        if target:
            refs.append(target)
    for m in HTML_ATTR_RE.finditer(cleaned):
        val = (m.group(1) or m.group(2) or "").strip()
        if val:
            refs.append(val)
    for m in SRCSET_RE.finditer(cleaned):
        raw_set = m.group(1) or m.group(2) or ""
        for entry in raw_set.split(","):
            parts = entry.strip().split()
            if parts:
                refs.append(parts[0])
    return refs


def file_to_slug(rel_path: Path, frontmatter: dict | None) -> str:
    if frontmatter and isinstance(frontmatter.get("slug"), str):
        return normalize_slug(frontmatter["slug"])
    no_ext = rel_path.with_suffix("").as_posix()
    return normalize_slug(no_ext)


def discover_starlight_root(repo_root: Path) -> tuple[Path, Path] | None:
    for candidate in CONFIG_CANDIDATES:
        cfg = repo_root / candidate
        if cfg.is_file():
            return cfg.parent, cfg
    return None


def resolve_relative_url_path(base_segments: list[str], rel_url: str) -> list[str] | None:
    """Resolve rel_url against base_segments; return None if it walks above root."""
    segs = list(base_segments)
    for part in rel_url.split("/"):
        if part in ("", "."):
            continue
        if part == "..":
            if not segs:
                return None
            segs.pop()
        else:
            segs.append(part)
    return segs


def validate(repo_root: Path) -> tuple[int, list[str]]:
    repo_root = repo_root.resolve()
    found = discover_starlight_root(repo_root)
    if found is None:
        return 2, [f"error: no astro.config.{{mjs,ts,js}} found under {repo_root} or {repo_root}/docs"]
    starlight_root, config_path = found
    content_dir = starlight_root / "src" / "content" / "docs"
    public_dir = starlight_root / "public"

    if not content_dir.is_dir():
        return 2, [f"error: Starlight content directory not found: {content_dir}"]

    pages = sorted(
        p for p in content_dir.rglob("*") if p.is_file() and p.suffix in CONTENT_EXTS
    )
    if not pages:
        return 2, [f"error: no .md/.mdx files found under {content_dir}"]

    try:
        base, sidebar_slugs, sidebar_links, autogen_dirs = parse_astro_config(config_path)
    except (OSError, ValueError) as exc:
        return 2, [f"error: failed to parse {config_path}: {exc}"]

    violations: list[str] = []
    slug_to_file: dict[str, Path] = {}
    file_to_slug_map: dict[Path, str] = {}
    file_to_anchors: dict[Path, set[str]] = {}
    file_to_body: dict[Path, str] = {}

    # Pass 1: frontmatter, slug registry, and anchor index
    for page in pages:
        rel_display = page.relative_to(repo_root).as_posix()
        text = page.read_text(encoding="utf-8")
        fm, body, fm_err = parse_frontmatter(text)
        if fm_err:
            violations.append(f"{rel_display}: {fm_err}")
        slug = file_to_slug(page.relative_to(content_dir), fm)
        if slug in slug_to_file:
            other = slug_to_file[slug].relative_to(repo_root).as_posix()
            violations.append(f"{rel_display}: duplicate Starlight slug '{slug}' (conflicts with {other})")
        slug_to_file[slug] = page
        file_to_slug_map[page] = slug
        file_to_body[page] = body
        file_to_anchors[page] = collect_anchors(body, is_mdx=page.suffix == ".mdx")

    # Pass 2: internal link, asset, base-path, and anchor checks
    for page in pages:
        rel_display = page.relative_to(repo_root).as_posix()
        slug = file_to_slug_map[page]
        served_segments = [s for s in slug.split("/") if s]
        body = file_to_body[page]

        for ref in extract_refs(body, is_mdx=page.suffix == ".mdx"):
            lower = ref.lower()
            if any(lower.startswith(scheme) for scheme in DANGEROUS_SCHEMES):
                violations.append(f"{rel_display}: disallowed URL scheme in '{ref}'")
                continue
            if ref.startswith("//"):
                violations.append(f"{rel_display}: protocol-relative ref not allowed: '{ref}'")
                continue

            parsed = urlparse(ref)
            if parsed.scheme.lower() in EXTERNAL_SCHEMES:
                continue

            raw_path = unquote(parsed.path)
            fragment = unquote(parsed.fragment)

            # Same-page anchor
            if not raw_path:
                if fragment and fragment not in file_to_anchors[page]:
                    violations.append(f"{rel_display}: broken same-page anchor '#{fragment}'")
                continue

            target_page: Path | None = None

            if raw_path.startswith("/"):
                # Root-relative link
                site_rel = raw_path
                if base:
                    if raw_path == base or raw_path.startswith(base + "/"):
                        site_rel = raw_path[len(base) :] or "/"
                    else:
                        violations.append(
                            f"{rel_display}: root-relative ref '{ref}' omits configured base '{base}'"
                        )
                        continue
                trimmed = site_rel.lstrip("/")
                norm_slug = normalize_slug(trimmed)
                if norm_slug in slug_to_file:
                    target_page = slug_to_file[norm_slug]
                elif trimmed and public_dir.is_dir() and exists_case_sensitive(public_dir / trimmed, public_dir):
                    target_page = None  # valid public asset
                else:
                    violations.append(f"{rel_display}: broken root-relative ref '{ref}'")
                    continue
            else:
                # Relative path: trailing-slash refs and `.` / `..` segments are always
                # served-URL directory/slug refs, never file/asset names.
                basename = raw_path.rstrip("/").split("/")[-1]
                is_dir_nav = raw_path.endswith("/") or basename in ("", ".", "..")
                has_md_ext = not is_dir_nav and basename.endswith(CONTENT_EXTS)
                has_asset_ext = not is_dir_nav and "." in basename and not has_md_ext

                if has_md_ext:
                    candidate = (page.parent / raw_path).resolve()
                    try:
                        candidate.relative_to(content_dir.resolve())
                    except ValueError:
                        violations.append(f"{rel_display}: link escapes docs content root: '{ref}'")
                        continue
                    if not exists_case_sensitive(candidate, content_dir):
                        violations.append(f"{rel_display}: broken relative link '{ref}'")
                        continue
                    target_page = candidate
                elif has_asset_ext:
                    candidate = (page.parent / raw_path).resolve()
                    try:
                        candidate.relative_to(starlight_root.resolve())
                    except ValueError:
                        violations.append(f"{rel_display}: asset escapes Starlight root: '{ref}'")
                        continue
                    if not exists_case_sensitive(candidate, starlight_root):
                        violations.append(f"{rel_display}: broken relative asset '{ref}'")
                        continue
                else:
                    # Directory/slug-style relative link evaluated from the served page URL
                    resolved_segs = resolve_relative_url_path(served_segments, raw_path)
                    if resolved_segs is None:
                        violations.append(f"{rel_display}: relative link escapes site root: '{ref}'")
                        continue
                    target_slug = normalize_slug("/".join(resolved_segs))
                    if target_slug not in slug_to_file:
                        violations.append(f"{rel_display}: broken relative page link '{ref}'")
                        continue
                    target_page = slug_to_file[target_slug]

            if fragment and target_page is not None:
                if fragment not in file_to_anchors.get(target_page, set()):
                    violations.append(
                        f"{rel_display}: broken anchor '#{fragment}' in '{ref}'"
                    )

    # Pass 3: sidebar completeness (when explicitly configured)
    if sidebar_slugs is not None:
        reachable: set[str] = set()
        for s in sidebar_slugs:
            if s not in slug_to_file:
                violations.append(
                    f"{config_path.relative_to(repo_root).as_posix()}: sidebar slug '{s}' does not match any page"
                )
            else:
                reachable.add(s)

        for link in sidebar_links:
            # Starlight automatically prepends `base` to internal sidebar links, so strip
            # only query/fragment and resolve directly against site slugs.
            link_path = urlparse(link.strip()).path
            s = normalize_slug(link_path)
            if s not in slug_to_file:
                violations.append(
                    f"{config_path.relative_to(repo_root).as_posix()}: sidebar link '{link}' does not match any page"
                )
            else:
                reachable.add(s)

        for directory in autogen_dirs:
            if directory in ("", "."):
                reachable.update(slug_to_file.keys())
                continue
            dir_path = content_dir / directory
            if not (dir_path.is_dir() and exists_case_sensitive(dir_path, content_dir, expect_dir=True)):
                violations.append(
                    f"{config_path.relative_to(repo_root).as_posix()}: sidebar autogenerate directory '{directory}' does not exist"
                )
            else:
                prefix = directory + "/"
                for slug in slug_to_file:
                    if slug == directory or slug.startswith(prefix):
                        reachable.add(slug)

        for slug, page in sorted(slug_to_file.items()):
            if slug in ("", "404"):
                continue
            if slug not in reachable:
                rel_display = page.relative_to(repo_root).as_posix()
                violations.append(f"{rel_display}: page (slug '{slug}') is missing from sidebar")

    return (0 if not violations else 1), violations


def main(argv: list[str]) -> int:
    if len(argv) != 2 or argv[1] in ("-h", "--help"):
        print("Usage: check_docs.py <repo_root>", file=sys.stderr)
        return 0 if len(argv) == 2 else 2
    repo_root = Path(argv[1])
    if not repo_root.is_dir():
        print(f"error: repo root does not exist: {repo_root}", file=sys.stderr)
        return 2
    code, messages = validate(repo_root)
    for msg in messages:
        print(msg, file=sys.stderr if code == 2 else sys.stdout)
    return code


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
