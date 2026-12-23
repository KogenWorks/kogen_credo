# Recognize paged queries in Repo and limit checks

Slug: query-rules-know-paged-queries
Model: not applicable — both checks are pure functions of one source file and its parameters and keep no state
Acceptance:
- .kogen/intents/query-rules-know-paged-queries/acceptance.feature
- features/steps/query-rules-know-paged-queries__steps.js
- features/steps/query-rules-know-paged-queries__driver/check.exs

`KogenCredo.Check.Warning.RepoAllThenTrim` and `KogenCredo.Check.Warning.LimitWithoutStableOrder` currently report standard paged queries (reading `limit + 1` rows and taking `limit`, and ordering by one column of a composite unique key whose other columns are fixed in `where`).

After this change:

1. `KogenCredo.Check.Warning.RepoAllThenTrim` does not report `take`, `at` or `slice` on the rows of a query that visibly has a `limit`. Every other function in `trimmer_functions`, such as `filter` and `uniq_by`, is still reported as today.
   - Visible means the `limit` belongs to the query given to `Repo.all()` itself and stands in its `from`, or in a `limit` step separated from `Repo.all()` only by other `Ecto.Query` steps in the same expression (for example `Post |> limit(^(n + 1)) |> Repo.all() |> Enum.map(f) |> Enum.take(n)`). What the query starts from does not matter.
   - A `limit` inside a subquery, a join or a preload does not count, nor one removed by `exclude(:limit)`.
   - This holds for pipelines, nested calls and variables, including with other `Enum` steps between.
   - A variable counts as limited only when every binding of it to `Repo.all` rows in the function is limited.
   - A whole query held in a variable or built by another function is judged as today.

2. `KogenCredo.Check.Warning.LimitWithoutStableOrder` gains a parameter `unique_groups`, a list of lists of field names (atoms or strings), default `[]`. The order is complete when, for one of the groups, every field is either in the order or fixed by a `where` of the same query, and at least one field of the group is in the order.
   - Fixed means compared with `==` to a pinned value or a literal on either side, or given in the keyword form `where: [post_id: ^id]`. Several conditions are joined by `and` only.
   - A comparison under `or` or `not`, or with another column, does not count. In a query with `or_where` no `where` counts.
   - All fields of the group belong to the source of the query, not to a joined table.

3. `unique_fields` works as before. `RepoInLoop` is not changed: a page read inside a loop is still reported there.

4. The module documentation of both checks, their rows in `docs/checks.md` (with `unique_groups: []`), and the Unreleased section of `CHANGELOG.md` describe this behavior. The documentation of `unique_groups` says that a group holds for every table, as `unique_fields` does. The sentence that a composite unique key is not understood is removed from `LimitWithoutStableOrder`. `docs/configuration.md` and `.credo.example.exs` stay unchanged. No release and no version change are made.

No existing tests in `limit_without_stable_order_test.exs` or `repo_all_then_trim_test.exs` are made false.

## Decisions
- RepoAllThenTrim skips take, at and slice only when the query passed to Repo.all visibly carries a limit in its from or in an Ecto.Query step chain without an enclosing exclude(:limit) (decision: D1, round 1) (constraint: limit inside a subquery, join or preload does not count) (constraint: other functions in trimmer_functions such as filter and uniq_by are still reported) (constraint: a variable counts as limited only when every binding of it to Repo.all rows in the function is limited) (evidence: lib/kogen_credo/check/warning/repo_all_then_trim.ex; lib/kogen_credo/query_support.ex) (source: request)
- LimitWithoutStableOrder adds unique_groups defaulting to an empty list of field-name lists (atoms or strings), treating an order as complete when a group has every field in source order_by or fixed by source where and at least one field in source order_by (decision: D2, round 1) (constraint: fixed means == against a pinned value or literal on either side, or keyword where such as where: [post_id: ^id], joined by and only) (constraint: comparisons under or or not, comparisons with another column, queries with or_where, and joined-table fields do not count) (constraint: unique_fields works as before and RepoInLoop is unchanged) (evidence: lib/kogen_credo/check/warning/limit_without_stable_order.ex; lib/kogen_credo/check/warning/repo_in_loop.ex) (source: request)
- Both module documentation blocks and Credo explanation texts are updated for RepoAllThenTrim and LimitWithoutStableOrder, alongside docs/checks.md and the Unreleased section of CHANGELOG.md, while docs/configuration.md and .credo.example.exs stay unchanged (decision: D3, round 1) (constraint: LimitWithoutStableOrder removes the sentence that a composite unique key is not understood and states that unique_groups holds for every table as unique_fields does) (constraint: no release and no version change) (evidence: lib/kogen_credo/check/warning/repo_all_then_trim.ex; lib/kogen_credo/check/warning/limit_without_stable_order.ex; docs/checks.md; CHANGELOG.md; docs/configuration.md; .credo.example.exs; mix.exs) (source: request)
- make ci is decided by the configured checks format, compile, test, credo and docs, which run the same five commands (decision: D4, round 1) (evidence: Makefile) (source: request)
- The new changelog entry stands under the Unreleased heading of CHANGELOG.md, and acceptance looks for it above the 0.1.0 heading so a later release does not break the scenario (decision: D5, round 1) (evidence: CHANGELOG.md) (source: request)

## Source comparison
- Need items 1 to 3 and acceptance items 1 to 8: addressed in acceptance.feature covering RepoAllThenTrim, LimitWithoutStableOrder and RepoInLoop
- Need item 4: addressed in the documentation scenario of acceptance.feature and the one-time proof below
- Acceptance item 9 (`make ci`): addressed by the configured checks format, compile, test, credo and docs
- Phoenix project finding counts in Problem: background only

## Tests
- RepoAllThenTrim skips take, at and slice on visibly limited queries across from, pipeline, nested call and variable forms: add to test/kogen_credo/check/warning/repo_all_then_trim_test.exs (unit)
- RepoAllThenTrim still reports unbounded queries, filter and uniq_by on limited queries, mixed variable bindings in either order, subquery/join/preload limits, exclude(:limit) and variable queries: add to test/kogen_credo/check/warning/repo_all_then_trim_test.exs (unit)
- LimitWithoutStableOrder accepts queries whose unique_groups fields are covered by source order_by and source where (including split where, keyword where and pipeline forms, atom and string names): add to test/kogen_credo/check/warning/limit_without_stable_order_test.exs (unit)
- LimitWithoutStableOrder rejects missing where, or, not, or_where, column-to-column comparisons, joined-table where/order and orders with no group field: add to test/kogen_credo/check/warning/limit_without_stable_order_test.exs (unit)
- Existing unique_fields behavior and RepoInLoop paged-helper detection stay unchanged: existing tests in limit_without_stable_order_test.exs and repo_in_loop_test.exs plus acceptance scenario (existing)
- Documentation for both checks, docs/checks.md and CHANGELOG.md reflects the new rules and default: the documentation scenario of acceptance.feature (scenario)
- `make ci` passes with no test removed: configured checks format, compile, test, credo and docs (existing)

## Proof size
The JavaScript Cucumber runner cannot invoke Elixir Credo checks directly. One small driver, `check.exs`, parses JSON from stdin, runs the requested check through Credo's own check runner and fetches module documentation, returning JSON findings to the step file.

## One-time proofs
- the old limitation about composite unique keys is gone: `! grep -F 'composite unique key is not understood' lib/kogen_credo/check/warning/limit_without_stable_order.ex`

## Feasibility
- none
