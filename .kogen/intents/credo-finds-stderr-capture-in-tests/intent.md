# Report stderr capture in async tests and helpers

Slug: credo-finds-stderr-capture-in-tests
Model: not applicable — the check is a pure function of one source file with no parameters and keeps no state
Acceptance:
- .kogen/intents/credo-finds-stderr-capture-in-tests/acceptance.feature
- features/steps/credo-finds-stderr-capture-in-tests__steps.js
- features/steps/credo-finds-stderr-capture-in-tests__driver/check.exs

Capturing `:stderr` or `:standard_error` with `ExUnit.CaptureIO` unregisters the VM-wide `:standard_error` process, registers a temporary `StringIO` under that name, and closes it when the capture ends. When an asynchronous test or a helper called by async tests runs that capture, other concurrent tests writing to standard error during the swap can fail on a terminated device. `GlobalStateInAsync` inspects only `_test.exs` files, skips helpers under `test/support`, and does not classify `ExUnit.CaptureIO` device swaps.

Add `KogenCredo.Check.Warning.TestCapturesStderr` in `lib/kogen_credo/check/warning/test_captures_stderr.ex` with category warning, base priority low, and no parameters.

What is read and reported:
- Read every file under a `test/` folder (matching path segments through `KogenCredo.CoreSupport.Paths`) and no files outside `test/`.
- Report any call to `ExUnit.CaptureIO` functions `capture_io` (arity 2 or 3) or `with_io` (arity 2 or 3) whose first argument after pipe expansion is the literal `:stderr` or `:standard_error`. Resolve calls from the AST through lexical aliases and imports, ignoring locally shadowed definitions, quoted code, and strings, without creating atoms for uncompiled module names.
- In files under `test/` outside `test/support`, exempt calls directly inside a serial test module: a module with a top-level use of `ExUnit.Case` with no async option or literal `async: false`, or a template whose last name part ends in `Case` with literal `async: false`. When a module uses both `ExUnit.Case` and a template, the `ExUnit.Case` line alone decides. Modules with async set to true (with or without a group option), dynamic async options, Case templates without literal `async: false`, helper modules, nested helper modules, and top-level calls outside a serial test module are reported.
- In files under `test/support`, always report matching calls regardless of use options, because any async test can call support code.
- Do not report process-local captures (`:stdio`, `:standard_io`, `self()`, or default-device calls), dynamic device expressions, quoted code, macro-injected imports, or dynamic apply calls.

Each finding names the call and device, explains that it replaces the VM-wide `:standard_error` process and races with async tests, and states the repair: inject a per-test error IO device such as `StringIO`, or move the capture into an `async: false` test module.

Also in scope:
- Add unit tests in `test/kogen_credo/check/warning/test_captures_stderr_test.exs` covering reported forms, `test/support` helpers, async and grouped modules, serial exemptions, process-local captures, lexical scope, non-test paths, and no atom creation.
- Update `docs/checks.md` with an alphabetical catalog row and change the count sentence to `These 43 checks are explicitly enabled`.
- Enable `KogenCredo.Check.Warning.TestCapturesStderr` with an empty option list in `.credo.example.exs`, update `docs/configuration.md` to embed `.credo.example.exs` verbatim, and add a line under Unreleased in `CHANGELOG.md`.
- Update the check count in `.kogen/intents/credo-finds-self-written-expectations/acceptance.feature`, `.kogen/intents/tests-that-start-programs/acceptance.feature`, and `.kogen/intents/unlisted-start-helper/acceptance.feature` from 42 to 43; earlier Intents are otherwise history and existing unit tests stay green.
- `mix.exs`, `.credo.exs`, and existing checks do not change.

Before delivery these must hold:
- `mix test test/kogen_credo/check/warning/test_captures_stderr_test.exs`
- `mix run -e 'Application.ensure_all_started(:credo); check = KogenCredo.Check.Warning.TestCapturesStderr; bad = Credo.SourceFile.parse("defmodule Shop.Helper do\n  def run(f), do: ExUnit.CaptureIO.with_io(:stderr, f)\nend\n", "test/support/helper.ex"); serial = Credo.SourceFile.parse("defmodule Shop.SerialTest do\n  use ExUnit.Case, async: false\n  import ExUnit.CaptureIO\n  test \"ok\", do: capture_io(:stderr, fn -> :ok end)\nend\n", "test/serial_test.exs"); local = Credo.SourceFile.parse("defmodule Shop.StdioTest do\n  use ExUnit.Case, async: true\n  import ExUnit.CaptureIO\n  test \"ok\", do: capture_io(:stdio, fn -> :ok end)\nend\n", "test/stdio_test.exs"); [%{line_no: 2}] = check.run(bad, []); [] = check.run(serial, []); [] = check.run(local, [])'`
- `grep -qF 'KogenCredo.Check.Warning.TestCapturesStderr' .credo.example.exs && grep -qF 'KogenCredo.Check.Warning.TestCapturesStderr' docs/configuration.md && grep -qF 'These 43 checks are explicitly enabled' docs/checks.md`

## Decisions
- Read every file under a `test/` folder and no files outside `test/`. (source: request)
- In files under `test/support`, always report matching calls regardless of use options. (source: request)
- Do not report process-local captures (`:stdio`, `:standard_io`, `self()`, or default-device calls), dynamic device expressions, quoted code, macro-injected imports, or dynamic apply calls. (source: request)
- `mix.exs`, `.credo.exs`, and existing checks do not change. (source: request)
- Under a test/ folder and under test/support mean path segment matches through KogenCredo.CoreSupport.Paths.in_paths?/2, covering umbrella paths such as apps/shop/test/ and apps/shop/test/support/ while excluding lib/, test_helpers/ and test/supportive/ (decision: D1, round 1) (evidence: lib/kogen_credo/core_support/paths.ex) (source: request)
- Lexical alias, import and local-shadow resolution uses KogenCredo.CoreSupport.Scope.walk/3 and KogenCredo.CoreSupport.Aliases.resolve/2 after KogenCredo.CoreSupport.Ast.expand_pipes/1, resolving module names as strings so no atom is created for uncompiled modules (decision: D2, round 1) (evidence: lib/kogen_credo/core_support/scope.ex; lib/kogen_credo/core_support/aliases.ex; lib/kogen_credo/core_support/ast.ex; test/kogen_credo/module_names_test.exs) (source: request)
- A module outside test/support is classified as a serial test module solely from its own top-level use lines resolved with lexical aliases: ExUnit.Case with no async option or literal async: false is serial and takes precedence over any other template; otherwise a template whose last dotted name segment ends in Case is serial only with literal async: false; nested defmodule blocks are classified independently (decision: D3, round 1) (evidence: lib/kogen_credo/test_module_info.ex) (source: request)
- The check has category :warning, base_priority :low, param_defaults: [], and each finding reports on the call line with trigger capture_io or with_io, naming the call and device, stating that it replaces the VM-wide :standard_error process and races with async tests, and stating the StringIO or async: false repair (decision: D4, round 1) (evidence: lib/kogen_credo/check/warning/unlisted_start_helper.ex; docs/checks.md) (source: request)

## Source comparison
- Problem, check module, category, priority, no parameters, call forms, serial exemptions, `test/support` rule, exclusions, and finding message: stated above and exercised in `acceptance.feature`
- Unit test file `test/kogen_credo/check/warning/test_captures_stderr_test.exs` and its coverage list: stated above and run by the configured `test` check; the same behaviors are covered in `acceptance.feature`
- Documentation and config updates (`docs/checks.md`, `.credo.example.exs`, `docs/configuration.md`, `CHANGELOG.md`) and earlier Intent count updates: stated above and verified in `acceptance.feature` and the three earlier Intent patches
- The three acceptance commands (`mix test`, `mix run -e`, `grep -qF`): preserved above and exercised by the configured checks and `acceptance.feature`

## Tests
- Reported `capture_io` and `with_io` calls (arity 2 and 3) on `:stderr` and `:standard_error`, including piped, aliased, and imported forms and `test/support` helpers regardless of `use` options: add `test/kogen_credo/check/warning/test_captures_stderr_test.exs` (unit)
- Serial exemptions outside `test/support` (`ExUnit.Case` default and `async: false`, `Case` templates with literal `async: false`, `ExUnit.Case` precedence) versus reported async, grouped, dynamic, template-without-async-false, helper, nested helper, and top-level calls: add to `test/kogen_credo/check/warning/test_captures_stderr_test.exs` (unit)
- Non-reported forms (process-local `:stdio`, `:standard_io`, `self()`, default-device calls, dynamic devices, locally shadowed definitions, lexical non-leakage, quoted code, strings, macro-injected imports, dynamic `apply`): add to `test/kogen_credo/check/warning/test_captures_stderr_test.exs` (unit)
- Path scoping under `test/` and no atom creation for uncompiled module names: add to `test/kogen_credo/check/warning/test_captures_stderr_test.exs` (unit)
- Catalog row, check count 43, example configuration, verbatim configuration document, and changelog entry: the documentation scenario of `acceptance.feature` (scenario)
- Existing checks and catalog/config parity spec remain green: `spec/spec_test.exs` and existing unit tests (existing)

## Proof size
The JavaScript acceptance runner cannot call an Elixir Credo check directly, and earlier Intent drivers target other checks. One small driver, `check.exs`, invokes `KogenCredo.Check.Warning.TestCapturesStderr` through Credo's check runner and prints the findings, check metadata, and atom-table check result as JSON for the step definitions to assert.

## Feasibility
- none
