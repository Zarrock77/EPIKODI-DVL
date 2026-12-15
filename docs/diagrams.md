# Diagrams in the documentation

Where the documentation has a diagram, and how a diagram is written. Asked at the December
follow-up ([record](december-follow-up.md)), done in #493.

## Format: Mermaid

A diagram is a fenced `mermaid` block in the Markdown page: `flowchart` for components and pipelines,
`sequenceDiagram` for messages over time, `erDiagram` for tables. GitHub renders it as it is; the
MkDocs site renders it through the `pymdownx.superfences` setting of `mkdocs.yml` (installed with
`mkdocs-material`, no other dependency). The `check-yaml` hook runs with `--unsafe` (syntax check only), because
it cannot load the `!!python/name` tag of `mkdocs.yml`.

The Mermaid version is pinned in `extra_javascript` of `mkdocs.yml` (11.12.2). The unpinned latest
11.x (11.17.2 on 2026-12-14) leaves the arrow heads of the sequence diagrams unthemed, almost invisible
in the dark theme. Before raising the version, look at a sequence diagram in both themes. Dependabot
does not follow this line.

Not chosen: committed SVG images (exported by hand, they drift from their source, and keep a white
background in the dark theme), and a renderer in the build (`mermaid-cli`, Kroki), which adds a
dependency or a service.

Known limit: the site loads the Mermaid script from `unpkg.com` when a page is read, so without
internet the site shows no diagram; the text alternative stays. GitHub and the product are not
concerned.

## Text alternative

Every diagram has both:

1. `accTitle` and `accDescr` in its source, read by screen readers;
2. the same information as visible text next to it (a numbered list or a table).

No colour or style is set in a diagram: the theme chooses them, and nothing is told by colour alone.

## Pages with a diagram

| Page | Diagram |
|---|---|
| [`README.md`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/README.md) | Daemon and clients |
| [Architecture overview](architecture.md) | Components, and the five data flows: discovery, pairing, library, playback, remote control |
| [ADR 0002](adr/0002-daemon-clients-architecture.md) | Daemon and clients (the drawing only changed, not the decision) |
| [Control API](daemon/control-api.md) | How a command travels |
| [Getting started](getting-started.md) | What runs where in the three paths |
| [Generated Dart client](daemon/api-client.md) | From the FastAPI routes to the Dart code of both apps |
| [Data model](daemon/data-model.md) | Entities: library, profiles, extensions and devices |
| [Packages](ci/packaging.md) | From a push to `main` to the three packages |
| [`CONTRIBUTING.md`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/CONTRIBUTING.md) | Branches and merge types (read on GitHub only) |

Drawings that are not diagrams stay as text: file trees, HTTP examples, log and event traces, and the
READMEs of `prototypes/`. Procedures keep their commands.
