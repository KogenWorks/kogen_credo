# Add living specification checked by every build

Slug: living-spec-checked-by-every-build
Model: not applicable — kogen_credo is a stateless static-analysis library and one-shot CLI/BEAM inspection tool without persistent state, concurrency, or a multi-step protocol
Acceptance:
- .kogen/intents/living-spec-checked-by-every-build/acceptance.feature
- features/steps/living-spec-checked-by-every-build__spec.js

Apply the single commit on branch `lab/living-spec` of this repository (with `.kogen/project.yaml` applied through `.kogen/intents/living-spec-checked-by-every-build/protected-changes.json`) to add a zero-dependency living specification under `spec/` run by ExUnit (no new dependencies and no comments, docstrings, or TODOs in code). Past Intents under `.kogen/intents/` remain untouched history and are not rerun.

Deliver these files under `spec/`:
- `spec/README.md`: maps the `spec/` layout, documents how to run `sh spec/check.sh`, and states plainly that no Quint model is included because `kogen_credo` is a stateless static-analysis library and one-shot CLI/BEAM inspection tool without persistent state, concurrency, or a multi-step protocol.
- Prose chapters stating today's caller-visible contract:
  - `spec/prose/01-checks.md` (`CRD-1` through `CRD-6`)
  - `spec/prose/02-integrity.md` (`INT-1` through `INT-3`)
  - `spec/prose/03-cli-and-analysis.md` (`DIF-1` through `DIF-3`, `UNU-1`)
- Standard Gherkin feature files covering every prose requirement with lasting, falsifiable promises:
  - `spec/features/01-checks.feature` (`CRD-1`..`CRD-6`):
    - Error-handling checks: `BroadRescue`, `FailOpenWith`.
    - Test-integrity checks: `TestReadsSource`, `SelfWrittenExpectation`, `TestStartsOsProcess`, `UnlistedStartHelper`, `UndeclaredTestInput`.
    - Test-concurrency checks: `SerialReason`, `SingletonTestGroup`, `TableLockInAsync`, `GlobalNameInventory`.
    - Query, configuration, and domain checks: `RepoAllThenTrim`, `LimitWithoutStableOrder` (including `unique_groups` under `where` `and` vs `or_where`), `UnescapedLikeInput`, `RuntimeEnvDevDefault`, `DomainReach`.
    - Static no-atom module analysis executing `DomainReach` with a configured domain matching the fixture file path so the AST and alias resolver actually run.
    - Dynamic structural parity parsing `.credo.example.exs` with `KogenCredo.Integrity.parse_config/1` to verify every check under `lib/kogen_credo/check/` is enabled with keyword params (not `false` or disabled) and listed in `docs/checks.md`, `KogenCredo.Check.Refactor.DuplicateHelper` is enabled, `Credo.Check.Design.DuplicatedCode` is enabled excluding `test/`, and `docs/configuration.md` embeds `.credo.example.exs` verbatim without hardcoding a check count.
  - `spec/features/02-integrity.feature` (`INT-1`..`INT-3`): gate integrity covering `KogenCredo.Integrity` suppression scanning, non-evaluating config parsing returning `ModuleRef` with no atom creation, and golden-config drift comparison (evidence: lib/kogen_credo/integrity.ex).
  - `spec/features/03-cli-and-analysis.feature` (`DIF-1`..`DIF-3`, `UNU-1`): `KogenCredo.Diff.CLI` regression detection, `text`/`json`/`github` output, `--fail-on`/`--error-rules` exit codes, hard exit-2 errors even with `--fail-on none`, and `KogenCredo.UnusedPublic` `:no_callers`/`:only_local` classification, callback exclusions, and missing-debug-info reporting (evidence: lib/kogen_credo/diff/cli.ex; lib/kogen_credo/unused_public.ex).
- `spec/spec_test.exs`: ExUnit runner verifying unique prose IDs, requirement-tag coverage, and exact 1-to-1 step bindings with zero unused bindings, running all scenarios in one BEAM VM with temporary directories cleaned on exit, and containing no comments, docstrings, or TODOs.
- `spec/check.sh`: executable script (mode `0755`) running `MIX_ENV=test mix test spec/spec_test.exs` and leaving the working tree clean.

Wire `.kogen/project.yaml` via `.kogen/intents/living-spec-checked-by-every-build/protected-changes.json` as a nonempty JSON array of `path`, `before`, and `after` entries (standard padded base64 of the exact current and replacement full file bytes), keeping every existing line byte for byte and inserting only these two lines directly after the `docs` check:

```yaml
    - name: spec
      run: 'sh spec/check.sh'
```

Unchanged behaviour: all existing library code, tests, docs, `.credo.exs`, `.credo.example.exs`, `.formatter.exs`, `mix.exs`, and existing files under `features/steps` do not change, and existing unit tests stay green.

Verification commands satisfied after Build:
- `test -x spec/check.sh && sh spec/check.sh && test -z "$(git status --porcelain -- spec)"`
- `test -f spec/prose/01-checks.md && test -f spec/prose/02-integrity.md && test -f spec/prose/03-cli-and-analysis.md && test -f spec/features/01-checks.feature && test -f spec/features/02-integrity.feature && test -f spec/features/03-cli-and-analysis.feature && grep -qi 'no Quint model' spec/README.md`
- `grep -A1 'name: spec' .kogen/project.yaml | grep -q 'sh spec/check.sh'`

## Decisions
- Wire the spec check into .kogen/project.yaml through protected-changes.json directly after the docs check without editing .kogen/project.yaml during Shape (decision: D1, round 1) (constraint: Keep every existing line of .kogen/project.yaml byte for byte and insert only the spec check entry after docs) (evidence: .kogen/project.yaml) (source: request)
- Keep the living specification zero-dependency under spec/ using ExUnit and no Quint model (decision: D2, round 1) (constraint: Add no dependencies to mix.exs and include no comments, docstrings, or TODOs in spec/spec_test.exs) (evidence: mix.exs; .formatter.exs; test/test_helper.exs) (source: request)
- Apply the single commit on branch lab/living-spec of this repository to add the living specification under spec/ with .kogen/project.yaml applied through protected-changes.json (decision: D4, round 1) (constraint: All spec/ files, prose IDs, feature coverage, and runner checks match the contract specified in the Intent) (evidence: docs/diff-checks.md) (revises: D3 because the request requires applying the single commit on branch lab/living-spec rather than reimplementing from prose) (source: request)

## Source comparison
- Applying the single commit on branch `lab/living-spec` for the `spec/` living specification (`spec/README.md`, `spec/prose/01-checks.md`..`03`, `spec/features/01-checks.feature`..`03`, `spec/spec_test.exs`, `spec/check.sh`): addressed in prose, D4, and acceptance scenarios 1 through 4.
- All required Credo check, parity, integrity, diff CLI, and unused-public coverage (`CRD-1`..`CRD-6`, `INT-1`..`INT-3`, `DIF-1`..`DIF-3`, `UNU-1`): addressed in prose and acceptance scenario 1.
- No new dependencies and no comments, docstrings, or TODOs in `spec/spec_test.exs`: addressed in prose, D2, and acceptance scenario 2.
- Runner enforcement of unique prose IDs, requirement-tag coverage, and exact 1-to-1 step bindings: addressed in prose and acceptance scenario 3.
- Executable `spec/check.sh` running `MIX_ENV=test mix test spec/spec_test.exs` and leaving `spec/` clean: addressed in prose and acceptance scenario 4.
- Protected replacement of `.kogen/project.yaml` via `.kogen/intents/living-spec-checked-by-every-build/protected-changes.json` inserting `- name: spec` / `run: 'sh spec/check.sh'` after `docs`: addressed in `protected-changes.json`, prose, and acceptance scenario 5.

## Tests
- Living specification prose ID uniqueness, requirement-tag coverage, exact 1-to-1 step bindings, and single-VM scenario execution with temp directory cleanup: spec/spec_test.exs (integration)
- Executable living specification entry point and clean working tree after execution: spec/check.sh via acceptance.feature (scenario)
- Registered spec check in .kogen/project.yaml: protected-changes.json and acceptance.feature (scenario)
- Unchanged existing library checks, integrity helpers, diff CLI, unused-public analysis, and documentation: existing mix test, mix credo --strict, and mix docs --warnings-as-errors checks (existing)

## Feasibility
- none
