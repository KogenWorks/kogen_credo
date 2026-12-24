defmodule KogenCredo.Check.Warning.TestStartsOsProcessTest do
  use Credo.Test.Case, async: true

  alias KogenCredo.Check.Warning.TestStartsOsProcess

  @helper [start_calls: ["MyApp.ProbeSupport.run!"]]
  @reasons [
    ":restart",
    ":os_env",
    ":independent_writers",
    ":packaged_install",
    ":product_program",
    ":node_state"
  ]

  defp run(source, params, filename \\ "test/shop_test.exs") do
    source
    |> to_source_file(filename)
    |> run_check(TestStartsOsProcess, params)
  end

  defp run_module(body, params \\ []) do
    run(
      """
      defmodule Shop.StartTest do
        use ExUnit.Case, async: true
        alias MyApp.ProbeSupport
      #{body}
      end
      """,
      params
    )
  end

  defp run_code(code, params \\ []) do
    run_module(
      """
        test "starts", %{program: program, command: command} do
          #{code}
        end
      """,
      params
    )
  end

  # The trimmed source line of each finding, in source order.
  defp reported(source, params \\ []) do
    lines = String.split(source, "\n")

    source
    |> run(params)
    |> Enum.map(& &1.line_no)
    |> Enum.sort()
    |> Enum.map(fn line ->
      lines
      |> Enum.at(line - 1)
      |> String.trim()
    end)
  end

  # What each finding says before the common advice.
  defp subjects(issues) do
    issues
    |> Enum.map(fn %{message: message} ->
      message
      |> String.split(" without a stated reason.")
      |> hd()
    end)
    |> Enum.sort()
  end

  describe "start calls" do
    test "names the program of each listed call" do
      expected = [
        {~S|System.cmd("git", ["branch"])|, "Starts `git`"},
        {~S|System.shell("printenv HOME")|, "Starts `printenv`"},
        {~S|System.shell("git log #{command}")|, "Starts `git`"},
        {~S|System.shell(~s"git log #{command}")|, "Starts `git`"},
        {~S|:os.cmd(~c"git log #{command}")|, "Starts `git`"},
        {~S|:os.cmd(~c"git#{command}")|, ~S|Starts `~c"git#{command}"`|},
        {~S|:os.cmd(~c"uname -a")|, "Starts `uname`"},
        {~S|:os.cmd('uname -a')|, "Starts `uname`"},
        {~S|:os.cmd(command)|, "Starts `command`"},
        {~S|Port.open({:spawn, "sleep 1"}, [])|, "Starts `sleep`"},
        {~S|Port.open({:spawn_executable, "/usr/bin/whoami"}, [])|, "Starts `/usr/bin/whoami`"},
        {~S|:erlang.open_port({:spawn_driver, "drive me"}, [])|, "Starts `drive`"},
        {~S|:erlang.open_port(command, [])|, "Starts `command`"},
        {~S|System.cmd(program, [])|, "Starts `program`"},
        {~S|System.cmd(System.find_executable("elixir"), [])|,
         ~S|Starts `System.find_executable("elixir")`|},
        {~S|:peer.start(%{})|, "Starts a second Erlang VM"},
        {~S|:peer.start_link()|, "Starts a second Erlang VM"},
        {~S|:slave.start(:localhost, :one)|, "Starts a second Erlang VM"},
        {~S|:slave.start_link(:localhost, :two)|, "Starts a second Erlang VM"}
      ]

      for {code, subject} <- expected do
        assert subjects(run_code(code)) == [subject], code
      end
    end

    test "reads aliased, imported, piped and captured calls" do
      expected = [
        {~S|alias System, as: Sys
            Sys.cmd("mix", [])|, "Starts `mix`"},
        {~S|import System, only: [cmd: 2]
            cmd("elixir", [])|, "Starts `elixir`"},
        {~S|import Port
            open({:spawn, "cat"}, [])|, "Starts `cat`"},
        {~S/"hostname" |> System.cmd([])/, "Starts `hostname`"},
        {~S|Enum.map([], &System.cmd("arch", [&1]))|, "Starts `arch`"},
        {~S|Enum.map([], &System.cmd(&1, []))|, "Starts `System.cmd`"},
        {~S|Enum.map([], &System.cmd/2)|, "Starts `System.cmd`"},
        {~S|import System
            Enum.map([], &shell/1)|, "Starts `shell`"}
      ]

      for {code, subject} <- expected do
        assert subjects(run_code(code)) == [subject], code
      end
    end

    test "ignores quoted code, strings, file descriptors and other functions" do
      for code <- [
            ~S|quote do: System.cmd("git", [])|,
            ~S|assert "System.cmd(\"git\", [])"|,
            ~S|Port.open({:fd, 0, 1}, [:binary])|,
            ~S|:erlang.open_port({:fd, 0, 1}, [])|,
            ~S|System.find_executable("git")|,
            ~S|cmd("git", [])|,
            ~S|import System, except: [cmd: 2]
               cmd("git", [])|
          ] do
        assert run_code(code) == [], code
      end
    end

    test "does not read a typespec as a call" do
      source = """
        @spec run() :: :os.cmd()
        def run, do: :ok
      """

      assert run_module(source) == []
    end
  end

  describe "start_calls" do
    test "counts a listed helper, aliased, imported and captured, only with the setting" do
      for code <- [
            ~S|ProbeSupport.run!("one")|,
            ~S|MyApp.ProbeSupport.run!()|,
            ~S/"one" |> ProbeSupport.run!()/,
            ~S|Enum.map([], &ProbeSupport.run!/1)|,
            ~S|import MyApp.ProbeSupport
               run!("two", timeout: 1)|
          ] do
        assert subjects(run_code(code, @helper)) == [
                 "Calls `MyApp.ProbeSupport.run!`, which starts a VM or a program,"
               ],
               code

        assert run_code(code) == [], code
      end
    end

    test "reports the helper and the function passed to it as an argument" do
      source = """
        test "probes" do
          ProbeSupport.run!(__MODULE__, :child_probe)
        end

        def child_probe, do: System.cmd("git", [])
      """

      issues = run_module(source, @helper)

      assert Enum.map(issues, & &1.line_no) == [5, 5]

      assert subjects(issues) == [
               "Calls `MyApp.ProbeSupport.run!`, which starts a VM or a program,",
               "Calls `child_probe`, which holds a start,"
             ]
    end

    test "does not count a name inside a list, tuple or option" do
      source = """
      defmodule Shop.StartTest do
        use ExUnit.Case, async: true

        test "probes" do
          MyApp.ProbeSupport.run!([:child_probe], {:child_probe}, name: :child_probe)
        end

        def child_probe, do: System.cmd("git", [])
      end
      """

      assert reported(source, @helper) == [
               "MyApp.ProbeSupport.run!([:child_probe], {:child_probe}, name: :child_probe)",
               ~S|def child_probe, do: System.cmd("git", [])|
             ]
    end

    test "raises on a value that is no list of strings" do
      source_file = to_source_file("", "test/shop_test.exs")

      assert_raise ArgumentError, ~r/start_calls/, fn ->
        TestStartsOsProcess.run(source_file, start_calls: "MyApp.ProbeSupport.run!")
      end
    end
  end

  describe "functions of the test module" do
    test "reports the calls in blocks and the starts no block reaches" do
      source = """
      defmodule Shop.DeepTest do
        use ExUnit.Case, async: true

        setup :seed_repo
        setup_all [:seed_all, {__MODULE__, :seed_named}]

        test "two functions deep" do
          assert outer() == :ok
          assert __MODULE__.outer() == :ok
          assert Shop.DeepTest.outer() == :ok
          assert Enum.map([], &inner/1)
          assert defaulted()
        end

        defp outer, do: inner(1)

        defp inner(_), do: System.cmd("git", ["init"])

        def defaulted(first \\\\ 1, second \\\\ 2), do: System.cmd("git", [first, second])

        defp seed_repo(_), do: System.cmd("git", ["init"])
        defp seed_all(_), do: System.cmd("git", ["init"])
        def seed_named(_), do: System.cmd("git", ["init"])

        defp never_called, do: also_never_called()
        defp also_never_called, do: System.cmd("rsync", [])
      end
      """

      assert reported(source) == [
               "setup :seed_repo",
               "setup_all [:seed_all, {__MODULE__, :seed_named}]",
               "setup_all [:seed_all, {__MODULE__, :seed_named}]",
               "assert outer() == :ok",
               "assert __MODULE__.outer() == :ok",
               "assert Shop.DeepTest.outer() == :ok",
               "assert Enum.map([], &inner/1)",
               "assert defaulted()",
               ~S|defp also_never_called, do: System.cmd("rsync", [])|
             ]
    end

    test "ends on functions that call each other" do
      source = """
        test "loops" do
          first()
        end

        defp first, do: second()
        defp second, do: first() && System.cmd("git", [])
      """

      assert subjects(run_module(source)) == ["Calls `first`, which holds a start,"]
    end

    test "reads each module on its own" do
      source = """
      defmodule Shop.OuterTest do
        use ExUnit.Case, async: true

        @moduletag os_process: :restart

        defmodule Helper do
          def start, do: System.cmd("git", ["init"])
        end

        test "outer" do
          Helper.start()
        end
      end
      """

      assert reported(source) == [~S|def start, do: System.cmd("git", ["init"])|]
    end
  end

  describe "reasons" do
    test "accepts each reason on a tag, a describe block and the module" do
      for reason <- @reasons do
        source = """
          describe "covered" do
            setup do
              System.cmd("git", [])
            end

            test "one" do
              seed()
            end

            @describetag os_process: #{reason}
          end

          @tag os_process: #{reason}
          property "two" do
            System.cmd("git", [])
          end

          defp seed, do: System.cmd("git", [])
        """

        assert run_module(source) == [], reason
        assert run_module("@moduletag os_process: #{reason}\n" <> source) == [], reason
      end
    end

    test "gives a tag to one test only and never to a setup" do
      source = """
      defmodule Shop.TagTest do
        use ExUnit.Case, async: true

        @tag os_process: :restart
        setup do
          System.cmd("setup", [])
        end

        test "tagged" do
          System.cmd("tagged", [])
        end

        test "next" do
          System.cmd("next", [])
        end
      end
      """

      assert reported(source) == [~S|System.cmd("setup", [])|, ~S|System.cmd("next", [])|]
    end

    test "lets the innermost stated value win, also when it states no reason" do
      source = """
      defmodule Shop.InnerTest do
        use ExUnit.Case, async: true

        @moduletag os_process: :restart

        describe "cleared" do
          @describetag os_process: false

          test "describe wins" do
            System.cmd("describe", [])
          end

          @tag os_process: :os_env
          test "tag wins" do
            System.cmd("tag", [])
          end
        end

        @tag :os_process
        test "bare tag wins" do
          System.cmd("bare", [])
        end

        @tag timeout: 1
        test "other tags state nothing" do
          System.cmd("other", [])
        end
      end
      """

      assert reported(source) == [~S|System.cmd("describe", [])|, ~S|System.cmd("bare", [])|]
    end

    test "takes no reason from a value that is no accepted literal or from a comment" do
      for value <- ["true", "nil", ":speed", "@reason", "reason()", ~S|"restart"|] do
        source = """
          # os_process: :restart
          @tag os_process: #{value}
          test "starts" do
            System.cmd("git", [])
          end
        """

        assert length(run_module(source)) == 1, value
      end
    end
  end

  describe "files" do
    test "reads only files ending in _test.exs" do
      source = """
      defmodule Shop.Branches do
        def list, do: System.cmd("git", ["branch"])
      end
      """

      assert length(run(source, [], "apps/shop/specs/branches_test.exs")) == 1

      for filename <- ["lib/shop/branches.ex", "test/support/shop.ex", "test/test_helper.exs"] do
        assert run(source, [], filename) == [], filename
      end
    end

    test "has no finding in a file that starts nothing" do
      assert run_module("""
               setup :build

               test "totals", %{cart: cart} do
                 assert total(cart) == 3
               end

               defp build(_), do: %{cart: [1, 2]}
               defp total(cart), do: Enum.sum(cart)
             """) == []
    end
  end
end
