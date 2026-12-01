# Architecture

The checkpoint uses a SwiftUI Swift package with local JSON stores. These are provisional choices for the two-day checkpoint. The SQLite migration is not connected to the app. Keep persistence and resume tailoring behind service boundaries.

## Components

| Component | Responsibility |
| --- | --- |
| Features | Collect user input and show application data and suggestions |
| Application repository | Save, load, update, and delete local records |
| Tailoring service | Return structured suggestions for a resume and a job |
| Local JSON storage | Persist jobs, the master resume, suggestions, and tailored versions for the checkpoint |
| Apple model adapter | Offer on-device suggestions when Apple Intelligence is available |

The feature layer must not issue SQL or call a model directly. The repository must not format screens. The model adapter must not save accepted content.

## Service contracts

Use these behavior-level contracts in any implementation:

```text
ApplicationRepository
  listApplications() -> [JobApplication]
  saveApplication(JobApplication) -> JobApplication
  deleteApplication(id)
  loadMasterResume() -> Resume?
  saveMasterResume(Resume) -> Resume
  listSuggestions(applicationID) -> [ResumeSuggestion]
  saveSuggestion(ResumeSuggestion) -> ResumeSuggestion
  saveTailoredResume(TailoredResume) -> TailoredResume
  loadTailoredResumes(applicationID) -> [TailoredResume]

ResumeTailoringService
  suggest(resume: Resume, job: JobApplication) -> [ResumeSuggestion]
```

The app offers an explicitly labeled deterministic mock. It returns formatting suggestions and does not call a language model.

The optional Apple model path requires macOS 26 or newer and Apple Intelligence availability. The app must show when the model is unavailable. It must not switch to the mock without the user's choice. Do not add a remote model service.

## Persistence

The checkpoint app uses atomic local JSON writes. The SQLite schema in `migrations/` is a future option and is not connected. The team must choose the persistence adapter after the checkpoint.

Jobs use the shared `JobApplication` record across the editor and board. The app must reject blank company, role, or description values and must reject stale edits.

Each suggestion and tailored resume stores the exact source resume text and its update time. The snapshot keeps the source clear when the user edits the master resume later. The user must accept each change before the app saves a tailored version.

An interchange importer must check that each accepted suggestion ID exists, has decision `Accepted`, and belongs to the same job as the tailored resume.

`migrations/001_initial.sql` defines a proposed schema. `schemas/application-data.schema.json` defines JSON interchange. Neither file is the live app store.

## Local data and privacy

Keep user data on the user's computer. Do not log resume or job description text. Use synthetic data in tests, screenshots, and demos. Do not add cloud sync, accounts, or remote storage without a new team decision.

## Validation still required

- Launch the app with `./scripts/run-fieldnote-macos.sh` on a clean Mac.
- Add, edit, and move a job. Restart the app and confirm the job remains.
- Save the master resume, accept and reject suggestions, and save a tailored version.
- Confirm that the master resume remains unchanged.
- Test the Apple model on a compatible Mac. Its behavior has not been verified.
- Decide if the team will keep JSON storage or connect the SQLite schema.
- Decide how to define `Closed` and whether to add file export.
