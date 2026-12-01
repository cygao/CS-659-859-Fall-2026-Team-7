# ADR-0001: Checkpoint Platform And Storage

- **Status:** Provisional for the checkpoint
- **Date:** 2026-11-30
- **Decision owner:** Team

## Context

The team has two days to show a working app path. A collaborator has supplied a SwiftUI job editor. The checkpoint adds a board and resume review flow.

## Options

| Option | Benefits | Costs and risks |
| --- | --- | --- |
| SwiftUI package with local JSON files | Builds on the existing feature and needs no database service | JSON does not use the proposed SQLite constraints or migration path |
| SwiftUI with SQLite | Matches the proposed local schema and supports relational checks | Needs an adapter and integration work during the short checkpoint |
| Tauri, React, SQLite, and Ollama | Offers a web UI and a choice of local models | Requires a new app shell, Rust setup, and a model service |

## Checkpoint decision

Use the current Swift package and local JSON files for the checkpoint. Keep the SQLite migration for later review. Do not treat this choice as the final platform decision.

Offer the Apple Foundation Models path only when the system reports that its on-device model is available. This requires macOS 26 or newer and Apple Intelligence. Keep the labeled deterministic mock as a separate user choice. Do not claim that the real model works until the team runs it on a compatible Mac.

## Validation

1. Build and launch with `./scripts/run-fieldnote-macos.sh` on a clean Mac.
2. Add, edit, and move a job. Restart the app and confirm that the data remains.
3. Save a master resume, review suggestions, and save accepted edits for one job.
4. Confirm that the master resume does not change.
5. Test Apple model availability and output on a compatible Mac.
6. Decide whether to keep JSON or connect SQLite after the checkpoint.

## Consequences

The app can show one workflow with the current SwiftUI feature. Local JSON files are the live store for this checkpoint. The SQLite schema is not connected. The team must revisit platform and storage choices after the checkpoint.
