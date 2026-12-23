# Documentation

## Purpose

All the documentation of the media center, in Markdown and in English only. The pages read as they
are on GitHub, and [MkDocs](https://www.mkdocs.org/) with the Material theme builds them into a
searchable site with the same content.

## Sections

| Section | For whom | Where |
|---|---|---|
| User guide | The person using the media center and its remote control | [`user/`](user/README.md), and [getting started](getting-started.md) for running the prototype |
| Technical | Members of the group: how each component works, its API, settings, tests and limits | The [architecture overview](architecture.md) (components, data flows) and the [diagram rules](diagrams.md), then one folder per component: [`daemon/`](daemon/README.md), [`desktop/`](desktop/README.md), [`mobile/`](mobile/README.md), [`ci/`](ci/README.md); the [demo library](demo-library/README.md) (free media, licences, hard file names); the [POC report](poc-report.md); the [December follow-up](december-follow-up.md) (demo script, status, feedback template); and the [defence demo script](defence-demo.md) (connecting a device live) |
| Design | Anyone building or reviewing the interface: product identity, style guide, the full interface specification | [`design/`](design/README.md) |
| ADR | Anyone asking why a decision was taken | [`adr/`](adr/0001-stack.md) |
| Extensions | Developers of an extension | [`extensions/`](extensions/README.md) |

## Files

| File | Role |
|---|---|
| `mkdocs.yml` (repository root) | Site settings and the navigation (`nav`), which lists every page |
| `docs/<folder>/README.md` | Index of a folder: purpose, files, list of its pages |

## Build and preview the site

From the repository root, with [uv](https://docs.astral.sh/uv/) (it downloads the pinned MkDocs
versions the first time):

```
uvx --with mkdocs-material==9.7.7 mkdocs@1.6.1 serve      # preview on http://127.0.0.1:8000, reloads on save
uvx --with mkdocs-material==9.7.7 mkdocs@1.6.1 build      # static site in site/ (ignored by git)
```

The build is strict: a broken link, a page missing from `nav` or a `nav` entry without its file stops
it with an error. Port 8000 is also the daemon's: stop one, or add `-a 127.0.0.1:8001` to `serve`.

## Writing a page

- One short page per subject, in the folder of its component; add it to the folder's `README.md`
  and to `nav` in `mkdocs.yml`. The full rule is in `CLAUDE.md` (Conventions, Documentation).
- Link between pages with relative paths (`../daemon/api.md`). A file outside `docs/` (code, root
  README) is not part of the site: link it with its full GitHub URL on `dev`, such as
  `https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/daemon/README.md`.
- Images go in an `images/` folder next to the pages that use them, with a text alternative.

## Known limits

- The site is not published. CI runs the strict build on every pull request that changes `docs/`
  or `mkdocs.yml` ([CI pipeline](ci/pipeline.md)), but it does not check links to files outside
  `docs/` (full GitHub URLs).
- MkDocs is pinned to 1.6.1: MkDocs 2.0 drops the plugin and theme system that Material relies on.
