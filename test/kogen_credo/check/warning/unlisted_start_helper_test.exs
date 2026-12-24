defmodule KogenCredo.Check.Warning.UnlistedStartHelperTest do
  use Credo.Test.Case, async: true

  alias KogenCredo.Check.Warning.UnlistedStartHelper

  @probe """
  defmodule Shop.Probe do
    def boot!(fun), do: :peer.start(%{})
  end
  """

  defp run(source, params \\ [], filename \\ "test/support/probe.ex") do
    source
    |> to_source_file(filename)
    |> run_check(UnlistedStartHelper, params)
  end

  defp run_module(body, params \\ []) do
    run(
      """
      defmodule Shop.Probe do
      #{body}
      end
      """,
      params
    )
  end

  # The full name each finding reports, with its line, in source order.
  defp reported(issues) do
    issues
    |> Enum.sort_by(& &1.line_no)
    |> Enum.map(fn %{line_no: line, message: message} ->
      [_, name, _] = String.split(message, "`", parts: 3)
      {line, name}
    end)
  end

  defp names(issues) do
    issues
    |> reported()
    |> Enum.map(fn {_, name} -> name end)
  end

  describe "second VM starts" do
    test "reports a :peer.start helper and says the repair" do
      assert [issue] = run(@probe)
      assert issue.line_no == 2
      assert issue.trigger == "boot!"

      assert issue.message ==
               "`Shop.Probe.boot!` starts a second Erlang VM and is not listed. Add it to " <>
                 "`start_calls` of this check and of `TestStartsOsProcess`, or remove the start."
    end

    test "does not report a listed helper" do
      assert run(@probe, start_calls: ["Shop.Probe.boot!"]) == []
    end

    test "reports each call, aliased, imported, piped and captured" do
      issues =
        run_module("""
          alias System, as: Sys
          alias :peer, as: Peer
          import :slave, only: [start: 2]
          import System, only: [cmd: 2, find_executable: 1]

          def peer_link, do: :peer.start_link(%{})
          def slave_link, do: :slave.start_link(:localhost, :two)
          def aliased, do: Sys.cmd("erl", [])
          def imported_slave, do: start(:localhost, :one)
          def imported_cmd, do: cmd("iex", [])
          def imported_find, do: Sys.cmd(find_executable("mix"), [])
          def piped, do: %{} |> :peer.start()
          def piped_find, do: "erl" |> Sys.find_executable() |> Sys.cmd([])
          def captured, do: &:peer.start/1
          def captured_import, do: &start/2
        """)

      assert names(issues) == [
               "Shop.Probe.peer_link",
               "Shop.Probe.slave_link",
               "Shop.Probe.aliased",
               "Shop.Probe.imported_slave",
               "Shop.Probe.imported_cmd",
               "Shop.Probe.imported_find",
               "Shop.Probe.piped",
               "Shop.Probe.piped_find",
               "Shop.Probe.captured",
               "Shop.Probe.captured_import"
             ]
    end

    test "reports System.cmd and ports on elixir, mix, erl or iex" do
      issues =
        run_module("""
          def mix, do: System.cmd("mix", ["test"])
          def sigil, do: System.cmd(~s(elixir), [])
          def found, do: Port.open({:spawn_executable, System.find_executable("elixir")}, [])
          def named, do: Port.open({:spawn_executable, "iex"}, [])
          def erlang, do: :erlang.open_port({:spawn_executable, ~c"erl"}, [])
        """)

      assert names(issues) == [
               "Shop.Probe.mix",
               "Shop.Probe.sigil",
               "Shop.Probe.found",
               "Shop.Probe.named",
               "Shop.Probe.erlang"
             ]
    end
  end

  describe "functions of the module" do
    test "reports each public function that reaches a start" do
      issues =
        run_module("""
          def boot!, do: spawn_node()
          def again, do: boot!()
          def each(names), do: Enum.map(names, &start_one/1)
          def full_name, do: Shop.Probe.boot!()
          def own_module, do: __MODULE__.boot!()
          def defaults, do: with_options()
          def idle, do: :ok

          defp spawn_node, do: :peer.start(%{})
          defp start_one(name), do: :slave.start(:localhost, name)
          defp with_options(options \\\\ %{}), do: :peer.start(options)
        """)

      assert names(issues) == [
               "Shop.Probe.boot!",
               "Shop.Probe.again",
               "Shop.Probe.each",
               "Shop.Probe.full_name",
               "Shop.Probe.own_module",
               "Shop.Probe.defaults"
             ]
    end

    test "listing one function does not cover another that calls it" do
      issues =
        run_module(
          """
            def boot!, do: :peer.start(%{})
            def again, do: boot!()
          """,
          start_calls: ["Shop.Probe.boot!"]
        )

      assert names(issues) == ["Shop.Probe.again"]
    end

    test "gives one finding per name, on the first def of it that starts" do
      issues =
        run_module("""
          def boot!(:none), do: :ok
          def boot!(:one), do: :peer.start(%{})
          def boot!(_), do: :peer.start_link(%{})
          def boot!(name, options), do: :slave.start(name, options)
        """)

      assert reported(issues) == [{3, "Shop.Probe.boot!"}]
    end

    test "reads each module on its own and names a nested one in full" do
      issues =
        run("""
        defmodule Shop.Outer do
          def outer, do: Shop.Outer.Inner.boot!()

          defmodule Inner do
            def boot!, do: :peer.start(%{})
          end
        end

        defmodule :shop_probe do
          def boot!, do: :peer.start(%{})
          def again, do: __MODULE__.boot!()
        end
        """)

      assert names(issues) == [
               "Shop.Outer.Inner.boot!",
               ":shop_probe.boot!",
               ":shop_probe.again"
             ]
    end

    test "does not report macros, delegates, dynamic calls or unnamed modules" do
      assert run("""
             defmodule Shop.Probe do
               defmacro boot, do: :peer.start(%{})
               defdelegate start(options), to: :peer
               def applied, do: apply(__MODULE__, :hidden, [])
               defp hidden, do: :peer.start(%{})

               defimpl String.Chars, for: Shop.Probe do
                 def to_string(_), do: :peer.start(%{})
               end
             end

             defmodule Module.concat(Shop, Dynamic) do
               def boot!, do: :peer.start(%{})

               defmodule Inner do
                 def boot!, do: :peer.start(%{})
               end
             end
             """) == []
    end
  end

  test "does not report other programs, held programs, command lines, quoted code or strings" do
    assert run_module("""
             def branches, do: System.cmd("git", ["branch"])
             def shell, do: System.cmd("sh", ["-c", "mix test"])
             def by_path, do: System.cmd("/usr/bin/mix", ["test"])
             def held(program), do: System.cmd(program, ["test"])
             def built(suffix), do: System.cmd("mix\#{suffix}", [])
             def line, do: Port.open({:spawn, "mix test"}, [])
             def one_word, do: :erlang.open_port({:spawn, "erl"}, [])
             def system_shell, do: System.shell("mix test")
             def command, do: "mix test"
             def quoted, do: quote(do: :peer.start(%{}))
             def other_module(fun), do: Shop.Cluster.boot!(fun)
             def capture_without_program, do: &System.cmd/2
           """) == []
  end

  test "reads only files under a test/support folder" do
    for filename <- ["test/support/a/probe.ex", "apps/shop/test/support/probe_test.exs"] do
      assert [_] = run(@probe, [], filename)
    end

    for filename <- ["lib/shop/probe.ex", "lib/support/probe.ex", "test/supportive/probe.ex"] do
      assert run(@probe, [], filename) == []
    end
  end

  test "no tag or comment silences a finding" do
    issues =
      run_module("""
        @moduletag os_process: :restart

        # os_process: :restart
        @tag os_process: :restart
        def boot!, do: :peer.start(%{})
      """)

    assert names(issues) == ["Shop.Probe.boot!"]
  end

  test "rejects a mistyped start_calls" do
    source_file = to_source_file(@probe, "test/support/probe.ex")

    assert_raise ArgumentError, fn ->
      UnlistedStartHelper.run(source_file, start_calls: "Shop.Probe.boot!")
    end
  end
end
