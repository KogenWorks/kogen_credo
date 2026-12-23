# Report undeclared repository reads in tests

Slug: credo-finds-undeclared-test-inputs
Model: not applicable — the check is a pure function of one source file and its parameters and keeps no state
Acceptance:
- .kogen/intents/credo-finds-undeclared-test-inputs/acceptance.feature
- features/steps/credo-finds-undeclared-test-inputs__steps.js
- features/steps/credo-finds-undeclared-test-inputs__driver/check.exs

`mix test --stale` decides from compiled references which test files to run. A test that reads a repository file, such as a manifest, is not rerun when only that file changes, unless its module declares the file with `@external_resource`, which Mix reads for test modules too. Add the check `KogenCredo.Check.Warning.UndeclaredTestInput`, category warning, over files ending in `_test.exs`.

Reads. A read is a call of `File.read`, `File.read!`, `File.stream!`, `File.open`, `File.open!`, `File.cp`, `File.cp!`, `File.cp_r`, `File.cp_r!`, `Code.require_file`, `Code.eval_file` or `Code.compile_file`, also piped. The path is the source argument, the first one. `File.open` and `File.stream!` with a literal `:write` or `:append` mode are not reads.

Known paths. The path is known when it is a string literal, a module attribute holding a known value, a variable bound once in the same function to a known value, or `Path.join` or `Path.expand` of known values and `__DIR__`. The check resolves it to a path from the project root: a plain relative path counts from the root, a path built on `__DIR__` from the test file's folder, and the second argument of `Code.require_file` and `Code.compile_file` is the folder the first counts from.

Findings. The check reports a known path that lies under one of the parameter `input_paths` (default `lib`, `priv`, `docs`, `scripts`, `config`, `README.md`; an entry is a folder or one file) unless the same module declares exactly that file. A declaration is an `@external_resource` attribute whose value is known in the same way; the check compares the two resolved paths, so the two may be written differently. `mix.exs` is left out of the default because `mix test --stale` already reruns everything when it changes. The finding is on the line of the read, and its message names the file and the line to add.

Stated limits, which the check's documentation states too: a path handed in by a caller or taken from data, such as `Application.app_dir`, is missed; folder listings (`File.ls`, `Path.wildcard`) are not read, because one attribute cannot name a set of files; reads in support modules and by programs the test starts are not seen.

A project turns the check on and adds its own input folders to `input_paths`. A project that turns the check on repairs its existing findings, or lists them for repair, in a request of its own. It never silences them.

Also in scope:

- `docs/checks.md`: a row for the check with its default `input_paths`, and the count of checks rises by one, from 37 to 38;
- `.credo.example.exs`: the entry `{KogenCredo.Check.Warning.UndeclaredTestInput, []}`, and the same text in the copy in `docs/configuration.md`;
- `CHANGELOG.md`: a line under Unreleased that names the check.

The repository's own `.credo.exs` stays unchanged. No release and no version change.

## Decisions
- Never reported: a path with a part that is not known (a parameter, a call, interpolation), and a path outside input_paths, such as a temporary folder (source: request)
- No existing check changes what it reports (source: request)
- Earlier scenarios that name the old count of checks describe their own time and stay as they are (source: request)
- A resolved path lies under an entry of `input_paths` when it equals the entry or starts with the entry and a slash, counted from the folder Credo runs in, so a folder of the same name deeper in the tree does not count and `KogenCredo.CoreSupport.Paths.in_paths?/2` is not used (decision: D1, round 1) (evidence: lib/kogen_credo/core_support/paths.ex) (assumption: in an umbrella checked from its root, a path built on __DIR__ inside an app is reported only when its folder is listed in input_paths) (source: request)
- The second argument of `Code.eval_file` is the folder its first argument counts from, as for `Code.require_file` and `Code.compile_file` (decision: D2, round 1) (assumption: the request names only the other two calls, and Elixir gives this argument the same meaning) (source: request)
- A read outside every module, such as a `Code.require_file` at the top of a test file, is reported, and the declaration of a module does not cover it (decision: D3, round 1) (assumption: such a read is repaired by moving it into the module that declares the file) (source: request)
- The line to add in the message is `@external_resource` followed by the resolved path from the project root as a plain string (decision: D4, round 1) (assumption: the request asks for the line but does not fix how the path is written in it) (source: request)
- A call counts when its module resolves through the aliases of the file to `File` or `Code`, and `Path` is resolved the same way (decision: D5, round 1) (evidence: lib/kogen_credo/core_support/aliases.ex; lib/kogen_credo/check/warning/test_fs_hygiene.ex) (source: request)
- For a variable, each `def` clause, `test`, `setup` and `setup_all` is a function of its own, and a name that is also bound by a parameter or pattern, or bound a second time, is not known (decision: D6, round 1) (assumption: the request says bound once in the same function and does not say what a test block is) (source: request)
- The check has the parameter `input_paths` and no other, has base priority low like the other warning checks, and states its limits in its explanation, from which Credo builds the published documentation (decision: D7, round 1) (evidence: lib/kogen_credo/check/warning/table_lock_in_async.ex) (source: request)
- `docs/configuration.md` holds the whole text of `.credo.example.exs`, so Build adds the same entry to both files (decision: D8, round 1) (evidence: docs/configuration.md; .credo.example.exs) (source: request)
- The last acceptance item is decided by the configured checks format, compile, test, credo and docs, which run the same five commands, so no scenario runs them again (decision: D9, round 1) (evidence: .kogen/project.yaml) (source: request)

## Source comparison
- Need, reads, known paths, resolution, parameter and message: stated above and decided by acceptance.feature
- Acceptance items 1 to 9: scenarios of acceptance.feature with the request's own inputs, and the same cases in the check's own test file
- Acceptance item 10: the documentation scenario of acceptance.feature
- Acceptance item 11: the configured checks in .kogen/project.yaml
- Stated limits and what a project configures: stated above
- Unchanged `.credo.exs`, version and other checks: stated above as boundaries
- Counts of places in other projects: background only

## Tests
- A read of an undeclared file under an input path is reported on its line with the file and the line to add: add test/kogen_credo/check/warning/undeclared_test_input_test.exs with the examples of the request (unit)
- Each listed call, also piped or through a variable or attribute, is a read, and a write is not: add to undeclared_test_input_test.exs (unit)
- A path with an unknown part, a path outside input_paths and a file not ending in _test.exs are not reported: add to undeclared_test_input_test.exs (unit)
- Paths are resolved from the root, from __DIR__ and from the folder argument of a Code call: add to undeclared_test_input_test.exs (unit)
- Only a declaration of the same resolved file in the same module covers a read: add to undeclared_test_input_test.exs (unit)
- A read outside every module is reported: add to undeclared_test_input_test.exs (unit)
- The documentation, example configuration and changelog list the check: the documentation scenario of acceptance.feature (scenario)
- The repository passes its own gate: the configured checks format, compile, test, credo and docs (existing)

## Proof size
The JavaScript acceptance runner cannot call an Elixir check, and the drivers of the earlier Intents run other checks. One small driver, check.exs, passes source text to this check through Credo's own check runner and prints the findings and the published documentation. The steps hold the comparison, and controls.json shows that they reject wrong implementations.

## Feasibility
- none
