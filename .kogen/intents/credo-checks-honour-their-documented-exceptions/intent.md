# Fix Credo check exceptions and three silent tests

Slug: credo-checks-honour-their-documented-exceptions
Model: not applicable — the checks are pure functions of source ASTs and parameters and keep no state
Acceptance:
- .kogen/intents/credo-checks-honour-their-documented-exceptions/acceptance.feature
- features/steps/credo-checks-honour-their-documented-exceptions__steps.js
- features/steps/credo-checks-honour-their-documented-exceptions__driver/check.exs

Fix five faults in KogenCredo checks and repair three tests that currently pass without checking what their names promise:

1. `KogenCredo.TestModuleInfo` (used by `GlobalStateInAsync`, `NoGlobalTeardown`, `SerialReason` and `SharedResourceGroup`): resolve a nested `defmodule` whose name starts with `__MODULE__` under the enclosing module's full name, as `KogenCredo.CoreSupport.Modules` does (for example `defmodule __MODULE__.Helper` inside `ShopTest` becomes `ShopTest.Helper`). Skip any module whose name cannot be statically known (such as `defmodule unquote(name).Helper`, alongside `unquote(name)`) together with its body without raising `Protocol.UndefinedError`, while still reading the rest of the file.
2. `SerialReason`: `allowed_modules` accepts both module atoms (such as `Shop.CartTest`) and dotted module-name strings (such as `"Shop.CartTest"`).
3. `UnescapedLikeInput`: only the pattern of `String.replace` (its second argument, after pipe expansion) decides whether `%` is escaped. It counts as escaping when it is a string naming `%`, a list containing a string naming `%`, or a regular expression (`~r` / `~R`) naming `%` outside a negated character class (so `String.replace(term, ~r/([%_])/, "\\\\\\1")` counts, `~r/[a-z]/` and `~r/[^a-z%]/` do not, and `String.replace(term, "*", "%")` where `%` is only in the replacement does not).
4. `GlobalNameInventory`: for a `:via` process name in `GenServer.start_link` or other starters, never report the registry module as the name. When the third element (the term) consists only of literals (modules, atoms, strings, numbers and tuples of them), report one finding whose name is that term as written in the source (for example `{Shop.Registry, "worker"}`). When the term contains a variable or call (for example `{Shop.Registry, id}`), report nothing. Plain `name: :worker` continues to report one finding.
5. `DomainReach`: for a grouped alias such as `alias Shop.Billing.{Invoice, Payment}`, report only the member modules (`Shop.Billing.Invoice`, `Shop.Billing.Payment`) and not their common prefix (`Shop.Billing`), so allowing both members in `shared` yields no finding.
6. Repair three tests while keeping their exact names:
   - `structure_review_test.exs`, `"same-named helpers of different modules in one file are not merged"`: expect six findings from its three files, on lines 2 and 6 of each.
   - `structure_review_test.exs`, `"multi-alias members and struct references are reported at their lines"`: compare all computed lines directly against `[2, 2, 4]`.
   - `forbidden_call_test.exs`, `"Process.sleep(:infinity) with other arity shapes is not special-cased away"`: use a module with `async: true`; `Process.sleep(:infinity)`, its piped form and `&Process.sleep/1` give one finding each, and `Process.send_after(self(), :x, 5)` gives none.
7. Update both `@moduledoc` and `explanations:` (from which `Credo.Check` builds the published module documentation returned by `Code.fetch_docs/1`) of `SerialReason`, `UnescapedLikeInput` (replacing the imprecise "mentions `%`" wording), `GlobalNameInventory` (replacing the imprecise "`{:via, ..}` with literals" wording) and `DomainReach`, plus the `Module names` section of `README.md` (module parameters) and the `Unreleased` section of `CHANGELOG.md`. Make no release, make no version change, and add no comment that silences a rule.

## Decisions
- KogenCredo.TestModuleInfo resolves a nested defmodule whose alias starts with __MODULE__ against its enclosing module's full name when known, and skips any defmodule whose name cannot be resolved statically together with its body while still reading sibling modules, matching KogenCredo.CoreSupport.Modules (decision: D1, round 1) (evidence: lib/kogen_credo/test_module_info.ex; lib/kogen_credo/core_support/modules.ex) (source: request)
- SerialReason normalizes allowed_modules entries by stripping any leading Elixir. prefix after converting to string so both module atoms and dotted module-name strings match TestModuleInfo module names (decision: D2, round 1) (evidence: lib/kogen_credo/check/warning/serial_reason.ex; lib/kogen_credo/test_module_info.ex; lib/kogen_credo/core_support/settings.ex) (source: request)
- UnescapedLikeInput inspects only the second argument (the pattern) of String.replace after pipe expansion and treats it as escaping percent when it is a string containing percent, a list containing a string with percent, or a ~r/~R regular expression naming percent outside a negated character class (decision: D3, round 1) (evidence: lib/kogen_credo/check/warning/unescaped_like_input.ex) (source: request)
- GlobalNameInventory inspects the third element of a {:via, registry, term} tuple instead of the registry module, reporting Macro.to_string(term) when term consists solely of literal modules, atoms, strings, numbers and tuples of them, and reporting nothing otherwise (decision: D4, round 1) (evidence: lib/kogen_credo/check/warning/global_name_inventory.ex) (source: request)
- DomainReach skips the base prefix alias and bare member aliases of a grouped alias during reference collection so only the expanded member modules are classified as references (decision: D5, round 1) (evidence: lib/kogen_credo/check/warning/domain_reach.ex; lib/kogen_credo/core_support/scope.ex) (source: request)
- make ci is decided by the configured checks format, compile, test, credo and docs in .kogen/project.yaml, which run the same five commands as Makefile, so no acceptance scenario runs make ci again (decision: D6, round 1) (evidence: Makefile; .kogen/project.yaml) (source: request)
- In SerialReason, UnescapedLikeInput, GlobalNameInventory and DomainReach, the updated rules stand in both @moduledoc and explanations: (because Credo builds the compiled module documentation returned by Code.fetch_docs/1 from explanations:), alongside the Module names section of README.md and the Unreleased section of CHANGELOG.md, with no version change in mix.exs and no rule-silencing comments (decision: D8, round 1) (evidence: lib/kogen_credo/check/warning/serial_reason.ex; lib/kogen_credo/check/warning/unescaped_like_input.ex; lib/kogen_credo/check/warning/global_name_inventory.ex; lib/kogen_credo/check/warning/domain_reach.ex; .kogen/intents/credo-reads-tests-built-on-project-templates/intent.md; README.md; CHANGELOG.md; mix.exs) (revises: D7 because Credo.Check overwrites @moduledoc with documentation built from explanations:, so updating only @moduledoc leaves the compiled module documentation returned by Code.fetch_docs/1 unchanged) (source: request)

## Source comparison
- Need 1 and Acceptance 1 (`KogenCredo.TestModuleInfo` nested `__MODULE__` and `defmodule unquote(name).Helper`, `use ExUnit.Case, async: false`): addressed in prose and Scenario 1
- Need 2 and Acceptance 2 (`SerialReason` `allowed_modules` modules and strings): addressed in prose and Scenario 2
- Need 3 and Acceptance 3 (`UnescapedLikeInput` `ilike` and `String.replace` pattern with `~r/([%_])/`, list, `~r/[a-z]/`, `~r/[^a-z%]/`, `"*"` -> `"%"`): addressed in prose and Scenario 3
- Need 4 and Acceptance 4 (`GlobalNameInventory` `GenServer.start_link` `:via` literal vs dynamic and `name: :worker`): addressed in prose and Scenario 4
- Need 5 and Acceptance 5 (`DomainReach` `alias Shop.Billing.{Invoice, Payment}` and `shared`): addressed in prose and Scenario 5
- Need 6 and Acceptance 6 (`structure_review_test.exs` and `forbidden_call_test.exs` with `async: true`, `Process.sleep(:infinity)`, `&Process.sleep/1`, `Process.send_after(self(), :x, 5)`): addressed in prose and Scenario 6
- Need 7 (module docs, `README.md` `Module names`, `CHANGELOG.md` `Unreleased`, no version change, no silencing comment): compiled module docs and `README.md` addressed in Scenario 7, removed imprecise `@moduledoc` phrases in One-time proofs, and `CHANGELOG.md`, version and comments checked by Review
- Acceptance 7 (`make ci`): addressed by the configured checks `format`, `compile`, `test`, `credo` and `docs` in `.kogen/project.yaml`

## Tests
- Nested `__MODULE__` modules resolve under the enclosing module name and unresolvable module names are skipped with their body: add regression tests to `test/kogen_credo/check/warning/serial_reason_test.exs` and `test/kogen_credo/check/warning/async_scope_test.exs` (regression)
- `SerialReason` `allowed_modules` accepts modules and strings: add module-atom exemption case to `test/kogen_credo/check/warning/serial_reason_test.exs` (unit)
- `UnescapedLikeInput` checks only the second argument of `String.replace` across strings, string lists and regexes while ignoring negated character classes: add cases to `test/kogen_credo/check/warning/unescaped_like_input_test.exs` (unit)
- `GlobalNameInventory` reports literal `:via` terms without the registry module and skips dynamic `:via` terms: add cases to `test/kogen_credo/check/warning/global_name_inventory_test.exs` (unit)
- `DomainReach` reports grouped alias members without their common prefix: add grouped-alias and `shared` cases to `test/kogen_credo/check/warning/domain_reach_test.exs` (unit)
- The three repaired tests fail when their checks are broken: update the two tests in `test/kogen_credo/check/core_review/structure_review_test.exs` and the test in `test/kogen_credo/check/warning/forbidden_call_test.exs` (regression)
- Updated module docs and `README.md` reflect the rules: documentation scenario in `acceptance.feature` (scenario)
- `make ci` passes: configured checks `format`, `compile`, `test`, `credo` and `docs` (existing)

## Proof size
The JavaScript acceptance runner cannot call Elixir checks directly, so one small driver (`check.exs`) runs the five affected checks through Credo's check runner and reads their compiled module documentation via `Code.fetch_docs/1`. Scenario 6 runs the three repaired ExUnit tests in a temporary copy of the repository before and after breaking each check. Because each implementation in `controls.json` holds at most eight files, `acceptance.feature` checks the four checks' module documentation and `README.md` (eight files with the five library files and two test files), leaving `CHANGELOG.md` (`Unreleased`), the unchanged version and the no-silencing-comment rule to Review.

## One-time proofs
- UnescapedLikeInput source moduledoc no longer says mentions percent: `! grep -F 'that mentions \`%\`' lib/kogen_credo/check/warning/unescaped_like_input.ex`
- GlobalNameInventory source moduledoc no longer groups global and via with literals: `! grep -F '{:global, ..}\`/\`{:via, ..}' lib/kogen_credo/check/warning/global_name_inventory.ex`

## Feasibility
- none
