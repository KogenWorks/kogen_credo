# kogen_credo specification

This folder is the living specification of `kogen_credo`, checked by every Build through `sh spec/check.sh`.

`kogen_credo` provides opt-in Credo checks for generated-code and test-gate integrity (`KogenCredo.Check.*`), pure suppression and golden-config helpers (`KogenCredo.Integrity`), Git-diff regression checks (`KogenCredo.Diff` / `mix kogen.diff_check`), and compiled-BEAM unused-public analysis (`KogenCredo.UnusedPublic` / `mix kogen.unused_public`).

## Structure

- `spec/prose/01-checks.md` (`CRD-1` to `CRD-6`) — Credo checks across error handling, test integrity, test concurrency, queries/config/domains, static module names, and catalog/example parity.
- `spec/prose/02-integrity.md` (`INT-1` to `INT-3`) — suppression scanning, non-evaluating config parsing, and golden-config drift detection.
- `spec/prose/03-cli-and-analysis.md` (`DIF-1` to `DIF-3`, `UNU-1`) — `mix kogen.diff_check` CLI rules/severities/errors and `KogenCredo.UnusedPublic`.
- `spec/features/01-checks.feature`, `spec/features/02-integrity.feature`, `spec/features/03-cli-and-analysis.feature` — executable Gherkin scenarios.
- `spec/spec_test.exs` — ExUnit runner that parses every feature, checks requirement coverage and step bindings, and runs every scenario in one BEAM VM.
- `spec/check.sh` — runs `MIX_ENV=test mix test spec/spec_test.exs`.

## Checking it

```sh
sh spec/check.sh
```

## Model

No Quint model is included. `kogen_credo` is a stateless static-analysis library and one-shot CLI/BEAM inspection tool with no persistent state, concurrency, or multi-step protocol.
