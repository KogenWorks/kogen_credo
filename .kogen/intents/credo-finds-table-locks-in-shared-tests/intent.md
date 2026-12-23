# Report table locks in async database tests

Slug: credo-finds-table-locks-in-shared-tests
Model: not applicable — the check is a pure function of one source file and its parameters and keeps no state
Acceptance:
- .kogen/intents/credo-finds-table-locks-in-shared-tests/acceptance.feature
- features/steps/credo-finds-table-locks-in-shared-tests__steps.js
- features/steps/credo-finds-table-locks-in-shared-tests__driver/check.exs

Database tests that run at the same time share one PostgreSQL database, each inside a transaction that is undone at its end. A test that creates a trigger or changes a table keeps a lock on that table until its transaction ends. Other tests that write to the table wait, or PostgreSQL stops one of them with error 40P01, a deadlock. No check finds this today.

Add the check `KogenCredo.Check.Warning.TableLockInAsync`, category warning.

It reads test modules that use a case template whose last name part is in the parameter `case_templates` (default DataCase, ConnCase, LiveCase, FeatureCase) with the literal option `async: true`. In their tests, setup blocks and functions it reports a call of `query` or `query!` that names a module ending in Repo as receiver or argument, when the literal statement starts with one of these, in any letter case: CREATE TRIGGER, CREATE OR REPLACE TRIGGER, CREATE CONSTRAINT TRIGGER, DROP TRIGGER, ALTER TABLE, DROP TABLE, CREATE INDEX, CREATE UNIQUE INDEX, DROP INDEX, TRUNCATE, LOCK TABLE. CREATE INDEX CONCURRENTLY and CREATE FUNCTION are not reported. A statement with an interpolated table name counts as literal text around the gap. The finding is on the line of the call.

It does not report:

1. a module, describe block or test that carries a tag from the parameter `isolated_tags` (default empty list), as an atom or as a key;
2. a statement inside a call of a function named in the parameter `wrappers` (default empty list), local or remote;
3. a function of the module whose name is passed as an atom to a call named in the parameter `probe_calls` (default empty list, entries like `MyApp.ConnectionProbe.run!`), because that call runs it in a database of its own;
4. modules with `async: false` or without the option.

The message names the statement's first words, says that the lock lasts until the test's transaction ends and blocks other tests that write to the table, and offers the ways out: a schema or database of its own for the test, or a serial module with its reason.

The check's documentation states the limits: statements built in variables or in helper modules are not followed, and a wrapper is trusted. A trigger created inside a wrapper still blocks other writers for as long as the wrapper runs; that is a known miss.

Also in scope:

- `docs/checks.md`: a row for the check, the sentence "These 35 checks are explicitly enabled" becomes 36, and the sections on case templates and probe calls say what these two parameters mean in this check;
- `.credo.example.exs`: an entry for the check, and the same text in the copy in `docs/configuration.md`;
- `CHANGELOG.md`: a line under Unreleased. The 0.1.0 entry keeps its number 35.

The repository's own `.credo.exs`, which lists none of the package's checks, stays unchanged. No release and no version change.

## Decisions
- `case_templates` is a list of strings, each compared with the last name part of the used template after alias expansion (decision: D1, round 1) (evidence: lib/kogen_credo/safety_support.ex; docs/checks.md) (assumption: strings are the form of the entries, as for the parameter repo_names of other checks) (source: request)
- A module ends in Repo when its last name part after alias expansion ends in Repo, and a call written with a pipe or as an imported local call counts like any other (decision: D2, round 1) (evidence: lib/kogen_credo/safety_support.ex; lib/kogen_credo/query_support.ex) (assumption: Shop.ReadRepo counts as a module ending in Repo) (source: request)
- A literal statement is a string, a heredoc or an s sigil written in the call itself, and a module attribute counts as a variable and is not followed (decision: D3, round 1) (evidence: lib/kogen_credo/core_support/ast.ex) (assumption: the request does not speak of sigils and module attributes) (source: request)
- A tag set with `@tag` covers the next test of the same block only, `@describetag` its describe block and `@moduletag` its module, and a key counts whatever its value is (decision: D5, round 1) (assumption: blocks named test, feature and property are tests) (source: request)
- The rule for functions passed to a probe call is the one `KogenCredo.TestModuleInfo` already has, so the check calls that code instead of copying it, and the two checks that use it today keep their results (decision: D6, round 1) (evidence: lib/kogen_credo/test_module_info.ex; lib/kogen_credo/check/warning/global_state_in_async.ex) (source: request)
- A nested module is read as a module of its own, so its calls are not charged to the module around it (decision: D7, round 1) (evidence: lib/kogen_credo/test_module_info.ex) (source: request)
- The check has the four parameters of the request and no other: it reads every file Credo gives it, and a `group:` option does not silence it (decision: D8, round 1) (assumption: modules of different groups still run at the same time) (source: request)
- The limits stand in the check explanation, because Credo builds the published module documentation from the explanations (decision: D9, round 1) (evidence: .kogen/intents/credo-reads-tests-built-on-project-templates/intent.md) (source: request)
- `docs/configuration.md` holds the whole text of `.credo.example.exs`, so Build adds the same entry to both files and changes nothing else in them (decision: D10, round 1) (evidence: docs/configuration.md; .credo.example.exs) (assumption: the repository has no command that writes this copy) (source: request)
- The last acceptance item is decided by the configured checks format, compile, test and credo, which run the same four commands, so no scenario runs them again (decision: D11, round 1) (evidence: .kogen/project.yaml) (source: request)
- Every literal statement that starts with CREATE UNIQUE INDEX or DROP INDEX is reported, whatever follows these words, and of the statements that create an index only CREATE INDEX CONCURRENTLY is not reported (decision: D12, round 1) (evidence: lib/kogen_credo/core_support/ast.ex) (revises: D4 because the request lists CREATE UNIQUE INDEX without an exception) (source: request)

## Source comparison
- Need and acceptance items 1 to 6: addressed in acceptance.feature with the request's own inputs
- Acceptance item 7: addressed by the configured checks in .kogen/project.yaml
- Documentation, example configuration and changelog: addressed by the documentation scenario of acceptance.feature
- Unchanged `.credo.exs`, version and 0.1.0 changelog entry: stated above as boundaries
- Measurements on other repositories: background only

## Tests
- Each listed statement in any letter case is reported on the line of its call, and other statements are not: add test/kogen_credo/check/warning/table_lock_in_async_test.exs (unit)
- A repo as receiver, argument, alias, pipe start or in an imported call is recognised, and another module is not: add to table_lock_in_async_test.exs (unit)
- Only modules with a listed template and the literal option are read: add to table_lock_in_async_test.exs (unit)
- A tag from `isolated_tags` covers its module, describe block or test and nothing else: add to table_lock_in_async_test.exs (unit)
- A statement inside a wrapper call is not reported, and one after it is: add to table_lock_in_async_test.exs (unit)
- A function passed to a probe call is not reported, and another function is: add to table_lock_in_async_test.exs (unit)
- The message names the statement, the lock and the ways out: add to table_lock_in_async_test.exs (unit)
- The checks that share the probe call code keep their results: global_state_in_async_test.exs and shared_resource_group_test.exs, unchanged (existing)
- The documentation, example configuration and changelog list the check: the documentation scenario of acceptance.feature (scenario)
- The repository passes its own gate: the configured checks format, compile, test and credo (existing)

## Proof size
The JavaScript acceptance runner cannot call an Elixir check, and the drivers of the earlier Intents run other checks with other parameters. One small driver, check.exs, therefore passes source text to this check through Credo's own check runner and prints the findings and the published documentation. The steps hold the comparison, and controls.json shows that they reject wrong implementations.

## Feasibility
- none
