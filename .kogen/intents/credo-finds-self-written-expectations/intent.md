# Report assertions on self-written expectations

Slug: credo-finds-self-written-expectations
Model: not applicable — the check is a pure function of one source file and keeps no state
Acceptance:
- .kogen/intents/credo-finds-self-written-expectations/acceptance.feature
- features/steps/credo-finds-self-written-expectations__steps.js
- features/steps/credo-finds-self-written-expectations__driver/check.exs

An assertion whose values all come from text written in the test cannot fail because of the product. Add the check `KogenCredo.Check.Warning.SelfWrittenExpectation`, category warning, over files ending in `_test.exs`. It reads asserts in any function of the file, not only in `test` blocks.

Self-written values. A value is self-written when it is:
- a literal, also a sigil, list, tuple or map of self-written values;
- a module attribute whose value is written that way;
- a lookup into such a value: `exp["a"]`, `Map.get`, `Map.fetch!`, `Map.merge` of self-written values;
- `Jason.decode!` or `JSON.decode!` of a self-written value;
- a variable whose every binding in the same function is one of these, or a call of a function of the same module whose last expression decodes such a value. The decoded argument may come from an `if`, `case` or `cond`: at least one branch is self-written and every other branch is self-written or is read with `System.get_env`, directly or through a variable. An expected value handed in from outside is still not product output.

Reported assertions. The check reports an `assert` or `refute` whose expression consists only of self-written values and operators, with at least one of them coming through a decode. Each side of `and` and `&&` is judged on its own. Everything else is not reported: a match with `=`, any other call, field access on another value, or a variable not shown to be self-written means the check says nothing.

Message and configuration. The finding is on the line of the `assert` or `refute`. The message says that the assertion compares only what the test wrote, and says to assert what the code under test produced or to delete it. What a project configures: enable it. `VacuousTest` stays as it is; literal assertions without a decode remain its findings and are not reported twice. A project that turns the check on repairs its existing findings, or lists them for repair, in a request of its own; it never silences them.

Also in scope:
- `docs/checks.md`: a row for the check in alphabetical order, and the count of checks rises by one, from 39 to 40;
- `.credo.example.exs`: the entry `{KogenCredo.Check.Warning.SelfWrittenExpectation, []}`, and the same text in the copy in `docs/configuration.md`;
- `CHANGELOG.md`: a line under Unreleased that names the check.

The repository's own `.credo.exs` stays unchanged. No release and no version change. No existing check changes what it reports.

## Decisions
- VacuousTest stays as it is; literal assertions without a decode remain its findings and are not reported twice (source: request)
- No existing check changes what it reports, .credo.exs stays unchanged, and no release or version change is made (source: request)
- Earlier scenarios that name the old count of checks describe their own time and stay as they are (source: request)
- A project that turns the check on repairs its existing findings or lists them for repair in a request of its own, and never silences them (source: request)
- The check has base priority low, no configurable parameters (param_defaults: []), and documents its detection rules, decode requirement, and configuration guidance in its Credo explanation (decision: D1, round 1) (evidence: docs/checks.md; lib/kogen_credo/check/warning/test_reads_source.ex; lib/kogen_credo/check/warning/vacuous_test.ex) (source: request)
- Module references for Jason, JSON, Map, Access and System are resolved through the file aliases using KogenCredo.CoreSupport.Aliases, and pipe expressions are expanded with KogenCredo.CoreSupport.Ast.expand_pipes/1 before analysis (decision: D2, round 1) (evidence: lib/kogen_credo/core_support/aliases.ex; lib/kogen_credo/core_support/ast.ex; lib/kogen_credo/check/warning/test_reads_source.ex) (source: request)
- Each def, defp, defmacro, defmacrop, test, feature, property, setup and setup_all body is scoped as its own function for variable bindings; a variable is self-written only when every binding of that name in the same function is self-written (decision: D3, round 1) (evidence: lib/kogen_credo/check/warning/test_reads_source.ex) (assumption: the request says bindings in the same function without enumerating every test macro) (source: request)
- docs/checks.md adds a row for SelfWrittenExpectation in alphabetical order and updates the check count from 39 to 40, .credo.example.exs and its copy in docs/configuration.md enable the check, and CHANGELOG.md names it under Unreleased (decision: D4, round 1) (evidence: docs/checks.md; .credo.example.exs; docs/configuration.md; CHANGELOG.md) (source: request)
- The last acceptance item is decided by the configured checks format, compile, test, credo and docs in .kogen/project.yaml, so no scenario runs them again (decision: D5, round 1) (evidence: .kogen/project.yaml) (source: request)

## Source comparison
- Need, self-written value rules, decode requirement, `and`/`&&` splitting, non-reported forms, message, `VacuousTest` coexistence and configuration guidance: stated above and decided by `acceptance.feature`
- Acceptance items 1 to 6: scenarios of `acceptance.feature` with the request's own examples and inputs in `test/shop_test.exs`, and the same cases in the check's own test file
- Acceptance item 7: the documentation scenario of `acceptance.feature`
- Acceptance item 8: the configured checks in `.kogen/project.yaml`
- Unchanged `.credo.exs`, version and existing checks: stated above as boundaries
- Problem motivation from another Elixir project: background only

## Tests
- Reported assertions on decoded self-written values (including both reported examples, `refute`, `JSON.decode!`, `Map.get`, `Map.fetch!`, `Map.merge`, `exp["a"]`, `and`/`&&` splitting, `if`/`case`/`cond` with `System.get_env` branch, and assertions inside `def`/`defp` functions): add `test/kogen_credo/check/warning/self_written_expectation_test.exs` (unit)
- Not-reported assertions (both not-reported examples, helper decoding a received response or choosing between a received response and an attribute, literal assertions without decode, rebound variable assigned to product call, `=` matches, other calls, field access on another value, and files not ending in `_test.exs`): add to `test/kogen_credo/check/warning/self_written_expectation_test.exs` (unit)
- Documentation, example configuration and changelog entries: the documentation scenario of `acceptance.feature` (scenario)
- Repository formatting, compilation, tests, strict Credo and docs: the configured checks `format`, `compile`, `test`, `credo` and `docs` (existing)

## Proof size
The JavaScript acceptance runner cannot call an Elixir check, and the drivers of earlier Intents run other checks. One small driver, check.exs, passes source text to this check through Credo's own check runner and prints the findings and the published documentation. The steps hold the comparison, and controls.json shows that they reject wrong implementations.

## Feasibility
- none
