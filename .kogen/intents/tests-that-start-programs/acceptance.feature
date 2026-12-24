Feature: Tests that start a VM or a program without a stated reason are reported
  This feature runs KogenCredo.Check.Warning.TestStartsOsProcess on source text through Credo's own check runner.

  Background:
    Given tests-that-start-programs: the package is compiled

  Scenario: A System.cmd call in an untagged test is reported with its program
    Given tests-that-start-programs: the file "test/shop_test.exs":
      """
      defmodule Shop.BranchTest do
        use ExUnit.Case, async: true

        test "lists branches" do
          assert {_, 0} = System.cmd("git", ["branch"])
        end
      end
      """
    Then tests-that-start-programs: the check reports these starts and no other:
      | code                                          | started |
      | assert {_, 0} = System.cmd("git", ["branch"]) | git     |
    And tests-that-start-programs: every finding message contains each of:
      | test VM |
      | reason  |

  Scenario: Each other start is reported, also aliased, imported, piped and captured
    Given tests-that-start-programs: the file "test/shop_test.exs":
      """
      defmodule Shop.StartsTest do
        use ExUnit.Case, async: true
        use PropCheck

        alias System, as: Sys

        test "shell and ports", %{program_path: program_path} do
          System.shell("printenv HOME")
          :os.cmd(~c"uname -a")
          Port.open({:spawn, "sleep 1"}, [])
          :erlang.open_port({:spawn_executable, "/usr/bin/whoami"}, [])
          System.cmd(program_path, [])
          System.cmd(System.find_executable("elixir"), ["-v"])
        end

        test "second VMs" do
          :peer.start(%{name: :one})
          :peer.start_link(%{name: :two})
          :slave.start(:localhost, :three)
          :slave.start_link(:localhost, :four)
        end

        test "aliased, piped and captured" do
          Sys.cmd("mix", ["help"])
          "hostname" |> System.cmd([])
          Enum.map(["-a"], &System.cmd("arch", [&1]))
          Enum.map([], &System.cmd/2)
        end

        property "digs" do
          System.cmd("dig", [])
        end

        feature "fetches", %{session: _session} do
          System.cmd("curl", [])
        end

        describe "imported" do
          import System, only: [cmd: 2]

          test "imported" do
            cmd("elixir", ["-v"])
          end
        end
      end
      """
    Then tests-that-start-programs: the check reports these starts and no other:
      | code                                                          | started                          |
      | System.shell("printenv HOME")                                 | printenv                         |
      | :os.cmd(~c"uname -a")                                         | uname                            |
      | Port.open({:spawn, "sleep 1"}, [])                            | sleep                            |
      | :erlang.open_port({:spawn_executable, "/usr/bin/whoami"}, []) | whoami                           |
      | System.cmd(program_path, [])                                  | program_path                     |
      | System.cmd(System.find_executable("elixir"), ["-v"])          | System.find_executable("elixir") |
      | :peer.start(%{name: :one})                                    | second Erlang VM                 |
      | :peer.start_link(%{name: :two})                               | second Erlang VM                 |
      | :slave.start(:localhost, :three)                              | second Erlang VM                 |
      | :slave.start_link(:localhost, :four)                          | second Erlang VM                 |
      | Sys.cmd("mix", ["help"])                                      | mix                              |
      | "hostname" \|> System.cmd([])                                 | hostname                         |
      | Enum.map(["-a"], &System.cmd("arch", [&1]))                   | arch                             |
      | Enum.map([], &System.cmd/2)                                   | System.cmd                       |
      | System.cmd("dig", [])                                         | dig                              |
      | System.cmd("curl", [])                                        | curl                             |
      | cmd("elixir", ["-v"])                                         | elixir                           |

  Scenario: Quoted code, text in a string and ports on file descriptors are not starts
    Given tests-that-start-programs: the file "test/shop_test.exs":
      """
      defmodule Shop.QuietTest do
        use ExUnit.Case, async: true

        test "starts nothing" do
          quoted = quote do: System.cmd("git", [])
          text = "System.cmd(\"git\", [])"
          port = Port.open({:fd, 0, 1}, [:binary])
          other = :erlang.open_port({:fd, 0, 1}, [:binary])
          assert {quoted, text, port, other}
        end
      end
      """
    Then tests-that-start-programs: the check reports nothing

  Scenario: A helper named in start_calls is reported only with the setting
    Given tests-that-start-programs: the file "test/shop_test.exs":
      """
      defmodule Shop.ProbeTest do
        use ExUnit.Case, async: true

        alias MyApp.ProbeSupport

        test "aliased" do
          assert ProbeSupport.run!("one")
        end

        describe "imported" do
          import MyApp.ProbeSupport

          test "imported" do
            assert run!("two", timeout: 1)
          end
        end
      end
      """
    And tests-that-start-programs: the setting start_calls names "MyApp.ProbeSupport.run!"
    Then tests-that-start-programs: the check reports these starts and no other:
      | code                            | started |
      | assert ProbeSupport.run!("one") | run!    |
      | assert run!("two", timeout: 1)  | run!    |
    And tests-that-start-programs: without the setting start_calls the check reports nothing

  Scenario: A start in a function of the test module is reported where a block reaches it
    Given tests-that-start-programs: the file "test/shop_test.exs":
      """
      defmodule Shop.DeepTest do
        use ExUnit.Case, async: true

        setup :seed_repo

        test "two functions deep" do
          assert outer() == :ok
        end

        defp outer, do: inner()

        defp inner do
          System.cmd("git", ["init"])
          :ok
        end

        defp seed_repo(_context) do
          System.cmd("git", ["init"])
          :ok
        end

        defp never_called do
          System.cmd("rsync", [])
        end
      end
      """
    Then tests-that-start-programs: the check reports these starts and no other:
      | code                    | started   |
      | setup :seed_repo        | seed_repo |
      | assert outer() == :ok   | outer     |
      | System.cmd("rsync", []) | rsync     |

  Scenario: A function reached by setup or by its atom takes the reason of that place
    Given tests-that-start-programs: the file "test/shop_test.exs":
      """
      defmodule Shop.PlacesTest do
        use ExUnit.Case, async: true

        alias MyApp.ProbeSupport

        describe "tagged setup" do
          @describetag os_process: :os_env
          setup :seed_env

          test "seeded" do
            assert true
          end
        end

        test "untagged probe" do
          assert ProbeSupport.run!(__MODULE__, :child_probe) == :ok
        end

        @tag os_process: :node_state
        test "tagged probe" do
          assert ProbeSupport.run!(__MODULE__, :other_probe) == :ok
        end

        defp seed_env(_context) do
          System.cmd("env", [])
          :ok
        end

        def child_probe, do: System.cmd("git", [])

        def other_probe, do: System.cmd("git", [])
      end
      """
    And tests-that-start-programs: the setting start_calls names "MyApp.ProbeSupport.run!"
    Then tests-that-start-programs: every finding is on the line "assert ProbeSupport.run!(__MODULE__, :child_probe) == :ok" and one names "run!"

  Scenario: Each of the six reasons is accepted on its scope and a tag covers one test only
    Given tests-that-start-programs: the file "test/shop_test.exs":
      """
      defmodule Shop.ModuleReasonTest do
        use ExUnit.Case, async: true

        @moduletag os_process: REASON

        setup_all do
          System.cmd("git", ["init"])
          :ok
        end

        setup do
          System.cmd("git", ["init"])
          :ok
        end

        test "covered by the module" do
          System.cmd("git", ["status"])
        end

        defp never_called, do: System.cmd("git", ["gc"])
      end

      defmodule Shop.ScopedReasonTest do
        use ExUnit.Case, async: true

        describe "covered" do
          @describetag os_process: REASON

          setup do
            System.cmd("git", ["init"])
            :ok
          end

          test "covered by the describe block" do
            System.cmd("git", ["status"])
          end
        end

        @tag os_process: REASON
        test "covered by its tag" do
          System.cmd("git", ["status"])
        end

        test "next" do
          System.cmd("git", ["log"])
        end
      end
      """
    Then tests-that-start-programs: with each of these reasons in place of REASON the check reports only the start on 'System.cmd("git", ["log"])':
      | :restart             |
      | :os_env              |
      | :independent_writers |
      | :packaged_install    |
      | :product_program     |
      | :node_state          |

  Scenario: A bare tag, an unknown atom, a value that is no literal and a comment state no reason
    Given tests-that-start-programs: the file "test/shop_test.exs":
      """
      defmodule Shop.NoReasonTest do
        use ExUnit.Case, async: true

        @reason :restart

        @tag :os_process
        test "bare" do
          System.cmd("bare", [])
        end

        @tag os_process: true
        test "true" do
          System.cmd("yes", [])
        end

        @tag os_process: nil
        test "nil" do
          System.cmd("none", [])
        end

        @tag os_process: :speed
        test "unknown" do
          System.cmd("unknown", [])
        end

        @tag os_process: @reason
        test "not a literal" do
          System.cmd("attribute", [])
        end

        # os_process: :restart, this test needs a restart
        test "comment" do
          System.cmd("comment", [])
        end
      end

      defmodule Shop.BareModuleTest do
        use ExUnit.Case, async: true

        @moduletag :os_process

        setup do
          System.cmd("module", [])
          :ok
        end
      end
      """
    Then tests-that-start-programs: the check reports these starts and no other:
      | code                        | started   |
      | System.cmd("bare", [])      | bare      |
      | System.cmd("yes", [])       | yes       |
      | System.cmd("none", [])      | none      |
      | System.cmd("unknown", [])   | unknown   |
      | System.cmd("attribute", []) | attribute |
      | System.cmd("comment", [])   | comment   |
      | System.cmd("module", [])    | module    |

  Scenario: A test file that starts nothing has no finding
    Given tests-that-start-programs: the file "test/shop_test.exs":
      """
      defmodule Shop.TotalTest do
        use ExUnit.Case, async: true

        setup :build_cart

        test "totals", %{cart: cart} do
          assert total(cart) == 3
        end

        defp build_cart(_context), do: %{cart: [1, 2]}

        defp total(cart), do: Enum.sum(cart)
      end
      """
    Then tests-that-start-programs: the check reports nothing

  Scenario: Only files ending in _test.exs are read
    Given tests-that-start-programs: the file "test/shop_test.exs":
      """
      defmodule Shop.Branches do
        def list, do: System.cmd("git", ["branch"])
      end
      """
    Then tests-that-start-programs: the same source is reported or not by its file name:
      | file                 | findings |
      | test/shop_test.exs   | 1        |
      | lib/shop/branches.ex | 0        |
      | test/support/shop.ex | 0        |
      | test/test_helper.exs | 0        |

  Scenario: The documentation and the published files name the check
    Then tests-that-start-programs: the check has the category "warning" and its documentation contains each of:
      | start_calls          |
      | :restart             |
      | :os_env              |
      | :independent_writers |
      | :packaged_install    |
      | :product_program     |
      | :node_state          |
      | review               |
      | shared               |
      | case templates       |
      | support modules      |
      | test_helper.exs      |
      | product code         |
      | dynamic              |
      | silence              |
    And tests-that-start-programs: "docs/checks.md" contains "These 41 checks are explicitly enabled"
    And tests-that-start-programs: "docs/checks.md" has a row of the check
    And tests-that-start-programs: ".credo.example.exs" contains "{KogenCredo.Check.Warning.TestStartsOsProcess,"
    And tests-that-start-programs: "docs/checks.md" or ".credo.example.exs" contains "start_calls:"
    And tests-that-start-programs: "docs/configuration.md" contains the whole text of ".credo.example.exs"
    And tests-that-start-programs: "CHANGELOG.md" between "## Unreleased" and "## 0.1.0" contains "TestStartsOsProcess"
