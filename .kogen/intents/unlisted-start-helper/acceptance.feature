Feature: Support helpers that start a second Erlang VM and are not listed are reported
  This feature runs KogenCredo.Check.Warning.UnlistedStartHelper on source text through Credo's own check runner.

  Background:
    Given unlisted-start-helper: the package is compiled

  Scenario: A helper that starts a second VM is reported with an empty list and not once listed
    Given unlisted-start-helper: the file "test/support/probe.ex":
      """
      defmodule Shop.Probe do
        def boot!(fun), do: :peer.start(%{})
      end
      """
    Then unlisted-start-helper: the check reports these functions and no other:
      | code                                 | name             |
      | def boot!(fun), do: :peer.start(%{}) | Shop.Probe.boot! |
    And unlisted-start-helper: every finding message contains each of:
      | start_calls         |
      | TestStartsOsProcess |
      | remove              |
    Given unlisted-start-helper: the setting start_calls names "Shop.Probe.boot!"
    Then unlisted-start-helper: the check reports nothing
    And unlisted-start-helper: with the same start_calls TestStartsOsProcess reports only the line "Shop.Probe.boot!(:ok)" of "test/shop/probe_test.exs":
      """
      defmodule Shop.ProbeTest do
        use ExUnit.Case, async: true

        test "boots" do
          Shop.Probe.boot!(:ok)
        end
      end
      """

  Scenario: Each second VM start call is reported, also aliased, imported, piped and captured
    Given unlisted-start-helper: the file "test/support/probe.ex":
      """
      defmodule Shop.Probe do
        alias System, as: Sys
        import :peer, only: [start_link: 1]
        import System, only: [cmd: 2]

        def peer, do: :peer.start(%{})
        def peer_link, do: :peer.start_link(%{})
        def slave, do: :slave.start(:localhost, :one)
        def slave_link, do: :slave.start_link(:localhost, :two)
        def aliased, do: Sys.cmd("erl", ["-noshell"])
        def imported_peer, do: start_link(%{})
        def imported_cmd, do: cmd("iex", [])
        def piped, do: %{} |> :peer.start()
        def piped_cmd, do: "mix" |> System.cmd(["test"])
        def captured, do: &:peer.start/1
        def captured_cmd(list), do: Enum.map(list, &System.cmd("elixir", [&1]))
      end
      """
    Then unlisted-start-helper: the check reports these functions and no other:
      | code                                                                    | name                     |
      | def peer, do: :peer.start(%{})                                          | Shop.Probe.peer          |
      | def peer_link, do: :peer.start_link(%{})                                | Shop.Probe.peer_link     |
      | def slave, do: :slave.start(:localhost, :one)                           | Shop.Probe.slave         |
      | def slave_link, do: :slave.start_link(:localhost, :two)                 | Shop.Probe.slave_link    |
      | def aliased, do: Sys.cmd("erl", ["-noshell"])                           | Shop.Probe.aliased       |
      | def imported_peer, do: start_link(%{})                                  | Shop.Probe.imported_peer |
      | def imported_cmd, do: cmd("iex", [])                                    | Shop.Probe.imported_cmd  |
      | def piped, do: %{} \|> :peer.start()                                    | Shop.Probe.piped         |
      | def piped_cmd, do: "mix" \|> System.cmd(["test"])                       | Shop.Probe.piped_cmd     |
      | def captured, do: &:peer.start/1                                        | Shop.Probe.captured      |
      | def captured_cmd(list), do: Enum.map(list, &System.cmd("elixir", [&1])) | Shop.Probe.captured_cmd  |

  Scenario: System.cmd and ports on elixir, mix, erl or iex are reported
    Given unlisted-start-helper: the file "test/support/runner.ex":
      """
      defmodule Shop.Runner do
        def mix, do: System.cmd("mix", ["test"])
        def found_cmd, do: System.cmd(System.find_executable("erl"), [])
        def found_port, do: Port.open({:spawn_executable, System.find_executable("elixir")}, [])
        def named_port, do: Port.open({:spawn_executable, "iex"}, [])
        def erlang_port, do: :erlang.open_port({:spawn_executable, ~c"erl"}, [])
        def erlang_found, do: :erlang.open_port({:spawn_executable, System.find_executable("mix")}, [])
      end
      """
    Then unlisted-start-helper: the check reports these functions and no other:
      | code                                                                                            | name                     |
      | def mix, do: System.cmd("mix", ["test"])                                                        | Shop.Runner.mix          |
      | def found_cmd, do: System.cmd(System.find_executable("erl"), [])                                | Shop.Runner.found_cmd    |
      | def found_port, do: Port.open({:spawn_executable, System.find_executable("elixir")}, [])        | Shop.Runner.found_port   |
      | def named_port, do: Port.open({:spawn_executable, "iex"}, [])                                   | Shop.Runner.named_port   |
      | def erlang_port, do: :erlang.open_port({:spawn_executable, ~c"erl"}, [])                        | Shop.Runner.erlang_port  |
      | def erlang_found, do: :erlang.open_port({:spawn_executable, System.find_executable("mix")}, []) | Shop.Runner.erlang_found |

  Scenario: A start reached through functions of the module is reported on each public function
    Given unlisted-start-helper: the file "test/support/cluster.ex":
      """
      defmodule Shop.Cluster do
        def boot!, do: spawn_node()
        def boot_twice!, do: {boot!(), boot!()}
        def each(names), do: Enum.map(names, &start_one/1)
        def full_name, do: Shop.Cluster.boot!()
        def own_module, do: __MODULE__.boot!()
        def defaults, do: with_options()
        def pool(size), do: pool(size, %{})
        def pool(size, options), do: {size, :peer.start(options)}
        def idle, do: :ok

        defp spawn_node, do: deeper()
        defp deeper, do: :peer.start(%{})
        defp start_one(name), do: :slave.start(:localhost, name)
        defp with_options(options \\ %{}), do: :peer.start(options)
      end

      defmodule Shop.Outer do
        defmodule Inner do
          def boot!, do: :peer.start(%{})
        end
      end
      """
    Then unlisted-start-helper: the check reports these functions and no other:
      | code                                               | name                     |
      | def boot!, do: spawn_node()                        | Shop.Cluster.boot!       |
      | def boot_twice!, do: {boot!(), boot!()}            | Shop.Cluster.boot_twice! |
      | def each(names), do: Enum.map(names, &start_one/1) | Shop.Cluster.each        |
      | def full_name, do: Shop.Cluster.boot!()            | Shop.Cluster.full_name   |
      | def own_module, do: __MODULE__.boot!()             | Shop.Cluster.own_module  |
      | def defaults, do: with_options()                   | Shop.Cluster.defaults    |
      | def pool(size), do: pool(size, %{})                | Shop.Cluster.pool        |
      | def boot!, do: :peer.start(%{})                    | Shop.Outer.Inner.boot!   |
    Given unlisted-start-helper: the setting start_calls names "Shop.Cluster.boot!"
    Then unlisted-start-helper: the check reports these functions and no other:
      | code                                               | name                     |
      | def boot_twice!, do: {boot!(), boot!()}            | Shop.Cluster.boot_twice! |
      | def each(names), do: Enum.map(names, &start_one/1) | Shop.Cluster.each        |
      | def full_name, do: Shop.Cluster.boot!()            | Shop.Cluster.full_name   |
      | def own_module, do: __MODULE__.boot!()             | Shop.Cluster.own_module  |
      | def defaults, do: with_options()                   | Shop.Cluster.defaults    |
      | def pool(size), do: pool(size, %{})                | Shop.Cluster.pool        |
      | def boot!, do: :peer.start(%{})                    | Shop.Outer.Inner.boot!   |

  Scenario: Other programs, held programs, command lines, quoted code, strings and other modules are not reported
    Given unlisted-start-helper: the file "test/support/tools.ex":
      """
      defmodule Shop.Tools do
        def branches, do: System.cmd("git", ["branch"])
        def dump, do: System.cmd("pg_dump", ["shop"])
        def shell, do: System.cmd("sh", ["-c", "mix test"])
        def by_path, do: System.cmd("/usr/bin/mix", ["test"])
        def held(program), do: System.cmd(program, ["test"])

        def found do
          program = System.find_executable("mix")
          Port.open({:spawn_executable, program}, [])
        end

        def line, do: Port.open({:spawn, "mix test"}, [])
        def one_word, do: :erlang.open_port({:spawn, "erl"}, [])
        def system_shell, do: System.shell("mix test")
        def os_command, do: :os.cmd(~c"erl -version")
        def built(suffix), do: System.cmd("mix#{suffix}", [])
        def command, do: "mix test"
        def text, do: ":peer.start(%{})"
        def quoted, do: quote(do: :peer.start(%{}))
        def listed(fun), do: Shop.Probe.boot!(fun)
        def unlisted(fun), do: Shop.Cluster.boot!(fun)
        def unused, do: :ok

        defp unreached, do: :peer.start(%{})
      end
      """
    Then unlisted-start-helper: the check reports nothing
    Given unlisted-start-helper: the setting start_calls names "Shop.Probe.boot!"
    Then unlisted-start-helper: the check reports nothing

  Scenario: Only files under a test/support folder are read
    Given unlisted-start-helper: the file "test/support/probe.ex":
      """
      defmodule Shop.Probe do
        def boot!(fun), do: :peer.start(%{})
      end
      """
    Then unlisted-start-helper: the same source is reported or not by its file name:
      | file                            | findings |
      | test/support/probe.ex           | 1        |
      | test/support/cluster/probe.ex   | 1        |
      | apps/shop/test/support/probe.ex | 1        |
      | test/support/probe_test.exs     | 1        |
      | lib/shop/probe.ex               | 0        |
      | lib/support/probe.ex            | 0        |
      | test/shop/probe_test.exs        | 0        |
      | test/supportive/probe.ex        | 0        |

  Scenario: No tag or comment silences the finding
    Given unlisted-start-helper: the file "test/support/probe.ex":
      """
      defmodule Shop.Probe do
        @moduletag os_process: :restart

        # os_process: :restart
        @tag os_process: :restart
        def boot!(fun), do: :peer.start(%{})
      end
      """
    Then unlisted-start-helper: the check reports these functions and no other:
      | code                                 | name             |
      | def boot!(fun), do: :peer.start(%{}) | Shop.Probe.boot! |

  Scenario: A mistyped start_calls stops the run
    Given unlisted-start-helper: the file "test/support/probe.ex":
      """
      defmodule Shop.Probe do
        def boot!(fun), do: :peer.start(%{})
      end
      """
    Then unlisted-start-helper: with the bare string "Shop.Probe.boot!" as start_calls the check raises "ArgumentError"

  Scenario: The catalog, the example configuration, the documentation and the changelog name the check
    Then unlisted-start-helper: the check has the category "warning", the priority of TestStartsOsProcess and documentation containing each of:
      | start_calls         |
      | TestStartsOsProcess |
      | database            |
      | git                 |
      | variable            |
      | one string          |
      | quoted              |
      | strings             |
      | other modules       |
      | comment             |
    And unlisted-start-helper: "docs/checks.md" contains "These 42 checks are explicitly enabled"
    And unlisted-start-helper: "docs/checks.md" has a row of the check
    And unlisted-start-helper: ".credo.example.exs" contains "{KogenCredo.Check.Warning.UnlistedStartHelper, [start_calls: []]}"
    And unlisted-start-helper: "docs/configuration.md" contains the whole text of ".credo.example.exs"
    And unlisted-start-helper: "CHANGELOG.md" between "## Unreleased" and "## 0.1.0" contains "UnlistedStartHelper"
