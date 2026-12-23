Feature: Query rules recognize paged queries
  This feature runs KogenCredo.Check.Warning.RepoAllThenTrim,
  KogenCredo.Check.Warning.LimitWithoutStableOrder and KogenCredo.Check.Warning.RepoInLoop
  on Elixir source snippets inside a function under lib/ through Credo's own check runner.
  In table cells, \n starts a new line of the function body.

  Background:
    Given query-rules-know-paged-queries: the checks are compiled

  Scenario: RepoAllThenTrim skips take, at and slice on visibly limited queries
    Then query-rules-know-paged-queries: "KogenCredo.Check.Warning.RepoAllThenTrim" gives no finding for each body:
      | rows = Repo.all(from(p in Post, order_by: p.id, limit: ^(limit + 1)))\npage = Enum.take(rows, limit)   |
      | Post \|> limit(^(n + 1)) \|> Repo.all() \|> Enum.map(f) \|> Enum.take(n)                               |
      | rows = Repo.all(from(p in Post, order_by: p.id, limit: ^(limit + 1)))\nEnum.at(rows, 0)                |
      | rows = Repo.all(from(p in Post, order_by: p.id, limit: ^(limit + 1)))\nEnum.slice(rows, 0, limit)      |
      | Enum.take(Repo.all(from(p in Post, order_by: p.id, limit: ^(limit + 1))), limit)                       |
      | q \|> limit(^(n + 1)) \|> Repo.all() \|> Enum.take(n)                                                  |

  Scenario: RepoAllThenTrim still reports unbounded queries, non-slice trimmers, mixed bindings and non-outer limits
    Then query-rules-know-paged-queries: "KogenCredo.Check.Warning.RepoAllThenTrim" gives one finding for each body:
      | rows = Repo.all(from(p in Post, order_by: p.id))\npage = Enum.take(rows, limit)                                                                               |
      | rows = Repo.all(from(p in Post, order_by: p.id, limit: ^(limit + 1)))\nEnum.filter(rows, & &1.ok)                                                             |
      | rows = Repo.all(from(p in Post, order_by: p.id, limit: ^(limit + 1)))\nEnum.uniq_by(rows, & &1.id)                                                            |
      | rows = Repo.all(from(p in Post, order_by: p.id, limit: ^(limit + 1)))\nrows = Repo.all(from(p in Post, order_by: p.id))\nEnum.take(rows, limit)               |
      | rows = Repo.all(from(p in Post, order_by: p.id))\npage = Enum.take(rows, limit)\nrows = Repo.all(from(p in Post, order_by: p.id, limit: ^(limit + 1)))\n{page, rows} |
      | from(p in Post, join: s in subquery(from(x in Post, limit: 1)), on: s.id == p.id) \|> Repo.all() \|> Enum.take(n)                                             |
      | Post \|> limit(^(n + 1)) \|> exclude(:limit) \|> Repo.all() \|> Enum.take(n)                                                                                  |
      | q = from(p in Post, order_by: p.id, limit: ^(limit + 1))\nRepo.all(q) \|> Enum.take(limit)                                                                    |

  Scenario: RepoInLoop still reports a paged helper inside Enum.each while RepoAllThenTrim does not
    Then query-rules-know-paged-queries: on a module whose Enum.each calls a recursive paged helper, "KogenCredo.Check.Warning.RepoInLoop" gives one finding and "KogenCredo.Check.Warning.RepoAllThenTrim" gives none

  Scenario: LimitWithoutStableOrder accepts composite keys configured in unique_groups
    Then query-rules-know-paged-queries: "KogenCredo.Check.Warning.LimitWithoutStableOrder" with unique_groups of post_id and version as atoms gives no finding for each body:
      | from(h in "post_history", where: h.post_id == ^id, order_by: h.version, limit: ^n)                        |
      | from(h in "post_history", where: ^id == h.post_id, order_by: h.version, limit: ^n)                        |
      | from(h in "post_history", order_by: [h.post_id, h.version], limit: ^n)                                    |
      | from(h in "post_history", where: h.post_id == ^id, where: h.active == true, order_by: h.version, limit: ^n) |
      | from(h in "post_history", where: [post_id: ^id], order_by: h.version, limit: ^n)                          |
      | "post_history" \|> where([h], h.post_id == ^id) \|> order_by([h], h.version) \|> limit(^n)                |
    And query-rules-know-paged-queries: "KogenCredo.Check.Warning.LimitWithoutStableOrder" with unique_groups of post_id and version as strings gives no finding for each body:
      | from(h in "post_history", where: h.post_id == ^id, order_by: h.version, limit: ^n) |
    And query-rules-know-paged-queries: "KogenCredo.Check.Warning.LimitWithoutStableOrder" with default parameters gives one finding for each body:
      | from(h in "post_history", where: h.post_id == ^id, order_by: h.version, limit: ^n) |

  Scenario: LimitWithoutStableOrder rejects incomplete, disjunctive, non-literal or joined-table conditions
    Then query-rules-know-paged-queries: "KogenCredo.Check.Warning.LimitWithoutStableOrder" with unique_groups of post_id and version as atoms gives one finding for each body:
      | from(h in "post_history", order_by: h.version, limit: ^n)                                                               |
      | from(h in "post_history", where: h.post_id == ^id or h.other == ^x, order_by: h.version, limit: ^n)                     |
      | from(h in "post_history", where: not (h.post_id == ^id), order_by: h.version, limit: ^n)                                |
      | from(h in "post_history", where: h.post_id == ^id, or_where: h.other == ^x, order_by: h.version, limit: ^n)             |
      | from(h in "post_history", where: h.post_id == h.parent_id, order_by: h.version, limit: ^n)                              |
      | from(h in "post_history", join: p in Post, on: p.id == h.post_id, where: p.post_id == ^id, order_by: h.version, limit: ^n) |
      | from(h in "post_history", where: h.post_id == ^id and h.version == ^v, order_by: h.title, limit: ^n)                    |

  Scenario: Documentation describes both rules and the new default
    Then query-rules-know-paged-queries: the module documentation of "KogenCredo.Check.Warning.LimitWithoutStableOrder" contains each of:
      | unique_groups |
      | unique_fields |
    And query-rules-know-paged-queries: the behavior cell of "KogenCredo.Check.Warning.RepoAllThenTrim" in "docs/checks.md" contains each of:
      | limit |
    And query-rules-know-paged-queries: the behavior cell of "KogenCredo.Check.Warning.LimitWithoutStableOrder" in "docs/checks.md" contains each of:
      | unique_groups |
    And query-rules-know-paged-queries: the parameters cell of "KogenCredo.Check.Warning.LimitWithoutStableOrder" in "docs/checks.md" contains each of:
      | unique_groups: [] |
    And query-rules-know-paged-queries: "CHANGELOG.md" above the heading "## 0.1.0 (2026-10-28)" contains each of:
      | RepoAllThenTrim         |
      | LimitWithoutStableOrder |
      | unique_groups           |
