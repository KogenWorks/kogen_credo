# Changelog

## Unreleased

- The new check `TestCapturesStderr` reports `ExUnit.CaptureIO.capture_io/2,3` and `with_io/2,3` calls on literal `:stderr` or `:standard_error` in files under `test/`, always reporting them under `test/support` and exempting calls directly inside serial test modules outside `test/support`.

- The new check `UnlistedStartHelper` reports, in files under a `test/support` folder, a public function that starts a second Erlang VM (`:peer`, `:slave`, or `elixir`, `mix`, `erl` or `iex` through `System.cmd`, `Port.open` or `:erlang.open_port`), itself or through functions of its module, and is not named in `start_calls` (default `[]`).
- The new check `TestStartsOsProcess` reports, in `_test.exs` files, a start of a VM or a program (`System.cmd`, `System.shell`, `:os.cmd`, `Port.open`, `:erlang.open_port`, `:peer`, `:slave` or a helper named in `start_calls`, default `[]`) for which no `os_process` tag states one of the accepted reasons.
- The new check `SelfWrittenExpectation` reports, in any function of `_test.exs` files, `assert` and `refute` expressions whose values are all self-written with at least one coming through `Jason.decode!` or `JSON.decode!`.
- The new check `TestReadsSource` reports, in `_test.exs` files, calls of `File.read`, `File.read!` and `File.stream!` of known paths under `source_paths` (default `["lib", "docs", "priv/repo/migrations"]`) or `.md` files outside `priv` and `test`, except whole-text comparisons against non-test-text expressions.
- The new check `UndeclaredTestInput` reports, in `_test.exs` files, a read of a known repository file under `input_paths` that the module does not declare with `@external_resource`, so `mix test --stale` would not rerun the test when only that file changes.
- The new check `SingletonTestGroup` reports an ExUnit `group:` that only one test module names, and a `group:` value that is no literal atom.
- `RepoAllThenTrim` no longer reports `Enum.take`, `Enum.at` or `Enum.slice` on the rows of a query passed to `Repo.all` that visibly carries a `limit` in its `from` or in an `Ecto.Query` step chain without an enclosing `exclude(:limit)`. Other functions in `trimmer_functions` (such as `filter` and `uniq_by`) are still reported, and a variable counts as limited only when every binding of it to `Repo.all` rows in the function is limited.
- `LimitWithoutStableOrder` adds the `unique_groups` parameter (default `[]`), a list of field-name lists (atoms or strings) representing composite unique keys that hold for every table as `unique_fields` does. A group makes an order complete when every field is in source `order_by` or fixed by source `where` (joined by `and` only, with no `or_where`) and at least one field is in source `order_by`.

- `TestModuleInfo` (used by `GlobalStateInAsync`, `NoGlobalTeardown`, `SerialReason` and `SharedResourceGroup`) now resolves nested `defmodule __MODULE__.*` names under the enclosing module and skips modules whose names cannot be statically resolved (such as `defmodule unquote(name).Helper`) together with their bodies instead of raising.
- `SerialReason`'s `allowed_modules` parameter now accepts both module atoms and dotted module-name strings.
- `UnescapedLikeInput` now inspects only the pattern (second argument, after pipe expansion) of `String.replace`, treating it as escaping `%` when it is a string naming `%`, a list containing a string naming `%`, or a `~r`/`~R` regular expression naming `%` outside a negated character class.
- `GlobalNameInventory` now inspects the third element of `{:via, registry, term}` registrations rather than the registry module, reporting the term as written when it consists only of literal modules, atoms, strings, numbers and tuples of them and skipping dynamic `:via` terms.
- `DomainReach` now reports only the expanded member modules of a grouped alias (such as `alias Shop.Billing.{Invoice, Payment}`) and not their common prefix.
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
