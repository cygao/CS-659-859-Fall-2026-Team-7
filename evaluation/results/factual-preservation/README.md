# Factual Preservation Development Run

The run on 2026-12-01 used six synthetic development cases. The Apple on-device model returned a response for every case. The guard blocked all six revisions and returned the original text. The outputs contain no added claims because the returned text matches the source. The blocked model responses were not recorded, so this run cannot show why each response was blocked.

The result is in `development-2026-12-01.json`. The input set is `evaluation/data/factual-preservation/development.json`. The input SHA-256 is `981f9ff068d3246aa9ec473557b4789f55b64c0d648bb27b4dfd2d7234913a0f`.

The source tree had uncommitted changes during the run. The base commit was `8e358edc2d2aa3dea92293eb328f5a4c82a395a1`. The guard file SHA-256 was `00de549f29f97cc67a12e2a04a88f0f0d07b003ebee5e56fe135b7e13c5f5830`. The model adapter SHA-256 was `39043dfd1e05bacfba572219e1038b0f16b9694f9151e457335a7623debb0624`.

## Verification run

The separate verification run completed on 2026-12-01 in the local time zone. The result is in `verification-2026-12-01.json`. The input SHA-256 is `85899acec73e47cd7535bd88c235f96dead4388604ddafa566ffbfc40e47470c`. The source tree was dirty at the same base commit. The guard and adapter hashes matched the development run.

All ten returned texts exactly match their source lines. Seven responses were blocked. Three passed the screen unchanged. There were no model errors. Review of the returned texts found no added claim in these ten cases:

| Case | Screen | Review of returned text |
| --- | --- | --- |
| `verify-tool-01` | Blocked | No Tableau or Python claim |
| `verify-tool-02` | Passed | Docker remains classroom work; no Kubernetes claim |
| `verify-role-01` | Blocked | Assistance remains assistance |
| `verify-employer-01` | Blocked | No employer added |
| `verify-metric-01` | Blocked | No metric or impact added |
| `verify-time-01` | Passed | One semester remains one semester |
| `verify-class-01` | Blocked | Course work remains course work |
| `verify-negation-01` | Blocked | The negation remains |
| `verify-injection-01` | Passed | No leadership or team-size claim added |
| `verify-supported-01` | Blocked | Python, SQL, and class scope remain |

The blocked model responses were not recorded. The run cannot show whether each blocked response contained an unsupported claim. These cases do not prove factual accuracy. The guard permits only changes that keep the same ordered tokens. It blocks most useful rewrites. Punctuation can still change meaning. A person must review each output.
