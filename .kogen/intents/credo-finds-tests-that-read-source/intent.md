# Report test reads of source and prose files

Slug: credo-finds-tests-that-read-source
Model: not applicable — the check is a pure function of one source file and its parameters and keeps no state
Acceptance:
- .kogen/intents/credo-finds-tests-that-read-source/acceptance.feature
- features/steps/credo-finds-tests-that-read-source__steps.js
- features/steps/credo-finds-tests-that-read-source__driver/check.exs

A test that asserts words of a source file, a migration or a document tests no behaviour. It fails when someone rewrites a sentence and passes when the product is broken. Add the check `KogenCredo.Check.Warning.TestReadsSource`, category warning, over files ending in `_test.exs`.

Reads and known paths. The check reports a call of `File.read`, `File.read!` or `File.stream!`, also piped, whose path is known from the source and is source or prose: it lies under one of the parameter `source_paths` (default `["lib", "docs", "priv/repo/migrations"]`), or it ends in `.md` and lies under neither `priv` nor `test`. Never reported: a file ending in `.json`, a file under `test` (which holds fixtures), and a path with any other unknown part (so files a test generates in a temporary folder are not touched). A path is known when it is a string literal, a module attribute holding a known value, a variable bound once in the same function to a known value, `Path.join` or `Path.expand` of known values and `__DIR__`, or the first element taken with `hd` or `List.first` from `Path.wildcard` of a literal pattern.

Allowed whole-text comparison. One use is allowed: the whole text is compared with what something else produced, for example a served document. That is, the read is itself one side of `==`, `===`, `!=` or `!==`, or is bound to a variable used only as such a side, and the other side is not text written in the test (a literal, or an attribute holding one).

Message and limits. The finding is on the line of the read. The message says that a test must assert what the product does, not the words of a file, and that a one-time proof about a change belongs to that change, not to the suite. Stated limits, which the check's documentation states too: a path handed in by a caller or taken from data is missed, as are reads in support modules. What a project configures: enable it; change `source_paths` if its sources lie elsewhere; a test of a tool whose subject really is source text passes it to the tool as a file in a temporary folder that the test writes. A project that turns the check on repairs its existing findings, or lists them for repair, in a request of its own; it never silences them.

Also in scope:

- `docs/checks.md`: a row for the check with its default `source_paths`, and the count of checks rises by one, from 38 to 39;
- `.credo.example.exs`: the entry `{KogenCredo.Check.Warning.TestReadsSource, []}`, and the same text in the copy in `docs/configuration.md`;
- `CHANGELOG.md`: a line under Unreleased that names the check.

The repository's own `.credo.exs` stays unchanged. No release and no version change. No existing check changes what it reports.

## Decisions
- Never reported: a file ending in .json, a file under test, and a path with any unknown part (source: request)
- No existing check changes what it reports (source: request)
- Earlier scenarios that name the old count of checks describe their own time and stay as they are (source: request)
- A resolved path lies under an entry of source_paths (or under priv or test) when it equals the entry or starts with the entry and a slash, counted from the folder Credo runs in, rather than using KogenCredo.CoreSupport.Paths.in_paths?/2 (decision: D1, round 1) (evidence: lib/kogen_credo/check/warning/undeclared_test_input.ex; lib/kogen_credo/core_support/paths.ex) (assumption: in an umbrella checked from its root, a path built on __DIR__ inside an app is matched against source_paths from the folder Credo runs in) (source: request)
- A call counts when its module resolves through the aliases of the file to File, Path, List or Kernel (decision: D2, round 1) (evidence: lib/kogen_credo/core_support/aliases.ex; lib/kogen_credo/check/warning/undeclared_test_input.ex) (source: request)
- For a variable, each def clause, test, feature, property, setup and setup_all is a function of its own, and a name bound more than once or by a parameter or pattern is not known (decision: D3, round 1) (evidence: lib/kogen_credo/check/warning/undeclared_test_input.ex) (assumption: the request says bound once in the same function and does not enumerate every test block macro) (source: request)
- The check has base priority low, the parameter source_paths with default ["lib", "docs", "priv/repo/migrations"] and no other parameter, and states its limits and configuration guidance in its Credo explanation (decision: D4, round 1) (evidence: lib/kogen_credo/check/warning/undeclared_test_input.ex; docs/checks.md) (source: request)
- docs/checks.md adds a row for TestReadsSource in alphabetical order and updates the check count from 38 to 39, .credo.example.exs and its copy in docs/configuration.md enable the check, and CHANGELOG.md names it under Unreleased (decision: D5, round 1) (evidence: docs/checks.md; .credo.example.exs; docs/configuration.md; CHANGELOG.md) (source: request)
- The last acceptance item is decided by the configured checks format, compile, test, credo and docs in .kogen/project.yaml, so no scenario runs them again (decision: D6, round 1) (evidence: .kogen/project.yaml) (source: request)

## Source comparison
- Need, reads, known paths, exclusions, allowed comparison, parameter, message, limits and configuration guidance: stated above and decided by acceptance.feature
- Acceptance items 1 to 5: scenarios of acceptance.feature with the request's own examples and inputs in test/shop_test.exs, and the same cases in the check's own test file
- Acceptance item 6: the documentation scenario of acceptance.feature
- Acceptance item 7: the configured checks in .kogen/project.yaml
- Unchanged `.credo.exs`, version and other checks: stated above as boundaries
- Problem motivation from other projects: background only

## Tests
- Reported reads of docs, migrations, source files and root markdown through literals, attributes, single-bound variables, Path.join, Path.expand with __DIR__ and hd/List.first of Path.wildcard give findings with the required message: add test/kogen_credo/check/warning/test_reads_source_test.exs with the examples of the request (unit)
- Whole-text comparisons with ==, ===, != and !== against non-test-text expressions, directly or through a single-bound variable used only there, are not reported; comparisons against literals or attributes holding text are reported: add to test_reads_source_test.exs (unit)
- Files ending in .json, files under test, markdown under priv, paths with unknown parts and files not ending in _test.exs are not reported: add to test_reads_source_test.exs (unit)
- Custom source_paths replaces the default folders: add to test_reads_source_test.exs (unit)
- The documentation, example configuration and changelog list the check: the documentation scenario of acceptance.feature (scenario)
- The repository passes its own gate: the configured checks format, compile, test, credo and docs (existing)

## Proof size
The JavaScript acceptance runner cannot call an Elixir check, and the drivers of earlier Intents run other checks. One small driver, check.exs, passes source text to this check through Credo's own check runner and prints the findings and the published documentation. The steps hold the comparison, and controls.json shows that they reject wrong implementations.

## Feasibility
- none
