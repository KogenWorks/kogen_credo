# 03 Diff regression CLI and unused-public analysis

`KogenCredo.Diff.CLI` backs `mix kogen.diff_check` and `KogenCredo.UnusedPublic` backs `mix kogen.unused_public`.

**DIF-1 — Diff regression detection and output formats.** `KogenCredo.Diff.CLI.run/1` compares base and head Git revisions of Elixir files, reports introduced regressions (`query-lost-limit`, `new-repo-in-loop`, `new-silent-fallback`, `lost-transaction`, `widened-api`, `changeset-weakened`), and renders `text`, `json`, and `github` formats.

**DIF-2 — Diff severity and exit status.** Default `--fail-on error` exits `0` when only advisory findings exist and `1` when a finding's rule is promoted through `--error-rules`; `--fail-on advisory` exits `1` on advisory findings; `--fail-on none` exits `0` on findings.

**DIF-3 — Diff hard errors.** Invalid options, unknown or empty `--rules`/`--error-rules`, a `--path` matching no file in either tree, Git errors, and unparsable Elixir source exit `2`, even when `--fail-on none` is passed.

**UNU-1 — Unused public function analysis.** `KogenCredo.UnusedPublic.collect/1` and `analyze/2` inspect compiled `{module, beam_binary}` debug info, surface beams without debug info in `skipped`, report `:no_callers` and `:only_local` public functions, and exclude `@impl` behaviour callbacks, `__name__` functions, default-argument heads, and configured entrypoints.
