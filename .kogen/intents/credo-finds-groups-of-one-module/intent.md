# Report test groups that only one module names

Slug: credo-finds-groups-of-one-module
Model: not applicable — the check is a pure function of the source files and its one parameter and keeps no state
Acceptance:
- .kogen/intents/credo-finds-groups-of-one-module/acceptance.feature
- features/steps/credo-finds-groups-of-one-module__steps.js
- features/steps/credo-finds-groups-of-one-module__driver/check.exs

ExUnit runs modules with the same `group:` one after another. A group that only one module names protects nothing, because every module outside it still runs beside it. It only costs: ExUnit starts grouped modules after all ungrouped ones, so such a module starts late and can end the run alone.

Add the check `KogenCredo.Check.Warning.SingletonTestGroup`, category warning, in `lib/kogen_credo/check/warning/singleton_test_group.ex`. It declares `run_on_all` as `SharedResourceGroup` does, so that a run which skips unchanged files still gives it all of them. Its parameter `included_files` defaults to `["test/**/*_test.exs"]`; a file outside it neither reports nor counts.

It reads the `group:` option of every `use` line, with `ExUnit.Case` or any case template, unless the line has the literal `async: false` or no `async:` at all. A literal atom, a module attribute holding a literal atom, and `__MODULE__` (the module's own name) are known groups.

It reports a known group that exactly one module in the whole run names, on that module's `use` line, when the line has the literal `async: true`. A line with any other `async:` value counts as a member and is not reported. A module whose `use` line has `parameterize:` is not reported: its group orders its own parameter sets. The message names the group, says that no other module shares it so it orders nothing, and says to delete the `group:` option, and first to remove the shared state if another check asked for the group.

It never guesses. A group with any other value is reported on its `use` line, saying to write a literal atom, and while one such group exists no group is reported as having one module.

The documentation of the check states a known interaction: `GlobalStateInAsync` accepts a module that writes node-wide state once it has any group, also a group of its own. Such a group does not protect the state. The repair is to remove the write (pass the value, use a name unique to the test) or to put every module that touches the state into one group. A function that already runs in a VM of its own belongs in `probe_calls`; a VM is not added to satisfy a check. It also states that the check sees only the files Credo gives it, so a run over part of the test folder can report a group whose other modules were left out, and that modules generated in a loop from one `use` line count once.

Also in scope:

- `docs/checks.md`: a row for the check, in the catalog's alphabetical order, with its behavior (naming `group:`) and the default parameters `[included_files: ["test/**/*_test.exs"]]`; the sentence "These 36 checks are explicitly enabled" becomes 37;
- `.credo.example.exs`: the entry `{KogenCredo.Check.Warning.SingletonTestGroup, []}`, and the same text in the copy in `docs/configuration.md`;
- `CHANGELOG.md`: a line under Unreleased that names `SingletonTestGroup`;
- `test/kogen_credo/check/warning/singleton_test_group_test.exs`: the check's own tests, which give it source files for each rule above and check `run_on_all?`.

The repository's own `.credo.exs` stays unchanged. No release and no version change. No existing check changes what it reports. A project enables the check to use it.

## Decisions
- It never guesses. A group with any other value (a variable, a call, interpolation) is reported on its use line, saying to write a literal atom, and while one such group exists no group is reported as having one module. So it cannot silently switch the check off. This holds for every line that is read, also one with parameterize: or with another async: value (decision: D1, round 1) (assumption: the request's exemptions for parameterize: and other async: values are read as exemptions from the one-module finding only) (source: request)
- It reads the group: option of every use line, with ExUnit.Case or any case template, unless the line has the literal async: false or no async: at all. Every use line with a literal keyword list is read whatever module it names, and the check has the one parameter included_files (decision: D2, round 1) (evidence: lib/kogen_credo/check/warning/shared_resource_group.ex) (assumption: a use line that has both a group: and an async: option is taken to use a case template) (source: request)
- A module alias is a literal atom and is compared after alias expansion, also when it starts with __MODULE__; a module attribute counts with the value set in the same module before the use line, and one that is not set there or holds anything but a literal atom is any other value; group: nil names no group; in a module whose name cannot be read, __MODULE__ is a group of that one module and the message calls it __MODULE__ (decision: D3, round 1) (evidence: lib/kogen_credo/safety_support.ex; lib/kogen_credo/test_module_info.ex) (assumption: the request does not speak of aliases, nil or modules with generated names) (source: request)
- It reports a known group that exactly one module in the whole run names, on that module's use line, when the line has the literal async: true. Members are counted by defmodule in the source text, not by file and not by generated name, so modules generated in a loop from one use line count once and a nested module is a module of its own (decision: D4, round 1) (evidence: lib/kogen_credo/test_module_info.ex) (source: request)
- The check reads the use lines itself and not through KogenCredo.TestModuleInfo, which skips modules with generated names and templates whose name does not end in Case; that module stays unchanged, and no existing check changes what it reports (decision: D5, round 1) (evidence: lib/kogen_credo/test_module_info.ex; lib/kogen_credo/core_support/scope.ex) (source: request)
- The check declares run_on_all as SharedResourceGroup does, so that a run which skips unchanged files still gives it all of them. It has category warning and base priority low and matches file names against included_files as that check does (decision: D6, round 1) (evidence: lib/kogen_credo/check/warning/shared_resource_group.ex; lib/kogen_credo/safety_support.ex) (source: request)
- The one-module message names the group as inspect writes the atom and contains the words no other, orders nothing, delete, group:, another check, shared state and first; the message for any other value contains the words literal atom (decision: D7, round 1) (assumption: the request gives the content of the messages, not their exact wording) (source: request)
- The check explanation holds the known interaction and the limits, with the words group of its own, unique to the test, every module that touches, VM of its own, part of the test folder and loop and the names GlobalStateInAsync, probe_calls and included_files, because Credo builds the published module documentation from the explanations; a VM is not added to satisfy a check (decision: D8, round 1) (evidence: lib/kogen_credo/check/warning/table_lock_in_async.ex; mix.exs) (source: request)
- The count of checks in docs/checks.md rises from 36 to 37; earlier scenarios that name the old count describe their own time and stay unchanged (decision: D9, round 1) (evidence: docs/checks.md) (source: request)
- docs/configuration.md holds the whole text of .credo.example.exs, so both get the same entry (decision: D10, round 1) (evidence: docs/configuration.md; .credo.example.exs) (source: request)
- The repository's own .credo.exs stays unchanged. No release and no version change. A project that turns the check on repairs its existing findings, or lists them for repair, in a request of its own. It never silences them (decision: D11, round 1) (evidence: .kogen/project.yaml; mix.exs) (source: request)
- Acceptance item 11 is decided by the configured checks format, compile, test, credo and docs, which run the same five commands, so no scenario runs them again (decision: D12, round 1) (evidence: .kogen/project.yaml) (source: request)

## Source comparison
- Problem and Need: stated above and in D1 to D8; the request's examples are inputs of acceptance.feature
- Acceptance items 1 to 9: scenarios of acceptance.feature, which give source files to the check through Credo's check runner; the Build repeats them in the check's own test file
- Acceptance item 10: the documentation scenario of acceptance.feature
- Acceptance item 11: the configured checks (D12)
- Known interaction and the two stated limits: the check's documentation (D8)
- Unchanged `.credo.exs`, version and existing checks, and how a project handles findings: D5 and D11
- The counts of groups in two other projects: background only

## Tests
- A group that exactly one module names is reported on its use line with the stated message: add test/kogen_credo/check/warning/singleton_test_group_test.exs (unit)
- A second module in the same or another file, a module attribute, an alias or __MODULE__ makes a member: add to singleton_test_group_test.exs (unit)
- Lines with async: false or no async: are not read, other async: values count and are not reported, and parameterize: lines are not reported: add to singleton_test_group_test.exs (unit)
- Any other group value is reported and stops the one-module findings: add to singleton_test_group_test.exs (unit)
- Modules generated in a loop from one use line count once: add to singleton_test_group_test.exs (unit)
- A file outside included_files neither reports nor counts: add to singleton_test_group_test.exs (unit)
- The check answers true to run_on_all? and has category warning: add to singleton_test_group_test.exs (unit)
- A real Credo run of a project that enables the check reports the group: the Credo run scenario of acceptance.feature (scenario)
- The documentation, example configuration and changelog list the check: the documentation scenario of acceptance.feature (scenario)
- Existing checks keep their results: the existing check tests, unchanged (existing)
- The repository passes its own gate: the configured checks format, compile, test, credo and docs (existing)
- none: no scenario for growth with the record count, because the check queries no data store and calls no external service; it reads each source file Credo passes in once

## Proof size
The JavaScript acceptance runner cannot call an Elixir check, and the drivers of the earlier Intents run other checks on one file at a time, while this check compares several files. One small driver, check.exs, passes the files of a run to this check through Credo's own check runner and prints the findings; the steps hold the comparison, and controls.json shows that they reject wrong implementations.

## Feasibility
- none
