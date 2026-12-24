# Report unexplained program starts in tests

Slug: tests-that-start-programs
Model: not applicable — the check is a pure function of one source file and its setting and keeps no state
Acceptance:
- .kogen/intents/tests-that-start-programs/acceptance.feature
- features/steps/tests-that-start-programs__steps.js
- features/steps/tests-that-start-programs__driver/check.exs

The rule for Elixir tests says that a test runs in the test VM, and another VM or a program is started only for what cannot be had there. No check enforces it. Add `KogenCredo.Check.Warning.TestStartsOsProcess`, category warning. It reads files ending in `_test.exs` (in `test/` or any other folder) and no others, and reports each start that states no reason.

What is a start:
- A call of `System.cmd`, `System.shell`, `:os.cmd`, `Port.open`, `:erlang.open_port`, `:peer.start`, `:peer.start_link`, `:slave.start` or `:slave.start_link`, whatever is started (`git`, `mix`, `elixir` or any other program). A port opened on file descriptors (`{:fd, _, _}`) starts nothing.
- A call of a function named in the setting `start_calls`, a list of full-name strings such as `"MyApp.ProbeSupport.run!"`, any arity, default empty. Support modules are not read to find these.

Calls are resolved through aliases and imports, and count when piped or captured. Quoted code and text in strings do not count.

Where a start counts. A start counts where a `test`, `property`, `feature`, `setup` or `setup_all` makes it. A function of the test module that holds a start counts as a start at each place those blocks call it, also through further functions of the module; the finding is on the line of the call in the block. `setup :name` calls that function, and so does passing its name as an atom to a `start_calls` call (it then runs in the other VM), so it takes the reason of that place. A start that no block reaches is reported at its own line.

How a reason is stated, as a literal atom under the `os_process` tag:
- `@tag os_process: :restart` before one test; it does not cover the next test.
- `@describetag` for a describe block, including its setup.
- `@moduletag` for the module, including `setup_all`, `setup` and starts that no block calls.

The accepted reasons are exactly `:restart`, `:os_env`, `:independent_writers`, `:packaged_install`, `:product_program` and `:node_state`, fixed, with no setting that adds others. A `setup` or `setup_all` outside a describe block takes the module's reason. A bare `os_process` tag, `true`, `nil`, another atom or a value that is not a literal atom states no reason and is reported. A comment states no reason either.

The finding gives the file, the line of the call, and what is started: the program when its name is a literal (`git`, `mix`), the expression as written when it is not, a second Erlang VM for `:peer` and `:slave`, and the helper's or local function's name for a call of one. It asks to do the work in the test VM, or to state which of the six reasons applies.

The Credo explanation states what stays with review: whether the stated reason is true; whether the start is shared by all tests that can share it; whether the other VM returns what it saw and the test body asserts it. It also states the limits: helpers not listed in `start_calls`, starts in case templates, support modules and `test_helper.exs`, starts made by product code and dynamic calls are not seen. It names the six reasons, and says a project that turns the check on repairs its existing findings, or lists them for repair, in a request of its own; it never silences them.

Also in scope:
- `docs/checks.md`: a row for the check in alphabetical order that shows how to set `start_calls` (or the example shows it), and the count of checks rises from 40 to 41;
- `.credo.example.exs`: an entry for the check, and `docs/configuration.md`, which is generated from it, holds the same text;
- `CHANGELOG.md`: a line under Unreleased that names the check.

Repairing findings is not part of this change. The repository's own `.credo.exs` stays unchanged. No release and no version change. No existing check changes what it reports.

## Decisions
- The check reads files ending in `_test.exs` and no others, and reports each start that states no reason (source: request)
- The accepted reasons are exactly the rule's exceptions, fixed, with no setting that adds others, and a comment states no reason either (source: request)
- Quoted code and text in strings do not count, a port opened on file descriptors starts nothing, and support modules are not read to find the helpers of start_calls (source: request)
- A project that turns the check on repairs its existing findings, or lists them for repair, in a request of its own; it never silences them (source: request)
- Between tags that state an os_process value the innermost wins (@tag over @describetag over @moduletag), also when the innermost states no reason; @moduletag and @describetag count wherever they are written in their scope (decision: D2, round 1) (evidence: lib/kogen_credo/test_module_info.ex) (assumption: the request does not say which of two tags wins; ExUnit's override order is followed) (source: request)
- Each defmodule is read on its own: functions, tags and reasons of one module do not reach another, also for a nested module (decision: D3, round 1) (evidence: lib/kogen_credo/test_module_info.ex) (source: request)
- Functions of the test module are matched by name and arity, default arguments and __MODULE__ calls included, and setup :name also covers a list of names and {__MODULE__, :name} (decision: D4, round 1) (assumption: the request names only setup :name; the other forms are further ways to call the same function) (source: request)
- A literal program name is the whole first argument of System.cmd or of a spawn_executable port, and the first word of a command line given to System.shell, :os.cmd or a spawn port; a captured call without a program argument is named by the call (decision: D5, round 1) (assumption: the request says the program when its name is a literal and does not say how a command line or a captured call is named) (source: request)
- The check has category warning, base priority low and the single parameter start_calls, validated as a list of strings so a mistyped value raises (decision: D6, round 1) (evidence: lib/kogen_credo/core_support/settings.ex; lib/kogen_credo/check/warning/self_written_expectation.ex) (source: request)
- Aliases and imports are resolved lexically with KogenCredo.CoreSupport.Scope, pipes are expanded with KogenCredo.CoreSupport.Ast.expand_pipes/1, and a captured function is read as a call of it (decision: D7, round 1) (evidence: lib/kogen_credo/core_support/scope.ex; lib/kogen_credo/core_support/ast.ex) (source: request)
- The count in docs/checks.md rises from 40 to 41, and the scenario of the earlier Intent credo-finds-self-written-expectations that asserts 40 is updated to 41, while older counts that are already out of date stay (decision: D8, round 1) (evidence: docs/checks.md; .kogen/intents/credo-finds-self-written-expectations/acceptance.feature) (source: request)
- A function passed to a start_calls call is read as called at that place when its atom is itself an argument of the call, as for probe_calls; the helper's call is reported there, and no number of findings for that one call is fixed (decision: D9, round 2) (evidence: docs/checks.md)  (revises: D1 because neither the request nor a tracked file states that such a call gives two findings, so no count is fixed or asserted; docs/checks.md states the direct-argument rule for probe_calls, read again this round) (assumption: the request does not say whether the passed function adds a finding of its own beside the helper call's finding on that line) (source: request)
- Every start is reported on its own, so a start_calls call that is passed the atom of a function holding a start gives two findings on that line, one naming the helper and one naming the function; only an atom that is itself an argument counts, not one inside a tuple, list or option (decision: D1, round 1) (evidence: docs/checks.md) (assumption: the request does not say whether the two starts on one line are one finding or two) (source: request)

## Source comparison
- Need, what is a start, where a start counts, reasons, finding content, explanation and limits: stated above and decided by `acceptance.feature`
- Acceptance items 1 to 8: the scenarios of `acceptance.feature`, and the same cases in the check's own test file
- Acceptance item 9: the documentation scenario of `acceptance.feature`
- Measurements and counts from a product suite in the request's problem statement: background only
- Repair of findings, `.credo.exs`, version and other checks: stated above as boundaries

## Tests
- Each listed start call, also aliased, imported, piped and captured, and no start for quoted code, strings or file-descriptor ports: add `test/kogen_credo/check/warning/test_starts_os_process_test.exs` (unit)
- Calls of `start_calls` helpers are starts only with the setting: add to the same test file (unit)
- Starts through functions of the test module, `setup :name`, atoms passed to `start_calls` calls and starts no block reaches: add to the same test file (unit)
- The six reasons on `@tag`, `@describetag` and `@moduletag`, and the values and comments that state no reason: add to the same test file (unit)
- No finding for a file that starts nothing or one not ending in `_test.exs`: add to the same test file (unit)
- Catalog, example configuration, its copy and changelog name the check: the documentation scenario of `acceptance.feature` (scenario)

## Proof size
The JavaScript acceptance runner cannot call an Elixir check, and the drivers of earlier Intents run other checks. One small driver, check.exs, passes source text and the setting to this check through Credo's own check runner and prints the findings and the published documentation. The steps hold the comparison.

## Feasibility
- none
