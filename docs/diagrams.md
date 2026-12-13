# Diagrams in the documentation

Where the documentation needs a diagram, and how a diagram is written. Asked at the December
follow-up ([record](december-follow-up.md)), tracked in #493.

**Status: proposed.** The list and the format wait for a confirmation before any drawing is replaced.

## Format: Mermaid

A diagram is a fenced `mermaid` block in the Markdown page: `flowchart` for components and pipelines,
`sequenceDiagram` for messages over time.

- GitHub renders it as it is.
- The MkDocs site renders it once `mkdocs.yml` declares the fence with `pymdownx.superfences`, which
  `mkdocs-material` already installs: no new dependency. The strict build and the rendering of a
  flowchart and a sequence diagram were tried on a throwaway site with that setting (2026-12-14).
- The `check-yaml` pre-commit hook cannot read the `!!python/name` tag this setting needs, so it has
  to skip `mkdocs.yml`; the strict build still checks that file.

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

## Pages that need a diagram

Text drawings to replace:

| Page | Drawing | Diagram |
|---|---|---|
| [`README.md`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/README.md) | Architecture | flowchart |
| [Architecture overview](architecture.md) | Components | flowchart |
| [Architecture overview](architecture.md) | The five data flows: discovery, pairing, library, playback, remote control | five sequence diagrams |
| [ADR 0002](adr/0002-daemon-clients-architecture.md) | Decision (the drawing only, not the decision) | flowchart |
| [Control API](daemon/control-api.md) | How a command travels | sequence |

Pages explained mostly by commands, where the commands stay:

| Page | What the diagram shows | Diagram |
|---|---|---|
| [Getting started](getting-started.md) | What runs where, and which address reaches the daemon, in the three paths | flowchart |
| [Generated Dart client](daemon/api-client.md) | From the FastAPI routes to the Dart code of both apps | flowchart |
| [Packages](ci/packaging.md) | From a merge into `main` to the three packages | flowchart |
| [`CONTRIBUTING.md`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/CONTRIBUTING.md) | Story branch, `dev`, `main`, and the merge type of each (read on GitHub only) | flowchart |

Already drawn: [data model](daemon/data-model.md) shows three SVG files exported by hand from the
Mermaid source folded under them. With the fence declared, the source renders by itself, so the SVG
files and the export step can go.

Left as they are: file trees, HTTP examples, log and event traces, measurement and test procedures
(commands to type, no parts to relate), and the READMEs of `prototypes/`.
