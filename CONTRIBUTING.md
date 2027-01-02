# Contributing to LispM

Thank you for your interest in contributing to LispM. Please read these guidelines before opening a Pull Request so review time stays focused and predictable.

## Before You Write Code

- **Open an issue first for non-trivial changes.** New subsystems, architectural changes, new runtime dependencies, or changes to user-facing defaults must be discussed in an issue before opening a PR.
- **Check `main` and recent PRs.** Do not submit a parallel implementation of a subsystem that already exists on `main` (for example, `.lapp` bundles, desktop windowing, or kernel RPC). Build on the existing design or discuss replacing it in an issue first.
- **Keep scope narrow.** One PR should solve one well-defined problem: one bug fix, one focused feature, or one small refactor.

## What Will Not Be Accepted

- **Fork dumps or multi-subsystem drops.** PRs that bundle multiple unrelated subsystems or thousands of lines of reconstructed history into a single branch will be closed without review. Split independent fixes into separate PRs.
- **Unverified or partially broken submissions.** Do not open a PR against `main` with known failing tests, unrun local checks, or placeholder/missing build artifacts.
- **New runtime dependencies without prior agreement.** Core Emacs Lisp components (`sdk/`, `builtin/`, `desktop/`, `runtime/kernel/lisp/`) should not introduce new external runtime dependencies (such as Python, Swift, or extra background daemons) unless explicitly approved in an issue.
- **Silent changes to defaults or repository root clutter.** Do not change user-facing defaults (such as `lispm-kernel-program-source`) or add ad-hoc `.command` or release installer scripts to the repository root without prior discussion.

## Code & Style Requirements

- **Emacs Lisp:**
  - Every `.el` file must declare `;;; -*- lexical-binding: t; -*-` on the first line.
  - Explicitly `require` every library you use (do not rely on transitive requires) and avoid calling private (`--`) symbols across module boundaries.
  - Byte-compilation must pass with zero warnings.
- **Common Lisp (`runtime/kernel/`):**
  - Preserve worker fault isolation and existing wire protocol compatibility unless a protocol version bump is agreed on.
  - Do not hardcode OS-specific constants or paths without platform guards.
- **Licensing:**
  - All new source files must include an `SPDX-License-Identifier: AGPL-3.0-or-later` header and retain existing copyright notices.
  - Do not commit prebuilt binaries, personal paths, raw debug logs, or third-party assets without clear license compatibility.

## Required Verification

Run the checks relevant to the areas you touched before opening a PR:

```sh
# Full default check (SDK, Builtin Apps, Runtime Auth & Security)
make check

# Kernel Elisp byte-compilation and Lisp tests
make -C runtime/kernel compile
make -C runtime/kernel all test-lisp

# Agent module boundaries, byte-compilation, and tests
make -C agent check-layers LISPM_UI=../sdk LISPM_AUTH=../runtime/auth
make -C agent compile LISPM_UI=../sdk LISPM_AUTH=../runtime/auth
make -C agent test LISPM_UI=../sdk LISPM_AUTH=../runtime/auth
```

### Chat visual checks

The `Agent visual checks` job runs on pull requests and pushes to main.
It exercises the real chat keymaps on a private Xvfb display and compares
PNG regions with the [Desktop visual harness](https://github.com/LispMachineLab/lispm-desktop/blob/3b670475d38de1838b0ada533a00199a7de5e6af/docs/visual-checks.md).
The suite covers 13 scenarios with 43 screenshot checkpoints.

| Surface | Actions and assertions | PNGs |
| --- | --- | ---: |
| Welcome and approvals | Preserve the welcome box while typing, change effort, move the selection without approving | 5 |
| Conversation and tools | Stream Markdown, copy fenced code, expand summaries and nested calls, check edit previews, errors and denied calls | 14 |
| Settings and menus | Validate and cancel model setup, filter slash commands, move, dismiss and confirm an effort popup | 13 |
| Sessions and panes | Resume conversations, isolate drafts across split windows, reflow, preview a transcript and return | 11 |

X11 exports one frame at a time. The effort menu tests capture the live
child frame directly, then verify its effect on the parent chat. Model
traffic, external tools and the desktop clipboard are unnecessary.

To reproduce on Linux, install graphical X11 Emacs 30.1+ with Cairo,
ImageMagick 7, DejaVu Sans Mono, Symbola, Xvfb and xauth. With the usual sibling
checkouts and the [pinned revisions](.github/workflows/visual.yml) used by
CI, including Desktop #325, run `make test-visual`. Set
`LISPM_DESKTOP` to point to a different Desktop checkout. The runner uses
a temporary home, a synthetic backend and a separate display. Desktop is
only needed for this target.

Inspect the `agent-visual` CI artifact or the printed directory under
`.cache/visual/` for the screenshots, `report.json`, Emacs log and any
failure images. For exact comparisons, pass `VISUAL_BASELINE=/path/to/run`
from an approved run with the same fonts, Emacs build and display settings.
By default, the local command compares states within one run.

On every pull request, a separate `Visual baseline` job checks the
`agent-visual` artifact against [reference images](test/visual/baselines)
from the base commit on `main`. Every decoded RGBA pixel must match.
Missing or extra checkpoints also fail. The five original images come from
the [main run after #81](https://github.com/LispMachineLab/lispm-agent/actions/runs/53299719524/job/165062607335).

After a successful comparison, CI replaces the effort popup's `moved.png`
with `opened.png` in a temporary copy of the run. It requires the verifier
to reject exactly that checkpoint for changed pixels, including when a PR
updates reference images. A pass or a different failure fails CI.

Add a tagged `lispm-visual` ERT test in a `test/visual/*-scenarios.el`
file. Name it `lispm-agent-workflow-…` so the existing startup checks run
first. Use unique synthetic roles and stable checkpoint names. The runner
discovers these files and checks that every tracked PNG was captured.

CI never updates these references. For an intentional change, inspect
`visual-diff` and `agent-visual`. Commit only the intended PNG changes
under `test/visual/baselines/`. CI still reports differences from the
base and checks the entire proposed set against the captured frames.
An exact match passes automatically, without a separate approval or
manual re-run.

### CLI and terminal checks

Run `make test-cli` with Emacs 30.1+, tmux, Python 3 and curl. The
`Agent CLI checks` job runs the same target on Linux. It calls
`bin/lispm-batch` for usage, invalid input and a complete JSON turn
against a loopback fixture. It checks the transcript and token counts.
A detached tmux server then runs `emacs -nw` with the LispM terminal,
enters a multiline draft and narrows the pane from 128 to 92 columns.
The check waits for intact borders and input rules after resizing, then
verifies the draft indentation and newline hint. The `agent-CLI` artifact
contains all three terminal snapshots. Both checks use temporary homes.

All GitHub Actions checks on the PR must be green before merge.

## Pull Request Checklist

- Use a clear commit and PR title (e.g. `fix(desktop): ...`, `feat(kernel): ...`).
- Fill out the PR template: explain **what** changed, **why**, and **how** you tested it.
- Reference the related issue (e.g. `Fixes #123`).
- Keep commits clean and rebased on current `main`.
