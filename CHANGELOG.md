# Changelog

## Unreleased

- The new check `TableLockInAsync` reports, in `async: true` modules of a database case template, a literal statement that creates a trigger, changes a table or otherwise locks it until the test's transaction ends.
- `GlobalStateInAsync`, `SharedResourceGroup`, `SerialReason` and `NoGlobalTeardown` now read a module that uses an undeclared case template when the last part of the template's name ends in `Case` and the `use` line has a literal `async:` option. Expect new findings in projects that did not declare their templates in `case_templates`.
- The new `case_templates` value `:ignore` leaves the modules that use a template unread.
- `GlobalStateInAsync` and `SharedResourceGroup` have the new parameter `probe_calls` (default `[]`): a function of the test module passed as an atom to one of these calls runs in a VM of its own and is not read.
- `BroadRescue` now reports a broad `rescue` or `catch` clause only when it loses the error: the clause does not raise again, does not use the bound exception or reason variable and does not name `__STACKTRACE__`. The new parameter `report_kept_errors: true` (default `false`) also reports the clauses that keep the error.
- `RuntimeEnvDevDefault` now also reports, in `config/runtime.exs`, a developer-machine path after `System.get_env/1 ||`, and example hosts such as `example.com` as a `System.get_env` default (second argument or `||`) in production blocks.
- `.credo.example.exs` now enables Credo's `Credo.Check.Design.DuplicatedCode` with its default size and `test/` excluded.

## 0.1.0 (2026-10-28)

- Initial release with 35 configurable Credo checks for generated-code mistakes, error handling, test quality, shared state, structural limits and query regressions. See `docs/checks.md` for behavior and parameters.
- Preserved `EmptySetupBlock`, `RuntimeEnvDevDefault`, `SkippedTest` and the previously unreleased `JustifiedCoverageIgnore` from OptimumCredo, including their original copyright notices. See `docs/migration.md` for the renamed modules.
- Added seven advisory regression diff rules and `mix kogen.diff_check`, suppression and golden-configuration integrity helpers, and the advisory `mix kogen.unused_public` task.
- Added explicit configuration examples and regression coverage for valid lookalikes, lexical scope, framework boundaries and parameter changes. Source-derived identities remain strings rather than allocating atoms.
- Require Elixir 1.17 or newer and Credo 1.7.19 or newer within 1.x. Diff analysis and unused-public findings remain advisory and have documented static-analysis limits.
