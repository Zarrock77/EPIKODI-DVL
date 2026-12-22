# Use of AI in the DVL project

Tool: **Claude Code**. Its use is declared in the README (section « Use of AI »), as the brief
requires. Commits do not mention AI: the declaration lives in the README, and a pull request that
gives the tool a new kind of task updates it.

## What was delegated to AI

Precise tasks, defined by the group:

- **First drafts of the code** (daemon, desktop app, mobile app), **of their tests** and of the
  **documentation** of each component.
- **Writing down our decisions**: ADRs, `CLAUDE.md`, user stories and tasks from our sprint planning,
  the interface specification from our Penpot mockup.
- **Researching the free media** of the demo library: checking each licence at its source, computing
  the checksums.
- **Code reviews and audits**, on top of our own reviews.
- **Checks on an Android emulator**: running the phone app against the desktop app, network cuts and
  TalkBack included. They do not replace the tests on real hardware.
- **Work organisation**: one story = one branch, handed to an agent that codes, runs the tests and
  writes the docs. We review the pull request before merging it.

## What was not delegated

- **Decisions**: the stack, the architecture (the ADRs), the scope and its reductions, the backlog
  priorities, the PO's choices.
- **Tests on real hardware**: 4K playback on Windows and Linux, the NVDA and Orca screen readers,
  discovery and pairing on a real Android phone, phone-to-player latency.
- **Validation**: review of the pull requests by another member, merges, releases.
- **Follow-up and defence**: the demo, the rehearsal, acting on the feedback.

## Why

- **Save time** on well-defined tasks we could have done ourselves: about 165 person-days requested
  for about 100 available.
- **Risk decides**: what commits the project (architecture, security, product choices, final
  validation) stays with us. What is well defined and can be checked by tests can go to the tool.
- **Safeguards**:
  - automated offline tests on every pull request;
  - a human review before every merge;
  - rules written in `CLAUDE.md`: no secret in the repository, accessibility in every pull request,
    never present as checked what was not checked;
  - **every member must be able to explain any part of the code**, including the parts drafted by
    the tool.

## Note

A large part of the code was first written by the tool. We say so openly: the decisions, the checks
and the responsibility for the result remain ours.
