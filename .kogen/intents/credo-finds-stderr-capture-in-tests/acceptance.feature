Feature: Stderr capture in async tests and helpers is reported
  This feature runs KogenCredo.Check.Warning.TestCapturesStderr on source text through Credo's own check runner.

  Background:
    Given credo-finds-stderr-capture-in-tests: the package is compiled

  Scenario: Support helpers capturing stderr are reported in all call forms regardless of use options
    Given credo-finds-stderr-capture-in-tests: the file "test/support/helper.ex":
      """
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
    Then credo-finds-stderr-capture-in-tests: the check reports these captures and no other:
      | code                                                                    | call       | device          |
      | def a(f), do: ExUnit.CaptureIO.with_io(:stderr, f)                      | with_io    | :stderr         |
      | def b(f), do: ExUnit.CaptureIO.capture_io(:standard_error, "in", f)     | capture_io | :standard_error |
      | def c(f), do: CIO.with_io(:standard_error, [capture_prompt: false], f)  | with_io    | :standard_error |
      | def d(f), do: capture_io(:stderr, f)                                    | capture_io | :stderr         |
      | def e(f), do: :stderr \|> with_io(f)                                    | with_io    | :stderr         |
      | def g(f), do: :standard_error \|> CIO.capture_io("in", f)               | capture_io | :standard_error |
    And credo-finds-stderr-capture-in-tests: every finding message contains each of:
      | :standard_error |
      | async           |
      | StringIO        |
      | async: false    |

  Scenario: Serial test modules outside test support are exempt while async, dynamic, template and helper modules are reported
    Given credo-finds-stderr-capture-in-tests: the file "test/shop_test.exs":
      """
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
    Then credo-finds-stderr-capture-in-tests: the check reports these captures and no other:
      | code                                                  | call       | device  |
      | test "prec", do: capture_io(:stderr, fn -> :ok end)   | capture_io | :stderr |
      | test "async", do: capture_io(:stderr, fn -> :ok end)  | capture_io | :stderr |
      | test "grouped", do: with_io(:stderr, fn -> :ok end)   | with_io    | :stderr |
      | test "dyn", do: capture_io(:stderr, fn -> :ok end)    | capture_io | :stderr |
      | test "tpl", do: capture_io(:stderr, fn -> :ok end)    | capture_io | :stderr |
      | def run(f), do: ExUnit.CaptureIO.capture_io(:stderr, f) | capture_io | :stderr |
      | def run(f), do: ExUnit.CaptureIO.with_io(:stderr, f)  | with_io    | :stderr |
      | ExUnit.CaptureIO.capture_io(:stderr, fn -> :ok end)   | capture_io | :stderr |

  Scenario: Process-local captures, dynamic devices, quoted code, shadowed defs, macro imports and apply are not reported
    Given credo-finds-stderr-capture-in-tests: the file "test/quiet_test.exs":
      """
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
      """
    Then credo-finds-stderr-capture-in-tests: the check reports nothing

  Scenario: Only files under a test folder are read and no atom is created for uncompiled modules
    Given credo-finds-stderr-capture-in-tests: the file "test/shop_test.exs":
      """
      defmodule Shop.Helper do
        def run(f), do: ExUnit.CaptureIO.with_io(:stderr, f)
      end
      """
    Then credo-finds-stderr-capture-in-tests: the same source is reported or not by its file name:
      | file                            | findings |
      | test/shop_test.exs              | 1        |
      | test/support/helper.ex          | 1        |
      | apps/shop/test/shop_test.exs    | 1        |
      | apps/shop/test/support/help.ex  | 1        |
      | lib/shop/helper.ex              | 0        |
      | test_helpers/helper.ex          | 0        |
      | config/test.exs                 | 0        |
    And credo-finds-stderr-capture-in-tests: analyzing uncompiled module names creates no atoms

  Scenario: The catalog, example configuration, configuration document and changelog list the check
    Then credo-finds-stderr-capture-in-tests: the check has category "warning", base priority "low", no parameters and non-empty documentation
    And credo-finds-stderr-capture-in-tests: "docs/checks.md" contains "These 43 checks are explicitly enabled"
    And credo-finds-stderr-capture-in-tests: "docs/checks.md" lists the check in alphabetical order with "low" and "[]"
    And credo-finds-stderr-capture-in-tests: ".credo.example.exs" contains "{KogenCredo.Check.Warning.TestCapturesStderr, []}"
    And credo-finds-stderr-capture-in-tests: "docs/configuration.md" contains the whole text of ".credo.example.exs"
    And credo-finds-stderr-capture-in-tests: "CHANGELOG.md" between "## Unreleased" and "## 0.1.0" contains "TestCapturesStderr"
