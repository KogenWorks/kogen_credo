defmodule KogenCredo.Check.Warning.TestCapturesStderrTest do
  use Credo.Test.Case, async: true

  alias KogenCredo.Check.Warning.TestCapturesStderr

  defp run(source, filename \\ "test/shop_test.exs") do
    source
    |> to_source_file(filename)
    |> run_check(TestCapturesStderr, [])
  end

  describe "reported forms" do
    test "reports capture_io and with_io arity 2 and 3 on :stderr and :standard_error" do
      source = """
      defmodule Shop.Helper do
        use ExUnit.Case, async: false
        alias ExUnit.CaptureIO, as: CIO
        import ExUnit.CaptureIO

        def a(f), do: ExUnit.CaptureIO.with_io(:stderr, f)
        def b(f), do: ExUnit.CaptureIO.capture_io(:standard_error, "in", f)
        def c(f), do: CIO.with_io(:standard_error, [capture_prompt: false], f)
        def d(f), do: capture_io(:stderr, f)
        def e(f), do: :stderr |> with_io(f)
        def g(f), do: :standard_error |> CIO.capture_io("in", f)
      end
      """

      issues = run(source, "test/support/helper.ex")

      assert Enum.map(issues, &{&1.line_no, &1.trigger}) == [
               {6, "with_io"},
               {7, "capture_io"},
               {8, "with_io"},
               {9, "capture_io"},
               {10, "with_io"},
               {11, "capture_io"}
             ]

      for issue <- issues do
        assert issue.message =~ ":standard_error"
        assert issue.message =~ "async"
        assert issue.message =~ "StringIO"
        assert issue.message =~ "async: false"
      end

      assert Enum.at(issues, 0).message =~ "with_io/2"
      assert Enum.at(issues, 0).message =~ ":stderr"
      assert Enum.at(issues, 1).message =~ "capture_io/3"
      assert Enum.at(issues, 1).message =~ ":standard_error"
    end

    test "always reports calls under test/support regardless of use options" do
      for use_line <- [
            "use ExUnit.Case",
            "use ExUnit.Case, async: false",
            "use Shop.DataCase, async: false"
          ] do
        source = """
        defmodule Shop.SupportHelper do
          #{use_line}
          def run(f), do: ExUnit.CaptureIO.capture_io(:stderr, f)
        end
        """

        assert [%{line_no: 3, trigger: "capture_io"}] = run(source, "test/support/helper.ex")
      end
    end
  end

  describe "serial exemptions and reported modules outside test/support" do
    test "exempts serial test modules and reports async, dynamic, template, helper and top-level calls" do
      source = """
      defmodule Shop.DefaultSerialTest do
        use ExUnit.Case
        import ExUnit.CaptureIO
        test "ok", do: capture_io(:stderr, fn -> :ok end)
      end

      defmodule Shop.ExplicitSerialTest do
        use ExUnit.Case, async: false
        import ExUnit.CaptureIO
        test "ok", do: capture_io(:stderr, fn -> :ok end)
      end

      defmodule Shop.TemplateSerialTest do
        use Shop.DataCase, async: false
        import ExUnit.CaptureIO
        test "ok", do: with_io(:standard_error, fn -> :ok end)
      end

      defmodule Shop.AliasedTemplateSerialTest do
        alias Shop.DataCase
        use DataCase, async: false
        import ExUnit.CaptureIO
        test "ok", do: capture_io(:stderr, fn -> :ok end)
      end

      defmodule Shop.PrecedenceSerialTest do
        use ExUnit.Case, async: false
        use Shop.DataCase, async: true
        import ExUnit.CaptureIO
        test "ok", do: capture_io(:stderr, fn -> :ok end)
      end

      defmodule Shop.PrecedenceAsyncTest do
        use ExUnit.Case, async: true
        use Shop.DataCase, async: false
        import ExUnit.CaptureIO
        test "prec", do: capture_io(:stderr, fn -> :ok end)
      end

      defmodule Shop.AsyncTest do
        use ExUnit.Case, async: true
        import ExUnit.CaptureIO
        test "async", do: capture_io(:stderr, fn -> :ok end)
      end

      defmodule Shop.GroupedAsyncTest do
        use ExUnit.Case, async: true, group: :io
        import ExUnit.CaptureIO
        test "grouped", do: with_io(:stderr, fn -> :ok end)
      end

      defmodule Shop.DynamicAsyncTest do
        use ExUnit.Case, async: @flag
        import ExUnit.CaptureIO
        test "dyn", do: capture_io(:stderr, fn -> :ok end)
      end

      defmodule Shop.TemplateNoAsyncTest do
        use Shop.DataCase
        import ExUnit.CaptureIO
        test "tpl", do: capture_io(:stderr, fn -> :ok end)
      end

      defmodule Shop.HelperMod do
        def run(f), do: ExUnit.CaptureIO.capture_io(:stderr, f)
      end

      defmodule Shop.SerialWithNestedTest do
        use ExUnit.Case, async: false
        import ExUnit.CaptureIO

        test "outer", do: capture_io(:stderr, fn -> :ok end)

        defmodule NestedHelper do
          def run(f), do: ExUnit.CaptureIO.with_io(:stderr, f)
        end
      end

      ExUnit.CaptureIO.capture_io(:stderr, fn -> :ok end)
      """

      issues = run(source)

      assert Enum.map(issues, &{&1.line_no, &1.trigger}) == [
               {37, "capture_io"},
               {43, "capture_io"},
               {49, "with_io"},
               {55, "capture_io"},
               {61, "capture_io"},
               {65, "capture_io"},
               {75, "with_io"},
               {79, "capture_io"}
             ]
    end

    test "does not exempt a non-Case template with async: false" do
      source = """
      defmodule Shop.NonCaseTest do
        use Shop.Support, async: false
        def run(f), do: ExUnit.CaptureIO.capture_io(:stderr, f)
      end
      """

      assert [%{line_no: 3, trigger: "capture_io"}] = run(source)
    end
  end

  describe "ignored forms" do
    test "ignores process-local captures, dynamic devices, quoted code, strings, apply and macro imports" do
      source = """
      defmodule Shop.QuietTest do
        use ExUnit.Case, async: true
        import ExUnit.CaptureIO

        @device :stderr

        test "process-local and dynamic", %{device: device} do
          capture_io(fn -> :ok end)
          with_io(fn -> :ok end)
          capture_io(:stdio, fn -> :ok end)
          capture_io(:standard_io, fn -> :ok end)
          capture_io(self(), fn -> :ok end)
          with_io(:stdio, "in", fn -> :ok end)
          capture_io(device, fn -> :ok end)
          capture_io(@device, fn -> :ok end)
          quote do: ExUnit.CaptureIO.capture_io(:stderr, fn -> :ok end)
          _str = "ExUnit.CaptureIO.capture_io(:stderr, fn -> :ok end)"
          apply(ExUnit.CaptureIO, :capture_io, [:stderr, fn -> :ok end])
        end
      end

      defmodule Shop.MacroInjectedTest do
        use Shop.HelperWithCaptureImport
        test "macro", do: capture_io(:stderr, fn -> :ok end)
      end
      """

      assert run(source) == []
    end

    test "ignores locally shadowed definitions and respects lexical import scope" do
      source = """
      defmodule Shop.ShadowedTest do
        use ExUnit.Case, async: true
        import ExUnit.CaptureIO

        defp capture_io(_dev, _fun), do: ""

        test "shadowed", do: capture_io(:stderr, fn -> :ok end)
      end

      defmodule Shop.ScopedImportTest do
        use ExUnit.Case, async: true

        defp one do
          import ExUnit.CaptureIO, only: [capture_io: 2]
          with_io(:stderr, fn -> :ok end)
          capture_io(:stderr, "in", fn -> :ok end)
        end

        defp two do
          capture_io(:stderr, fn -> :ok end)
        end
      end

      defmodule Shop.ScopedAliasTest do
        use ExUnit.Case, async: true

        defp one do
          alias ExUnit.CaptureIO, as: CIO
          CIO.with_io(:stderr, fn -> :ok end)
        end

        defp two do
          CIO.with_io(:stderr, fn -> :ok end)
        end
      end
      """

      assert [%{line_no: 29, trigger: "with_io"}] = run(source)
    end
  end

  describe "path scoping and atom safety" do
    test "reads only files under a test folder" do
      source = """
      defmodule Shop.Helper do
        def run(f), do: ExUnit.CaptureIO.with_io(:stderr, f)
      end
      """

      for file <- [
            "test/shop_test.exs",
            "test/support/helper.ex",
            "test/supportive/helper.ex",
            "apps/shop/test/shop_test.exs",
            "apps/shop/test/support/help.ex"
          ] do
        assert [%{line_no: 2}] = run(source, file)
      end

      for file <- ["lib/shop/helper.ex", "test_helpers/helper.ex", "config/test.exs"] do
        assert run(source, file) == []
      end
    end

    test "creates no atoms for uncompiled module names" do
      unique = "ZzStderrUnit#{System.unique_integer([:positive])}"
      case_mod = "#{unique}.CustomCase"
      other_mod = "#{unique}.OtherMod"

      source = """
      defmodule #{unique}.ProbeTest do
        alias #{case_mod}
        use CustomCase, async: true
        alias #{other_mod}

        test "probe" do
          OtherMod.capture_io(:stderr, fn -> :ok end)
        end
      end
      """

      assert run(source, "test/atom_probe_test.exs") == []

      for full <- ["Elixir.#{case_mod}", "Elixir.#{other_mod}"] do
        assert_raise ArgumentError, fn -> String.to_existing_atom(full) end
      end
    end
  end

  test "check metadata" do
    assert TestCapturesStderr.category() == :warning
    assert TestCapturesStderr.base_priority() == :low
    assert TestCapturesStderr.param_defaults() == []
  end
end
