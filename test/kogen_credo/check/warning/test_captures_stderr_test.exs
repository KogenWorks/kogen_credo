defmodule KogenCredo.Check.Warning.TestCapturesStderrTest do
  use Credo.Test.Case, async: true

  alias KogenCredo.Check.Warning.TestCapturesStderr

  defp run(source, filename \\ "test/sample_test.exs") do
    source
    |> to_source_file(filename)
    |> run_check(TestCapturesStderr, [])
  end

  defp lines(source, filename \\ "test/sample_test.exs") do
    source
    |> run(filename)
    |> Enum.map(& &1.line_no)
  end

  describe "reported stderr captures" do
    test "reports ExUnit.CaptureIO.with_io(:stderr, ...) in a test/support helper" do
      source = """
      defmodule Shop.RuntimeFixture do
        def mix(task) do
          ExUnit.CaptureIO.with_io(fn ->
            ExUnit.CaptureIO.with_io(:stderr, task)
          end)
        end
      end
      """

      assert [issue] = run(source, "test/support/runtime_fixture.ex")
      assert issue.line_no == 4
      assert issue.trigger == "with_io"
      assert issue.message =~ "`ExUnit.CaptureIO.with_io(:stderr, ...)`"
      assert issue.message =~ ":standard_error"
    end

    test "reports capture_io and with_io with :stderr or :standard_error across call forms" do
      source = """
      defmodule Shop.CaptureTest do
        use ExUnit.Case, async: true
        alias ExUnit.CaptureIO, as: CIO
        import ExUnit.CaptureIO

        test "forms" do
          ExUnit.CaptureIO.capture_io(:stderr, fn -> :ok end)
          ExUnit.CaptureIO.capture_io(:standard_error, "in", fn -> :ok end)
          CIO.with_io(:stderr, fn -> :ok end)
          CIO.with_io(:standard_error, [encoding: :latin1], fn -> :ok end)
          capture_io(:stderr, fn -> :ok end)
          with_io(:standard_error, fn -> :ok end)
          :stderr |> capture_io(fn -> :ok end)
          :standard_error |> ExUnit.CaptureIO.with_io("in", fn -> :ok end)
          _ = &ExUnit.CaptureIO.capture_io(:stderr, &1)
        end
      end
      """

      assert lines(source) == [7, 8, 9, 10, 11, 12, 13, 14, 15]
    end

    test "reports async tests with a group, dynamic async, or undeclared template without async" do
      for use_line <- [
            "use ExUnit.Case, async: true, group: :stderr",
            "use ExUnit.Case, async: @async",
            "use ExUnit.Case, opts",
            "use Shop.DataCase, async: true",
            "use Shop.DataCase, async: true, group: :db",
            "use Shop.DataCase",
            "use Shop.Fixtures, async: false",
            "use Shop.DataCase.Helpers, async: false"
          ] do
        source = """
        defmodule Shop.SampleTest do
          #{use_line}
          test "captures", do: ExUnit.CaptureIO.capture_io(:stderr, fn -> :ok end)
        end
        """

        assert {^use_line, [_]} = {use_line, run(source)}
      end
    end

    test "always reports files under test/support, even with async: false" do
      source = """
      defmodule Shop.SupportCase do
        use ExUnit.Case, async: false
        def capture(fun), do: ExUnit.CaptureIO.capture_io(:stderr, fun)
      end
      """

      for path <- ["test/support/helper.ex", "apps/web/test/support/a/helper.ex"] do
        assert lines(source, path) == [3]
      end
    end

    test "reports helper modules, nested modules and top-level calls in test files" do
      source = """
      ExUnit.CaptureIO.capture_io(:stderr, fn -> :ok end)

      defmodule Shop.SerialTest do
        use ExUnit.Case, async: false
        alias ExUnit.CaptureIO

        defmodule NestedHelper do
          def capture(fun), do: CaptureIO.with_io(:stderr, fun)
        end

        test "safe" do
          CaptureIO.capture_io(:stderr, fn -> :ok end)
        end
      end

      defmodule Shop.TopHelper do
        def capture(fun), do: ExUnit.CaptureIO.capture_io(:standard_error, fun)
      end
      """

      assert lines(source) == [1, 8, 17]
    end

    test "ignores a use inside a function body" do
      source = """
      defmodule Shop.FakeSerial do
        def fake do
          use ExUnit.Case, async: false
          ExUnit.CaptureIO.capture_io(:stderr, fn -> :ok end)
        end
      end
      """

      assert lines(source) == [4]
    end
  end

  describe "safe captures and non-matches" do
    test "does not report serial test modules using ExUnit.Case or a *Case template" do
      for use_line <- [
            "use ExUnit.Case, async: false",
            "use ExUnit.Case",
            "use ExUnit.Case, parameterize: [%{a: 1}]",
            "use Credo.Test.Case, async: false",
            "use Shop.DataCase, async: false",
            "alias ExUnit.Case, as: C\n  use C, async: false",
            "alias Shop.DataCase, as: DC\n  use DC, async: false"
          ] do
        source = """
        defmodule Shop.SerialTest do
          #{use_line}
          import ExUnit.CaptureIO

          test "captures stderr" do
            capture_io(:stderr, fn -> :ok end)
            ExUnit.CaptureIO.with_io(:standard_error, fn -> :ok end)
          end
        end
        """

        assert {^use_line, []} = {use_line, run(source)}
      end
    end

    test "does not report process-local stdio captures" do
      source = """
      defmodule Shop.StdioTest do
        use ExUnit.Case, async: true
        import ExUnit.CaptureIO

        test "process-local captures" do
          capture_io(fn -> :ok end)
          capture_io("input", fn -> :ok end)
          capture_io([input: "in"], fn -> :ok end)
          capture_io(:stdio, fn -> :ok end)
          capture_io(:standard_io, fn -> :ok end)
          capture_io(self(), fn -> :ok end)
          with_io(fn -> :ok end)
          ExUnit.CaptureIO.with_io(:stdio, fn -> :ok end)
          ExUnit.CaptureIO.with_io(:standard_io, "in", fn -> :ok end)
        end
      end
      """

      assert run(source) == []
      assert run(source, "test/support/stdio_helper.ex") == []
    end

    test "respects lexical imports, aliases, local shadowing, quotes and file scope" do
      source = """
      defmodule Shop.LookalikeTest do
        use ExUnit.Case, async: true
        alias Shop.CaptureIO
        import ExUnit.CaptureIO, only: [capture_io: 2]

        defp with_io(:stderr, fun), do: fun.()

        test "lookalikes" do
          CaptureIO.capture_io(:stderr, fn -> :ok end)
          with_io(:stderr, fn -> :ok end)
          capture_io(:stderr, "in", fn -> :ok end)
          quote do: ExUnit.CaptureIO.capture_io(:stderr, fn -> :ok end)
          assert "ExUnit.CaptureIO.with_io(:stderr, fn -> :ok end)" != ""
          device = :stderr
          ExUnit.CaptureIO.capture_io(device, fn -> :ok end)
          _ = &ExUnit.CaptureIO.capture_io/2
        end
      end
      """

      assert run(source) == []

      unimported = """
      defmodule Shop.UnimportedTest do
        use ExUnit.Case, async: true
        test "unimported", do: capture_io(:stderr, fn -> :ok end)
      end
      """

      assert run(unimported) == []

      non_test = """
      defmodule Shop.LibHelper do
        def run(fun), do: ExUnit.CaptureIO.with_io(:stderr, fun)
      end
      """

      assert run(non_test, "lib/shop/lib_helper.ex") == []
      assert run(non_test, "spec/spec_test.exs") == []
    end

    test "respects import except and lexical alias/import scope between functions" do
      source = """
      defmodule Shop.LexicalTest do
        use ExUnit.Case, async: true
        import ExUnit.CaptureIO, except: [capture_io: 2]

        def a do
          alias ExUnit.CaptureIO, as: C
          C.capture_io(:stderr, fn -> :ok end)
        end

        def b do
          capture_io(:stderr, fn -> :ok end)
          C.capture_io(:stderr, fn -> :ok end)
        end

        def c do
          import ExUnit.CaptureIO
          capture_io(:stderr, fn -> :ok end)
        end

        def d do
          capture_io(:stderr, fn -> :ok end)
        end
      end
      """

      assert lines(source) == [7, 17]
    end

    test "analyzes uncompiled module names without creating atoms" do
      unique = "ZzStderrCheck#{System.unique_integer([:positive])}"

      source = """
      defmodule #{unique}.SampleTest do
        use #{unique}.DataCase, async: false
        alias #{unique}.CaptureIO
        test "x", do: CaptureIO.capture_io(:stderr, fn -> :ok end)
      end
      """

      assert run(source) == []

      for suffix <- ["DataCase", "CaptureIO"] do
        assert_raise ArgumentError, fn ->
          String.to_existing_atom("Elixir.#{unique}.#{suffix}")
        end
      end
    end
  end
end
