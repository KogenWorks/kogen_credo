defmodule KogenCredo.Check.Warning.BroadRescueTest do
  use Credo.Test.Case, async: true

  alias KogenCredo.Check.Warning.BroadRescue

  defp run(source, filename \\ "lib/app/a.ex", params \\ []) do
    source
    |> to_source_file(filename)
    |> run_check(BroadRescue, params)
  end

  defp try_with(rescue_clauses) do
    """
    defmodule A do
      def f do
        try do
          work()
        rescue
    #{rescue_clauses}
        end
      end
    end
    """
  end

  describe "positives" do
    test "rescue _" do
      [issue] = run(try_with("      _ -> :error"))
      assert issue.message =~ "Broad `rescue`"
    end

    test "rescue with a bare variable" do
      assert [_] = run(try_with("      e -> {:error, :failed}"))
    end

    test "rescue e in Exception, RuntimeError and ErlangError" do
      assert [_] = run(try_with("      e in Exception -> {:error, :failed}"))
      assert [_] = run(try_with("      e in [RuntimeError] -> {:error, :failed}"))
      assert [_] = run(try_with("      e in [ErlangError, File.Error] -> {:error, :failed}"))
    end

    test "catch with variable kind and reason" do
      source = """
      defmodule A do
        def f do
          work()
        catch
          kind, reason -> {:failed, kind}
        end
      end
      """

      assert [issue] = run(source)
      assert issue.message =~ "Broad `catch`"
    end

    test "implicit try in def body" do
      source = """
      defmodule A do
        def f do
          work()
        rescue
          _ -> nil
        end
      end
      """

      assert [_] = run(source)
    end

    test "aliased broad exception is resolved" do
      source = """
      defmodule A do
        alias RuntimeError, as: RE
        def f do
          work()
        rescue
          e in RE -> {:error, :failed}
        end
      end
      """

      assert [_] = run(source)
    end
  end

  describe "clauses that keep the error" do
    @kept [
      "      e -> {:error, e}",
      "      e -> Logger.error(Exception.message(e))",
      "      e -> Logger.error(\"failed: \#{inspect(e)}\")",
      "      e in Exception -> e.message",
      "      e ->\n        e = Exception.message(e)\n        {:error, e}",
      "      e ->\n        cond do\n          is_exception(e, File.Error) -> :gone\n          true -> :error\n        end",
      "      e ->\n        case fetch() do\n          ^e -> :same\n          _ -> :other\n        end",
      "      e ->\n        with {:ok, v} <- fetch() do\n          v\n        else\n          _ -> e\n        end",
      "      e ->\n        for e <- items(), into: e, do: e",
      "      e ->\n        Enum.map(items(), fn e -> e end)\n        e",
      "      e ->\n        receive do\n          :go -> :ok\n        after\n          e.timeout -> :late\n        end",
      "      _ -> Logger.error(Exception.format_stacktrace(__STACKTRACE__))"
    ]

    test "a use of the exception or of __STACKTRACE__ is not reported" do
      for clause <- @kept do
        assert run(try_with(clause)) == [], clause
      end
    end

    test "report_kept_errors reports them with the re-raise message" do
      for clause <- @kept do
        assert [issue] = run(try_with(clause), "lib/a.ex", report_kept_errors: true), clause
        assert issue.message =~ "without re-raise swallows bugs"
      end
    end

    test "the reason of a catch keeps the error" do
      source = """
      defmodule A do
        def f do
          work()
        catch
          kind, reason -> {:error, {kind, reason}}
          _, reason -> {:error, reason}
        end
      end
      """

      assert run(source) == []
    end
  end

  describe "clauses that lose the error" do
    @lost [
      "      _ -> nil",
      "      _error -> true",
      "      e in Exception -> :error",
      "      e -> Logger.error(\"the import failed\")",
      "      e -> @e",
      "      e ->\n        e = 1\n        e",
      "      e ->\n        {:ok, e} = fetch()\n        e",
      "      e -> Enum.map([1, 2], fn e -> e + 1 end)",
      "      e -> for e <- items(), do: e",
      "      e ->\n        with {:ok, e} <- fetch(), do: e",
      "      e ->\n        case fetch() do\n          {:ok, e} when is_binary(e) -> e\n          _ -> nil\n        end",
      "      e -> match?({:error, e}, fetch())"
    ]

    test "a dropped or rebound exception is reported as lost" do
      for clause <- @lost, params <- [[], [report_kept_errors: true]] do
        assert [issue] = run(try_with(clause), "lib/a.ex", params), clause
        assert issue.message =~ "Broad `rescue` loses the error"
        assert issue.message =~ "the exception is neither logged, returned nor raised"
      end
    end

    test "using only the kind of a catch, or nothing, is reported as lost" do
      source = """
      defmodule A do
        def f do
          work()
        catch
          kind, _reason -> {:error, kind}
          kind, reason -> {:error, kind}
          _, _ -> nil
        end
      end
      """

      issues = run(source)

      assert Enum.map(issues, & &1.line_no) == [5, 6, 7]
      assert Enum.all?(issues, &(&1.message =~ "Broad `catch` loses the error"))
    end
  end

  describe "negatives and lookalikes" do
    test "narrow rescue passes" do
      "      e in [File.Error] -> {:error, e}\n      e in Jason.DecodeError -> {:error, e}"
      |> try_with()
      |> run()
      |> refute_issues()
    end

    test "broad rescue that re-raises passes" do
      "      e ->\n        Logger.error(\"x\")\n        reraise e, __STACKTRACE__"
      |> try_with()
      |> run()
      |> refute_issues()
    end

    test "catch with a fixed kind passes" do
      source = """
      defmodule A do
        def f do
          work()
        catch
          :exit, _ -> :stopped
          value -> value
        end
      end
      """

      source
      |> run()
      |> refute_issues()
    end

    test "a local module named like a broad one is not Elixir's" do
      source = """
      defmodule A do
        alias MyApp.Exception
        def f do
          work()
        rescue
          e in Exception -> {:error, e}
        end
      end
      """

      source
      |> run()
      |> refute_issues()
    end
  end

  describe "params and scope" do
    test "broad_exceptions can be extended" do
      source = try_with("      e in [ArgumentError] -> {:error, :failed}")
      assert [_] = run(source, "lib/a.ex", broad_exceptions: [ArgumentError])
    end

    test "tests are skipped by default but can be included" do
      source = try_with("      _ -> :error")

      source
      |> run("test/a_test.exs")
      |> refute_issues()

      assert [_] = run(source, "test/a_test.exs", included_paths: ["test/"])
    end

    test "excluded_paths skip a boundary module" do
      "      _ -> :error"
      |> try_with()
      |> run("lib/app/boundary/x.ex", excluded_paths: ["lib/app/boundary"])
      |> refute_issues()
    end
  end
end
