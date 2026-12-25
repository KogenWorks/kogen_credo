Feature: Gate integrity helpers
  KogenCredo.Integrity scans suppression comments, parses .credo.exs without evaluating code, and detects golden-config drift.

  @INT-1
  Scenario: scan_suppressions catches real suppression comments, ignores strings, and fails on syntax errors
    When I scan suppressions in source:
      """
      defmodule Shop.Sample do
        # credo:disable-for-next-line
        def a, do: "# credo:disable-for-this-file"
        # sobelow_skip
        def b, do: :ok
      end
      """
    Then suppression kinds and lines are:
      | kind          | line |
      | credo_disable | 2    |
      | sobelow_skip  | 4    |
    When I scan suppressions in source:
      """
      defmodule Broken do
        def a(
      """
    Then suppression scan returns an invalid_source error

  @INT-2
  Scenario: parse_config returns ModuleRef without creating atoms and rejects executable expressions
    When I parse Credo config containing an unknown module alias
    Then parse_config succeeds with a ModuleRef and creates no atom for that module
    When I parse Credo config:
      """
      %{configs: [%{name: "default", checks: System.cmd("id", [])}]}
      """
    Then parse_config returns an unsupported error

  @INT-3
  Scenario: compare_sources reports removed checks, added exclusions, disabled strict mode, and invalid configs
    When I compare golden Credo config:
      """
      %{
        configs: [
          %{
            name: "default",
            strict: true,
            files: %{included: ["lib/"], excluded: []},
            checks: %{enabled: [{KogenCredo.Check.Warning.BroadRescue, []}, {KogenCredo.Check.Warning.SkippedTest, []}]}
          }
        ]
      }
      """
    And actual Credo config:
      """
      %{
        configs: [
          %{
            name: "default",
            strict: false,
            files: %{included: ["lib/"], excluded: ["lib/legacy/"]},
            checks: %{enabled: [{KogenCredo.Check.Warning.BroadRescue, []}]}
          }
        ]
      }
      """
    Then config differences include tags:
      | check_removed   |
      | exclusion_added |
      | strict_disabled |
    When I compare golden Credo config:
      """
      %{configs: [%{name: "default", checks: []}]}
      """
    And actual Credo config:
      """
      %{configs: [%{name: "default", checks: File.read!(".credo.exs")}]}
      """
    Then config comparison returns an error
