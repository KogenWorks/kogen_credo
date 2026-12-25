Feature: Diff regression CLI and unused-public analysis
  KogenCredo.Diff.CLI reports introduced regressions across Git ranges with strict exit codes, and KogenCredo.UnusedPublic detects uncalled public functions from compiled BEAM debug info.

  @DIF-1 @DIF-2
  Scenario: Diff CLI detects query-lost-limit and respects --fail-on and --error-rules across output formats
    Given a temp git repo whose base commit has "lib/shop/orders.ex":
      """
      defmodule Shop.Orders do
        import Ecto.Query

        def recent do
          Order |> limit(20) |> Repo.all()
        end
      end
      """
    And head commit changes "lib/shop/orders.ex" to:
      """
      defmodule Shop.Orders do
        import Ecto.Query

        def recent do
          Order |> Repo.all()
        end
      end
      """
    When I run diff CLI on the temp repo with args "HEAD~1..HEAD --format json"
    Then diff exit code is 0
    And diff JSON output has finding rule "query-lost-limit"
    When I run diff CLI on the temp repo with args "HEAD~1..HEAD --fail-on advisory"
    Then diff exit code is 1
    And diff output contains "query-lost-limit"
    When I run diff CLI on the temp repo with args "HEAD~1..HEAD --error-rules query-lost-limit --format github"
    Then diff exit code is 1
    And diff output contains "::error "
    When I run diff CLI on the temp repo with args "HEAD~1..HEAD --fail-on none --error-rules query-lost-limit"
    Then diff exit code is 0

  @DIF-3
  Scenario: Diff CLI exits 2 on invalid options, unknown rules, missing path, and unparsable Elixir even with --fail-on none
    Given a temp git repo whose base commit has "lib/shop/ok.ex":
      """
      defmodule Shop.Ok do
        def value, do: 1
      end
      """
    And head commit changes "lib/shop/ok.ex" to:
      """
      defmodule Shop.Ok do
        def value(
      """
    When I run diff CLI on the temp repo with args "HEAD~1..HEAD --fail-on none"
    Then diff exit code is 2
    When I run diff CLI on the temp repo with args "HEAD~1..HEAD --rules nonexistent-rule"
    Then diff exit code is 2
    When I run diff CLI on the temp repo with args "HEAD~1..HEAD --path lib/missing/"
    Then diff exit code is 2
    When I run diff CLI on the temp repo with args "HEAD~1..HEAD --bad-flag"
    Then diff exit code is 2

  @UNU-1
  Scenario: UnusedPublic reports no_callers and only_local, skips @impl callbacks, and surfaces beams without debug info
    When I run UnusedPublic on compiled fixture modules
    Then UnusedPublic findings include:
      | name       | arity | kind       |
      | orphan     | 0     | no_callers |
      | local_only | 0     | only_local |
    And UnusedPublic findings exclude "used" and "init"
    And UnusedPublic surfaces a beam without debug info in skipped
