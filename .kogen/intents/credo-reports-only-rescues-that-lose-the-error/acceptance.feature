Feature: BroadRescue reports only clauses that lose the error
  This feature runs KogenCredo.Check.Warning.BroadRescue on source text through Credo's own check runner.
  Each clause below is put into a function of a file under lib/, and \n starts a new line of the clause.

  Background:
    Given credo-reports-only-rescues-that-lose-the-error: the check is compiled

  Scenario: A clause that keeps the error or raises again is not reported
    Then credo-reports-only-rescues-that-lose-the-error: with default parameters none of these clauses gives a finding:
      | rescue e -> {:error, e}                                                                              |
      | rescue e -> Logger.error(Exception.message(e))                                                       |
      | catch kind, reason -> {:error, {kind, reason}}                                                       |
      | catch _, reason -> {:error, reason}                                                                  |
      | rescue e ->\n      e = Exception.message(e)\n      {:error, e}                                       |
      | rescue e ->\n      cond do\n        is_exception(e, File.Error) -> :gone\n        true -> :error\n      end |
      | rescue _ -> Logger.error(Exception.format_stacktrace(__STACKTRACE__))                                |
      | rescue e -> reraise e, __STACKTRACE__                                                                |
      | rescue _ -> reraise RuntimeError, "failed", []                                                       |
      | rescue _ -> raise "failed"                                                                           |
      | rescue _ -> throw(:failed)                                                                           |
      | catch _, _ -> exit(:failed)                                                                          |
      | rescue e in File.Error -> :error                                                                     |

  Scenario: A clause that loses the error is reported and the message says so
    Then credo-reports-only-rescues-that-lose-the-error: with default parameters each of these clauses gives one finding, starting with Broad and the section name in backticks and saying "the exception is neither logged, returned nor raised":
      | rescue _ -> nil                                    |
      | rescue _error -> true                              |
      | rescue e in Exception -> :error                    |
      | catch _, _ -> nil                                  |
      | catch kind, _reason -> {:error, kind}              |
      | catch kind, reason -> {:error, kind}               |
      | rescue e -> Logger.error("the import failed")      |
      | rescue e ->\n      e = 1\n      e                  |
      | rescue e -> Enum.map([1, 2], fn e -> e + 1 end)    |

  Scenario: report_kept_errors brings back the findings for clauses that keep the error
    Then credo-reports-only-rescues-that-lose-the-error: with report_kept_errors: true each of these clauses gives one finding with today's message, "without re-raise swallows bugs. Rescue the specific exception at the I/O edge and return a typed {:error, reason}, or let it crash." after Broad and the section name in backticks:
      | rescue e -> {:error, e}                        |
      | rescue e -> Logger.error(Exception.message(e)) |
      | catch kind, reason -> {:error, {kind, reason}} |
    And credo-reports-only-rescues-that-lose-the-error: with report_kept_errors: true each of these clauses gives one finding saying "the exception is neither logged, returned nor raised":
      | rescue _ -> nil   |
      | catch _, _ -> nil |
    And credo-reports-only-rescues-that-lose-the-error: with report_kept_errors: true none of these clauses gives a finding:
      | rescue e -> reraise e, __STACKTRACE__ |

  Scenario: The documentation says the new rule
    Then credo-reports-only-rescues-that-lose-the-error: the module documentation contains each of:
      | __STACKTRACE__     |
      | report_kept_errors |
    And credo-reports-only-rescues-that-lose-the-error: the behavior cell of "KogenCredo.Check.Warning.BroadRescue" in "docs/checks.md" contains each of:
      | __STACKTRACE__ |
    And credo-reports-only-rescues-that-lose-the-error: the parameters cell of "KogenCredo.Check.Warning.BroadRescue" in "docs/checks.md" contains each of:
      | report_kept_errors: false |
    And credo-reports-only-rescues-that-lose-the-error: "CHANGELOG.md" above the heading "## 0.1.0 (2026-10-28)" contains each of:
      | BroadRescue        |
      | __STACKTRACE__     |
      | report_kept_errors |
