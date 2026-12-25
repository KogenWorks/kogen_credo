# 02 Gate integrity helpers

`KogenCredo.Integrity` keeps Credo suppression comments and `.credo.exs` policies auditable without executing untrusted Elixir code.

**INT-1 — Suppression comment scanning.** `scan_suppressions/2` and `scan_files/2` detect Credo disable pragmas, Sobelow skips, coverage ignores, and `# noqa`/`# dialyzer` comments using the Elixir tokenizer, ignore pragma-looking text inside strings and heredocs, and return `{:error, {:invalid_source, _}}` on unparsable files rather than reporting zero suppressions.

**INT-2 — Non-evaluating config parsing.** `parse_config/1` accepts literal `.credo.exs` terms, represents modules as `%KogenCredo.Integrity.ModuleRef{}` without creating atoms for module names, and rejects function calls or other non-literals with `{:error, {:unsupported, _}}`.

**INT-3 — Golden-config drift comparison.** `compare_sources/3` reports removed or disabled checks, added exclusions, disabled `strict` mode, added `plugins` or `requires`, parameter changes, and removed configs, and returns `{:error, _}` whenever either config cannot be parsed or has an invalid shape.
