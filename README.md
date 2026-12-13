# CS-659-859-Fall-2026-Team-7

This repository contains a local job application tracker and resume tailoring app.

## Current checkpoint

The Swift package includes job entry and editing, a Kanban board, and a resume review flow. It stores jobs and resume data as local JSON files. The SQLite migration is not connected to the app.

The resume screen offers two choices. The mock uses fixed formatting rules and does not call a model. The Apple option uses the on-device Foundation Models framework when Apple Intelligence is available on macOS 26 or newer. The real model path has not been verified on another machine.

## Requirements

- macOS 13 or newer to build and run the app
- A compatible Swift toolchain; the package requires Swift 5.9 or newer
- macOS 26 or newer with Apple Intelligence available to use the on-device model

## Build and launch

From the repository root, run:

```sh
./scripts/run-fieldnote-macos.sh
```

This script builds and opens the demo app. To run the tests, use:

```sh
swift test
```

## Local data

The app stores job data at `~/Library/Application Support/Fieldnote/jobs-demo.json` and resume data at `~/Library/Application Support/Fieldnote/resumes.json`. The first launch creates synthetic job examples. Do not put real resume data in sample files or commit local data.

## Demo workspace

Select **Load demo data** in the sidebar to open a separate temporary workspace with synthetic jobs and a synthetic resume. Select **Reset demo** to open a new empty demo workspace. Select **Return to my data** to restore the normal local workspace. Each action asks for confirmation. Unsaved edits in open windows are lost when the workspace changes.

Demo workspaces are temporary. The app starts with the normal local workspace after a restart. The reset does not erase prior demo files. The operating system can remove temporary files later.

Read [project.md](project.md), [AGENTS.md](AGENTS.md), and [the application model](docs/application-model.md) before changing shared behavior. The app and model remain checkpoint work. See [the platform decision](docs/decisions/ADR-0001-platform.md) for open choices and validation needs.

Read [the resume tailoring study synthesis](evaluation/results/STUDY-SYNTHESIS-2026-12.md) for experiment results, limits, and future investigations.
