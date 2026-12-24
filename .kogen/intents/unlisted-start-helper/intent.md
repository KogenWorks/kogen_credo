# Report unlisted test helpers that start VMs

Slug: unlisted-start-helper
Model: not applicable — the check is a pure function of one source file and its setting and keeps no state
Acceptance:
- .kogen/intents/unlisted-start-helper/acceptance.feature
- features/steps/unlisted-start-helper__steps.js
- features/steps/unlisted-start-helper__driver/check.exs

`TestStartsOsProcess` sees a start in a support helper only when the helper is already listed in its `start_calls` setting, and nothing says that a helper is missing. So with `test/support/probe.ex` holding `def boot!(fun), do: :peer.start(%{})`, forty tests can call `Shop.Probe.boot!/1` and the lint run is clean.

Add the check `KogenCredo.Check.Warning.UnlistedStartHelper`, category warning, priority and parameter handling like `TestStartsOsProcess`.

What is read and reported:
- It reads files under a `test/support` folder, and no others.
- It reports each public function that starts a second Erlang VM, itself or through functions of its module, and whose full name is not in its `start_calls` setting (default empty). Listing one function does not cover another public function that calls it.
- A second Erlang VM start is exactly one of: a call of `:peer.start`, `:peer.start_link`, `:slave.start` or `:slave.start_link`; or a call of `System.cmd`, `Port.open` or `:erlang.open_port` whose program is the whole literal `elixir`, `mix`, `erl` or `iex`, written directly or as `System.find_executable` of that literal (also inside a `:spawn_executable` tuple).
- Calls are resolved from the syntax tree through aliases and imports as in `TestStartsOsProcess`, and count when piped or captured. No pattern is matched against source text.

The finding names the full name of the function and says the repair: add it to `start_calls` of this check and of `TestStartsOsProcess`, or remove the start. `Shop.Probe.boot!` above is reported with an empty list and not reported once `"Shop.Probe.boot!"` is listed.

The documentation of the check names its limits: other programs (database tools, `git`, `sh`), a program held in a variable, a command line given as one string, quoted code, strings, and calls into other modules, listed or not, are not reported.

Also in scope:
- `docs/checks.md`: a row for the check in alphabetical order, and the sentence "These 41 checks are explicitly enabled" becomes "These 42 checks are explicitly enabled".
- `.credo.example.exs`: an entry for the check with `start_calls: []`; `docs/configuration.md` holds the whole example.
- `CHANGELOG.md`: a line under Unreleased that names the check.
- `test/kogen_credo/check/warning/unlisted_start_helper_test.exs`: new tests.
- The same count sentence in the scenarios of the earlier Intents credo-finds-self-written-expectations and tests-that-start-programs becomes 42; only that value changes. Earlier Intents are otherwise history.

Before delivery these must hold:
- `mix test test/kogen_credo/check/warning/unlisted_start_helper_test.exs` passes, with cases for: a reported and a listed `:peer.start` helper; a start reached through a private function; `System.cmd("mix", ...)` and a port on `System.find_executable("elixir")` reported; `System.cmd("git", ...)` and a string holding "mix test" not reported; a file outside `test/support` not reported.
- `grep -F "KogenCredo.Check.Warning.UnlistedStartHelper" .credo.example.exs` succeeds.
- `grep -F "KogenCredo.Check.Warning.UnlistedStartHelper" docs/configuration.md` succeeds.
- `grep -F "These 42 checks are explicitly enabled" docs/checks.md` succeeds.
- The unit tests stay green.

## Decisions
- It reads files under a `test/support` folder, and no others. (source: request)
- Nothing else is reported: other programs (database tools, `git`, `sh`), a program held in a variable, a command line given as one string, quoted code, strings, and calls into other modules, listed or not. The documentation names these limits. (source: request)
- No tag or comment silences it. (source: request)
- Open limit beside the guarantee above: Credo's own disable comments filter the findings of any check after it ran, outside this check (evidence: README.md) (source: request)
- `TestStartsOsProcess` behaves as before. (source: request)
- Under a test/support folder means that the path holds the folder segments test/support at any depth, as KogenCredo.CoreSupport.Paths matches them; every such file is read, also one ending in _test.exs (decision: D1, round 1) (evidence: lib/kogen_credo/core_support/paths.ex) (source: request)
- A public function is a def; starts are traced through def and defp of the same module by name and arity, including default arguments, local captures and remote calls that resolve to the module itself; each defmodule is read on its own and a nested module is named in full; defmacro, defdelegate and dynamic calls such as apply are not reported (decision: D2, round 1) (evidence: lib/kogen_credo/check/warning/test_starts_os_process.ex; lib/kogen_credo/core_support/scope.ex) (assumption: the request does not say whether a macro or a defdelegate to :peer counts as a public function that starts) (source: request)
- There is one finding per full name, on the line of the first def of that name that starts, also with several clauses or arities (decision: D3, round 1) (assumption: the request names full names and says nothing about clauses or arities) (source: request)
- The program is the first argument of System.cmd, and for Port.open and :erlang.open_port the first argument or the path of its :spawn_executable tuple, as a string, sigil or charlist literal without interpolation; a :spawn or :spawn_driver tuple takes a command line as one string and is never reported, also when the string is one word (decision: D4, round 1) (assumption: the request does not say whether a one-word :spawn command such as mix is a program or a command line) (source: request)
- A def in a module whose name is not written literally has no full name and is not reported (decision: D5, round 1) (assumption: the request does not name this case) (source: request)
- The check has category warning, base priority low and the single parameter start_calls, a list of full-name strings with default empty, validated with Settings.strings! so that any other value raises ArgumentError (decision: D6, round 1) (evidence: lib/kogen_credo/check/warning/test_starts_os_process.ex; lib/kogen_credo/core_support/settings.ex) (source: request)
- Build may move code shared with TestStartsOsProcess into a module under lib/kogen_credo/core_support, while TestStartsOsProcess behaves as before and its tests stay unchanged; the repository's own .credo.exs stays unchanged (decision: D7, round 1) (evidence: .credo.exs; lib/kogen_credo/check/warning/test_starts_os_process.ex) (source: request)

## Source comparison
- Problem and Need, what is read, reported, a start, call resolution and the repair: stated above and decided by `acceptance.feature`
- Limits the documentation names: stated above; the documentation scenario of `acceptance.feature`
- Catalog, example configuration, configuration document, changelog and the count of 42: stated above; the documentation scenario
- The named test file and its cases: stated above; run by the configured test check, since the file does not exist before Build; the same cases are scenarios of `acceptance.feature`
- The three grep commands: stated above; the documentation scenario
- Timings of a real project suite in the Problem: background only

## Tests
- A public test/support function that starts a second VM through `:peer` or `:slave`, also aliased, imported, piped and captured, is reported, and not once listed: add `test/kogen_credo/check/warning/unlisted_start_helper_test.exs` (unit)
- Starts reached through functions of the module are reported on each public function, and calls into other modules are not: add to the same test file (unit)
- `System.cmd`, `Port.open` and `:erlang.open_port` with the four programs, also through `System.find_executable`: add to the same test file (unit)
- Other programs, held programs, one-string command lines, quoted code and strings are not reported: add to the same test file (unit)
- Files outside `test/support` are not read, and no tag or comment silences a finding: add to the same test file (unit)
- A mistyped `start_calls` raises: add to the same test file (unit)
- Catalog, example configuration, configuration document and changelog name the check: the documentation scenario of `acceptance.feature` (scenario)
- `TestStartsOsProcess` behaves as before: `test/kogen_credo/check/warning/test_starts_os_process_test.exs` (existing)

## Proof size
The JavaScript acceptance runner cannot call an Elixir check, and the drivers of earlier Intents run other checks. One small driver, check.exs, passes source text and the setting to this check through Credo's own check runner and prints the findings, a refused setting and the published documentation. The steps hold the comparison.

## Feasibility
- none
