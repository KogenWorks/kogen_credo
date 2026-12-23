# Report example hosts in production config

Slug: credo-finds-example-hosts-in-production-config
Model: not applicable — the check is a pure function of one source file and keeps no state
Acceptance:
- .kogen/intents/credo-finds-example-hosts-in-production-config/acceptance.feature
- features/steps/credo-finds-example-hosts-in-production-config__steps.js
- features/steps/credo-finds-example-hosts-in-production-config__driver/check.exs

The Phoenix generator writes a host fallback to example.com into the production part of `config/runtime.exs`. When the variable is missing, the application starts and puts example.com into every link it sends. `KogenCredo.Check.Warning.RuntimeEnvDevDefault` looks at the same file, but today only at a home folder given as second argument of `System.get_env/2`.

After this change `RuntimeEnvDevDefault` also reports, in a file whose path ends in config/runtime.exs:

1. a developer-machine path, starting with /Users/, /home/ or ~/, as the literal right side of `||` after `System.get_env/1`, anywhere in the file;
2. a host that cannot be right in production, as second argument of `System.get_env/2` or as the literal right side of `||` after `System.get_env/1`, but only inside the do block of an `if` whose condition is `config_env() == :prod`, or inside the `:prod ->` clause of `case config_env()`. Such a host is example.com, example.org or example.net, a name below one of them, or a name ending in .example, alone or inside a URL.

It does not report localhost, 127.0.0.1 or any other default. The existing report of a developer-machine path as second argument stays as it is.

The `RuntimeEnvDevDefault` row of `docs/checks.md`, the module documentation and the Unreleased section of `CHANGELOG.md` say the new behavior. The module documentation today lists the `||` form as not reported; that line is replaced. This change makes no release and does not change the version.

In `runtime_env_dev_default_test.exs` the test "it should NOT report System.get_env || fallback (not a literal default)" is made false: its source now gives one finding, so the test is renamed and asserts that finding. All other tests stay.

## Decisions
- The message for a host names the variable and the value, says that links and mails would carry it, and offers `System.fetch_env!/1` (source: request)
- The name of the check, its severity and its base priority stay (evidence: lib/kogen_credo/check/warning/runtime_env_dev_default.ex) (source: request)
- An example host is the whole default or the host part of a URL default, so any other text that merely contains such a name is not reported (decision: D1, round 1) (constraint: counterexample.com is not an example host) (assumption: a bare host with a port and a mail address are neither a host alone nor a URL, so they are not reported) (source: request)
- The left side of `||` is the `System.get_env/1` call itself, and the piped spelling of that call counts as the same call, as it already does for the second argument (decision: D2, round 1) (evidence: lib/kogen_credo/check/warning/runtime_env_dev_default.ex; test/kogen_credo/check/core_review/extracted_checks_review_test.exs) (source: request)
- One default gives one finding, also when a production block stands inside another production block (decision: D3, round 1) (assumption: nested production blocks are rare and need no report of their own) (source: request)
- `make ci` is decided by the configured checks format, compile, test, credo and docs, which run the same five commands, so no scenario runs it again (decision: D4, round 1) (evidence: Makefile; .kogen/project.yaml) (source: request)
- The new line stands under the Unreleased heading of `CHANGELOG.md`, and the acceptance looks for it above the 0.1.0 heading so that a later release does not make the scenario false (decision: D5, round 1) (evidence: CHANGELOG.md) (source: request)

## Source comparison
- Request points 1 and 2 under Need, and acceptance items 1 to 5: addressed in acceptance.feature with the request's own lines and defaults
- Acceptance item 6, `make ci`: addressed by the configured checks in .kogen/project.yaml
- Removal of the text check in Canon: background only, it belongs to another repository

## Tests
- A developer-machine path after `||` is reported: change the existing `||` test in test/kogen_credo/check/warning/runtime_env_dev_default_test.exs (unit)
- An example host in a production block is reported in both forms, alone and in a URL, on its line, with the variable and the value in the message: add to runtime_env_dev_default_test.exs (unit)
- An example host outside a production block, in the else branch, in another case clause or in another file is not reported: add to runtime_env_dev_default_test.exs (unit)
- Other production defaults are not reported: add to runtime_env_dev_default_test.exs (unit)
- A developer-machine path as second argument is still reported: the other tests of runtime_env_dev_default_test.exs, unchanged (existing)
- The documentation says the new behavior: the documentation scenario of acceptance.feature (scenario)
- `make ci` passes: the configured checks format, compile, test, credo and docs (existing)

## Proof size
The repository has no step files, and the JavaScript acceptance runner cannot call an Elixir check. One small driver, check.exs, therefore passes source text to the check through Credo's own check runner and prints the findings and the module documentation. The steps hold the comparison, and controls.json shows that they reject wrong implementations.

## One-time proofs
- the old documentation line about the unreported form is gone: `! grep -F 'fallback via' lib/kogen_credo/check/warning/runtime_env_dev_default.ex`

## Feasibility
- none
