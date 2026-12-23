# Read tests built on project templates

Slug: credo-reads-tests-built-on-project-templates
Model: not applicable — the checks are pure functions of the source files and their parameters and keep no state
Acceptance:
- .kogen/intents/credo-reads-tests-built-on-project-templates/acceptance.feature
- features/steps/credo-reads-tests-built-on-project-templates__steps.js
- features/steps/credo-reads-tests-built-on-project-templates__driver/check.exs

Most test modules of a Phoenix project use the project's own case template instead of `ExUnit.Case`. The four checks that use `KogenCredo.TestModuleInfo` (`GlobalStateInAsync`, `SharedResourceGroup`, `SerialReason` and `NoGlobalTeardown`) skip such a module unless its template is listed in `case_templates`, and nothing tells the user. After this change, for all four checks:

1. A module that uses an undeclared template is read when the last part of the template's name ends in Case and the use site has a literal `async:` option, true or false. Mode and group come from the options at the use site, as with `:inherit`.
2. An undeclared template without a literal `async:` option, or with another name, stays unread.
3. A template declared in `case_templates` as `:inherit`, `:async` or `:serial` behaves as today. The new value `:ignore` leaves the modules that use the template unread.

`GlobalStateInAsync` and `SharedResourceGroup` also get the parameter `probe_calls`, a list of names such as `Shop.Probe.run!`, empty by default. A function of the test module whose name is passed as an atom to one of these calls is not read, because that call runs it in a VM of its own.

These texts say the new rule, the value `:ignore` and, where the parameter exists, `probe_calls`: the module documentation of `KogenCredo.TestModuleInfo` and of the four checks, `docs/checks.md` (also the default parameters of the two checks), and the Unreleased section of `CHANGELOG.md`. The README paragraph that asks for a `case_templates` map and the comment on `case_templates` in `.credo.example.exs` say the rule for templates and `:ignore`; `docs/configuration.md` stays an exact copy of `.credo.example.exs`. This change makes no release and does not change the version.

These existing tests expect silence that is now wrong. Build changes the named expectation and keeps the rest of each test:

- `global_state_in_async_test.exs`, "case_templates resolve async mode; undeclared templates are quiet": the first half, `MyApp.Case` with `async: true` and no parameter, now gives one finding; the name follows.
- `async_scope_test.exs`, "a template given as a keyword list or atom key is normalised": the second half, with an empty map, now gives one finding.
- `serial_reason_test.exs`, "an undeclared template is not analysed": `MyApp.DataCase` with `async: false` now gives one finding, and without the option it stays quiet; the name follows.
- `shared_resource_group_test.exs`, "kinds param and case_templates": the two modules with `My.Case` and no parameter now give two findings.

Tests with declared templates stay as they are.

## Decisions
- The name of a template is its full name after alias expansion, as it already is for declared templates (decision: D1, round 1) (evidence: lib/kogen_credo/test_module_info.ex; lib/kogen_credo/safety_support.ex) (source: request)
- In a module with several `use` lines, `ExUnit.Case` or a declared template decides before an undeclared one, so that modules read today keep their result, and a template declared `:ignore` leaves the module unread whatever else it uses (decision: D2, round 1) (evidence: lib/kogen_credo/test_module_info.ex) (assumption: the request does not speak of modules with several templates) (source: request)
- A function counts as passed when its name is itself an argument of the call, also through a pipe, and the call is named in full or through an alias; every arity of that name is left out, and a function it calls is still read unless it is passed too (decision: D3, round 1) (evidence: lib/kogen_credo/test_module_info.ex) (assumption: names inside a tuple, list or option of the call do not count) (source: request)
- `KogenCredo.TestModuleInfo` leaves the passed functions out for both checks, so the code exists once; no check of this library has a parameter with this name today (decision: D4, round 1) (evidence: lib/kogen_credo/test_module_info.ex; lib/kogen_credo/check/warning/global_state_in_async.ex; lib/kogen_credo/check/warning/shared_resource_group.ex) (source: request)
- In the four checks the rule stands both in the text at the top of the module and in the parameter explanations, because Credo builds the published module documentation from the explanations (decision: D5, round 1) (evidence: lib/kogen_credo/check/warning/global_state_in_async.ex; .kogen/intents/credo-reports-only-rescues-that-lose-the-error/intent.md) (source: request)
- `make ci` is decided by the configured checks format, compile, test, credo and docs, which run the same five commands, so no scenario runs it again (decision: D6, round 1) (evidence: Makefile; .kogen/project.yaml) (source: request)

## Source comparison
- Need 1 to 5 and acceptance items 1 to 8: addressed in acceptance.feature with the request's own inputs
- Acceptance item 9, `make ci`: addressed by the configured checks in .kogen/project.yaml
- Earlier tests made false: addressed by the list above, which Build updates
- Measurements on other projects: background only

## Tests
- An undeclared template is read only with a name ending in Case and a literal async option, with mode and group from the use site: update the four tests listed above and add the other names and options to global_state_in_async_test.exs and serial_reason_test.exs (unit)
- All four checks follow the rule: add an undeclared template to no_global_teardown_test.exs; the other three have a test above (unit)
- Declared templates behave as today: the other template tests of async_scope_test.exs, serial_reason_test.exs and shared_resource_group_test.exs, unchanged (existing)
- A template declared as ignored leaves its modules unread, also beside another template: add to async_scope_test.exs (unit)
- `ExUnit.Case` or a declared template decides before an undeclared one: add to async_scope_test.exs (unit)
- A function passed to a probe call is not read, and a function that is not passed or is passed to another call is: add to global_state_in_async_test.exs and shared_resource_group_test.exs (unit)
- The documentation says the new rule: the documentation scenario of acceptance.feature (scenario)
- `make ci` passes: the configured checks format, compile, test, credo and docs (existing)

## Proof size
The JavaScript acceptance runner cannot call an Elixir check, and the drivers of the earlier Intents run other checks without these parameters. One small driver, check.exs, therefore passes source text to the four checks through Credo's own check runner and prints the findings and the module documentation. The steps hold the comparison, and controls.json shows that they reject wrong implementations. A control holds at most eight files, so the documentation scenario leaves out the module documentation of `SerialReason` and `NoGlobalTeardown`; the first one-time proof covers their old text and the Review reads the new one.

## One-time proofs
- no check explains `case_templates` without the new value: `! grep -rF 'Map of case template module name => :inherit | :async | :serial.' lib`
- the README no longer says that these checks need a map: `! grep -F 'Checks that infer test state through custom case templates need a' README.md`
- the old comment on `case_templates` is gone: `! grep -F 'Declare custom case_templates on test-state checks; see README.md.' .credo.example.exs docs/configuration.md`

## Feasibility
- none
