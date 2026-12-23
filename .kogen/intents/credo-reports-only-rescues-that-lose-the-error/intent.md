# Report only broad rescues that lose the error

Slug: credo-reports-only-rescues-that-lose-the-error
Model: not applicable — the check is a pure function of one source file and its parameters and keeps no state
Acceptance:
- .kogen/intents/credo-reports-only-rescues-that-lose-the-error/acceptance.feature
- features/steps/credo-reports-only-rescues-that-lose-the-error__steps.js
- features/steps/credo-reports-only-rescues-that-lose-the-error__driver/check.exs

`KogenCredo.Check.Warning.BroadRescue` reports every broad rescue that does not raise again, also when the clause logs, reports or returns the exception. Those findings get silenced, and the ones that matter are silenced with them.

After this change `BroadRescue` reports a broad `rescue` or `catch` clause only when the clause loses the error:

1. A clause keeps the error, and gives no finding, when its body uses the bound exception or reason variable in any expression, or names `__STACKTRACE__`.
2. A clause that binds nothing (`_ ->`, `_error ->`, `_, _ ->`) loses the error unless it raises again or names `__STACKTRACE__`.
3. For `catch kind, reason`, using reason is enough; using only kind is not.
4. A new parameter `report_kept_errors`, default false, brings back the present behaviour: with `report_kept_errors: true` a clause that keeps the error is reported too.

Everything else about the check stays: which exceptions count as broad, the other parameters and their defaults, the paths, the line of a finding, and that a clause which raises, throws or exits is fine.

The module documentation, the `BroadRescue` row of `docs/checks.md` (rule and default parameters) and the Unreleased section of `CHANGELOG.md` say the new rule. The limitation in the module text that a rescue which logs and returns an error tuple is reported on purpose is removed. This change makes no release and does not change the version.

With default parameters these existing tests no longer get their finding. Each keeps its name and purpose by dropping the exception in its source, or by setting the new parameter:

- `broad_rescue_test.exs`: "rescue with a bare variable"; "rescue e in Exception, RuntimeError and ErlangError"; "catch with variable kind and reason"; "aliased broad exception is resolved"; "broad_exceptions can be extended".
- `module_names_test.exs`: "BroadRescue matches configured exceptions through lexical aliases".
- `error_handling_review_test.exs`: "aliases are lexical: an alias in another module does not make Exception narrow"; "rescue with a mix of narrow and broad modules is reported"; "multi-clause try reports every broad clause once, in line order" (its catch clause returns the reason, so with its present source only line 7 is left).

## Decisions
- The message still starts with the word Broad and then rescue or catch in backticks, and says that the exception is neither logged, returned nor raised (source: request)
- A clause reported only because of `report_kept_errors` keeps today's message word for word (evidence: lib/kogen_credo/check/warning/broad_rescue.ex) (source: request)
- Only a use of the bound variable itself counts, so a name that the body binds again, by a match, a clause or function head or a generator, is another variable within that binding's scope (decision: D1, round 1) (constraint: the right side of a match that binds the name again is read before it and still counts as a use) (constraint: the condition of a cond clause is an expression, not a pattern, and counts as a use) (evidence: lib/kogen_credo/check/warning/broad_rescue.ex; lib/kogen_credo/core_support/ast.ex) (assumption: the request names only the match form, and the other binding forms follow the same rule) (source: request)
- With `report_kept_errors: true` a clause that loses the error keeps the new message, because the parameter only adds clauses to the report (decision: D2, round 1) (assumption: projects that set the parameter want the more exact message for lost errors) (source: request)
- The rule stands both in the text at the top of the module and in its explanation and parameter texts, because Credo builds the published module documentation from the latter (decision: D3, round 1) (evidence: lib/kogen_credo/check/warning/broad_rescue.ex) (assumption: a local run of the driver printed module documentation that held only the explanation and parameter texts) (source: request)
- `make ci` is decided by the configured checks format, compile, test, credo and docs, which run the same five commands, so no scenario runs it again (decision: D4, round 1) (evidence: Makefile; .kogen/project.yaml) (source: request)
- The new line stands under the Unreleased heading of `CHANGELOG.md`, and the acceptance looks for it above the 0.1.0 heading so that a later release does not make the scenario false (decision: D5, round 1) (evidence: CHANGELOG.md) (source: request)

## Source comparison
- Need and acceptance items 1 to 7: addressed in acceptance.feature with the request's own clauses
- Acceptance item 8, `make ci`: addressed by the configured checks in .kogen/project.yaml
- Earlier tests made false: addressed by the list above, which Build updates
- Measurements on other projects and the sister check: background only

## Tests
- A clause that uses the exception or reason, or names the stacktrace, is not reported: add to test/kogen_credo/check/warning/broad_rescue_test.exs (unit)
- A clause that drops the error, uses only kind, logs a fixed text or binds the name again first is reported with the new message: add to broad_rescue_test.exs (unit)
- The new parameter reports kept errors with today's message: add to broad_rescue_test.exs (unit)
- Broad exceptions, lexical aliases and clause order work as before: update the nine tests listed above (unit)
- A clause that raises, throws or exits, a narrow rescue and the path parameters behave as before: the other tests of broad_rescue_test.exs and error_handling_review_test.exs, unchanged (existing)
- The documentation says the new rule: the documentation scenario of acceptance.feature (scenario)
- `make ci` passes: the configured checks format, compile, test, credo and docs (existing)

## Proof size
The JavaScript acceptance runner cannot call an Elixir check, and the driver of the earlier Intent runs another check without parameters. One small driver, check.exs, therefore passes source text to `BroadRescue` through Credo's own check runner and prints the findings and the module documentation. The steps hold the comparison, and controls.json shows that they reject wrong implementations.

## One-time proofs
- the old limitation about reporting on purpose is gone: `! grep -F 'still reported on purpose' lib/kogen_credo/check/warning/broad_rescue.ex`

## Feasibility
- none
