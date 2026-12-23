# Enable DuplicatedCode in the example config

Slug: credo-example-turns-on-duplicate-detection
Model: not applicable — the change updates configuration and documentation files and keeps no state
Acceptance:
- .kogen/intents/credo-example-turns-on-duplicate-detection/acceptance.feature
- features/steps/credo-example-turns-on-duplicate-detection__steps.js

The example configuration `.credo.example.exs` currently enables only this library's own checks (36 checks at HEAD, including `TableLockInAsync`). Anyone who copies it gets `DuplicateHelper` for small private helpers with the same name across modules, but not Credo's `Credo.Check.Design.DuplicatedCode` for larger copied functions.

Update the repository as follows:

- `.credo.example.exs`: keep all 36 existing `KogenCredo` entries unchanged and enable `Credo.Check.Design.DuplicatedCode` with its default size (no `mass_threshold` parameter), excluding `test/` with Credo's per-check `files` parameter (`files: %{excluded: ["test/"]}`). Include a comment explaining why `test/` is excluded (repeated test data produces noisy findings).
- `docs/configuration.md`: update the `elixir` configuration block by hand in the same change so it is equal to `.credo.example.exs`.
- `README.md`: name both duplicate checks, `DuplicateHelper` and `DuplicatedCode`, state what each one finds, and state that `DuplicatedCode` belongs to Credo.
- `CHANGELOG.md`: add a line under `## Unreleased`.

Boundaries:

- `.credo.exs` stays unchanged.
- `docs/checks.md` stays unchanged as the catalog of this library's own checks.
- No release, no version change in `mix.exs`, and no edits to released entries in `CHANGELOG.md`.

## Decisions
- .credo.example.exs keeps all 36 existing KogenCredo check entries at HEAD (including TableLockInAsync, added after the request was drafted with 35) and adds Credo.Check.Design.DuplicatedCode with its default size and test/ excluded via per-check files (decision: D1, round 1) (constraint: Keep all 36 existing KogenCredo entries unchanged) (constraint: Enable Credo.Check.Design.DuplicatedCode without setting mass_threshold and with test/ excluded via per-check files) (evidence: .credo.example.exs; docs/checks.md) (source: request)
- docs/configuration.md holds the full text of .credo.example.exs in its elixir code fence and has no generator command, so Build updates both files to match (decision: D2, round 1) (constraint: Keep the elixir code block in docs/configuration.md equal to .credo.example.exs) (evidence: docs/configuration.md; .credo.example.exs) (source: request)
- make ci in Makefile runs the exact five commands already configured in .kogen/project.yaml (format, compile, test, credo, docs), so those configured checks cover acceptance item 5 without a duplicate scenario (decision: D3, round 1) (constraint: Do not duplicate make ci inside acceptance.feature) (evidence: Makefile; .kogen/project.yaml) (source: request)
- Acceptance runs mix credo with .credo.example.exs against a temporary project directory containing minimal mix.exs and priv/repo/seeds.exs files alongside the duplicated lib/ and test/ files, without fetching packages, and removes the directory in a finally block (decision: D4, round 1) (constraint: No packages are fetched and the temporary directory is always removed) (evidence: .credo.example.exs; test/kogen_credo/check/core_review/credo_dispatch_test.exs) (assumption: Credo reads explicit file entries in files.included directly, so the temporary directory includes minimal mix.exs and priv/repo/seeds.exs files) (source: request)

## Source comparison
- Need 1 and Acceptance 1 (`.credo.example.exs` enables `Credo.Check.Design.DuplicatedCode` with default size, `test/` excluded via per-check `files`, and comment): addressed in prose and Scenario 1; HEAD has 36 existing `KogenCredo` entries (`TableLockInAsync` landed after the request's "35"), so all 36 are kept plus `DuplicatedCode` (37 total)
- Acceptance 2 (Credo started from this repository with `.credo.example.exs` on a temporary project directory reports `DuplicatedCode` for `Sample.First` and `Sample.Second` under `lib/` and none under `test/`, with no package fetch and directory removed): addressed in Scenario 2
- Need 2 and Acceptance 3 (`docs/configuration.md` configuration text equals `.credo.example.exs`): addressed in prose and Scenario 1
- Need 3 and Acceptance 4 (`README.md` names `DuplicateHelper` and `DuplicatedCode`, says what each finds, and says `DuplicatedCode` belongs to Credo): addressed in prose and Scenario 3
- Need 4 (`.credo.exs` unchanged) and `docs/checks.md` unchanged: stated as boundaries in prose
- Need 5 (`CHANGELOG.md` line under `## Unreleased`, no release or version change): addressed in prose and Scenario 3
- Acceptance 5 (`make ci` passes): addressed by the configured checks `format`, `compile`, `test`, `credo` and `docs` in `.kogen/project.yaml`
- Measurements on eight Elixir projects from 23 December: background only

## Tests
- .credo.example.exs keeps all 36 existing KogenCredo entries and adds Credo.Check.Design.DuplicatedCode excluding test/ with default size: example configuration scenario in acceptance.feature (scenario)
- Credo started with .credo.example.exs on a temporary project directory reports DuplicatedCode under lib/ and skips test/, without fetching packages and removing the directory: Credo CLI scenario in acceptance.feature (scenario)
- docs/configuration.md configuration block equals .credo.example.exs: example configuration scenario in acceptance.feature (scenario)
- README.md names DuplicateHelper and DuplicatedCode and CHANGELOG.md adds an Unreleased line: documentation scenario in acceptance.feature (scenario)
- Repository passes make ci: configured checks format, compile, test, credo and docs in .kogen/project.yaml (existing)

## Feasibility
- none
