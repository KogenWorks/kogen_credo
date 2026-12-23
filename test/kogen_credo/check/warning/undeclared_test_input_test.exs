defmodule KogenCredo.Check.Warning.UndeclaredTestInputTest do
  use Credo.Test.Case, async: true

  alias KogenCredo.Check.Warning.UndeclaredTestInput

  defp run(source, params \\ [], filename \\ "test/shop_test.exs") do
    source
    |> to_source_file(filename)
    |> run_check(UndeclaredTestInput, params)
  end

  defp run_code(code, declaration \\ "") do
    run("""
    defmodule Shop.ToolsTest do
      use ExUnit.Case, async: true
      #{declaration}

      test "reads", %{name: name, dir: dir} do
        #{code}
      end
    end
    """)
  end

  defp counts(codes), do: Enum.map(codes, &{&1, count(&1)})

  defp count(code, declaration \\ "") do
    code
    |> run_code(declaration)
    |> length()
  end

  defp lines(issues) do
    issues
    |> Enum.map(& &1.line_no)
    |> Enum.sort()
  end

  describe "findings" do
    test "is on the line of the read and names the file and the line to add" do
      assert [issue] = run_code(~S|assert File.read!("priv/tools.json") =~ "add"|)
      assert issue.line_no == 6
      assert issue.trigger == "File.read!"
      assert issue.message =~ "reads priv/tools.json"
      assert issue.message =~ ~S|Add `@external_resource "priv/tools.json"` to this module.|
    end

    test "names a piped or aliased call as written" do
      assert [%{trigger: "F.read!", line_no: 4}] =
               run("""
               defmodule Shop.ToolsTest do
                 alias File, as: F
                 test "reads" do
                   "priv/tools.json" |> F.read!()
                 end
               end
               """)
    end

    test "are not made in a file that does not end in _test.exs" do
      source = """
      defmodule Shop.Tools do
        def read, do: File.read!("priv/tools.json")
      end
      """

      assert run(source, [], "test/support/tools.ex") == []
      assert length(run(source, [], "test/tools_test.exs")) == 1
    end
  end

  describe "reads" do
    test "every listed call is a read" do
      codes = [
        ~S|File.read("priv/tools.json")|,
        ~S|File.read!("priv/tools.json")|,
        ~S|File.stream!("priv/tools.json")|,
        ~S|File.open("priv/tools.json")|,
        ~S|File.open!("priv/tools.json", [:read])|,
        ~S|File.cp("priv/tools.json", dir)|,
        ~S|File.cp!("priv/tools.json", dir)|,
        ~S|File.cp_r("priv/fixtures", dir)|,
        ~S|File.cp_r!("priv/fixtures", dir)|,
        ~S|Code.require_file("config/tool.exs")|,
        ~S|Code.eval_file("config/tool.exs")|,
        ~S|Code.compile_file("config/tool.exs")|,
        ~S{"priv/tools.json" |> File.read!()},
        ~S|path = "priv/tools.json"; File.read!(path)|,
        ~S|folder = "priv"; path = Path.join(folder, "a"); File.read!(path)|,
        ~S|File.read!(~s(priv/tools.json))|
      ]

      assert counts(codes) == Enum.map(codes, &{&1, 1})
    end

    test "a write, a destination and a listing are not reads" do
      codes = [
        ~S|File.write!("priv/tools.json", "x")|,
        ~S|File.open!("priv/tools.json", [:write])|,
        ~S|File.open("priv/tools.json", [:append])|,
        ~S|File.stream!("priv/tools.json", [:write])|,
        ~S|File.stream!("priv/tools.json", [:append])|,
        ~S|File.cp!(dir, "priv/tools.json")|,
        ~S|File.ls!("priv")|,
        ~S|Path.wildcard("priv/*.json")|
      ]

      assert counts(codes) == Enum.map(codes, &{&1, 0})
    end

    test "a File of another module is not File" do
      assert run("""
             defmodule Shop.ToolsTest do
               alias Shop.File
               test "reads", do: File.read!("priv/tools.json")
             end
             """) == []
    end
  end

  describe "known paths" do
    test "a path with an unknown part is not reported" do
      codes = [
        ~S|File.read!("priv/#{name}")|,
        ~S|File.read!(name)|,
        ~S|File.read!(Path.join(dir, "priv/tools.json"))|,
        ~S|File.read!(String.trim("priv/tools.json"))|,
        ~S|path = "priv/a"; path = String.trim(path); File.read!(path)|,
        ~S|name = "priv/a"; File.read!(name)|,
        ~S|path = "priv/a"; Enum.each([dir], fn path -> File.read!(path) end)|,
        ~S|path = "priv/a"; case dir do path -> File.read!(path) end|,
        ~S|path = "priv/a"; assert_receive {:path, path}; File.read!(path)|,
        ~S|Code.require_file("config/tool.exs", dir)|
      ]

      assert counts(codes) == Enum.map(codes, &{&1, 0})
    end

    test "using a variable in a condition, guard or pin does not bind it again" do
      codes = [
        ~S|path = "priv/a"; cond do File.exists?(path) -> File.read!(path) end|,
        ~S|path = "priv/a"; case dir do x when x == path -> File.read!(path) end|,
        ~S|path = "priv/a"; case dir do ^path -> File.read!(path) end|
      ]

      assert counts(codes) == Enum.map(codes, &{&1, 1})
    end

    test "each function has its own variables" do
      issues =
        run("""
        defmodule Shop.ToolsTest do
          setup do
            path = "priv/a"
            %{a: File.read!(path)}
          end

          test "reads" do
            path = "priv/b"
            File.read!(path)
          end

          defp read(path), do: File.read!(path)
        end
        """)

      assert lines(issues) == [4, 9]
    end

    test "an attribute holds the value it has where it is used" do
      issues =
        run("""
        defmodule Shop.ToolsTest do
          @path "tmp/a"
          test "temporary", do: File.read!(@path)

          @path "priv/a"
          @data File.read!(@path)

          @path String.trim("priv/a")
          test "unknown", do: File.read!(@path)
        end
        """)

      assert lines(issues) == [6]
    end

    test "only a path under an input path is reported" do
      reported = [
        ~S|File.read!("lib/shop.ex")|,
        ~S|File.read!("docs/tools.md")|,
        ~S|File.read!("scripts/build.sh")|,
        ~S|File.read!("config/tool.exs")|,
        ~S|File.read!("README.md")|,
        ~S|File.read!(Path.join("priv", "tools.json"))|,
        ~S|File.read!(Path.join(["priv", "shop", "tools.json"]))|,
        ~S|File.read!(Path.expand("tools.json", "priv"))|,
        ~S|File.read!(Path.join(__DIR__, "../priv/tools.json"))|
      ]

      silent = [
        ~S|File.read!("mix.exs")|,
        ~S|File.read!("tmp/x.json")|,
        ~S|File.read!("privacy/tools.json")|,
        ~S|File.read!("test/fixtures/priv/tools.json")|,
        ~S|File.read!(Path.join(__DIR__, "priv/tools.json"))|,
        ~S|File.read!("/priv/tools.json")|
      ]

      assert counts(reported) == Enum.map(reported, &{&1, 1})
      assert counts(silent) == Enum.map(silent, &{&1, 0})
    end

    test "input_paths names folders and single files" do
      source = """
      defmodule Shop.PackageTest do
        test "reads" do
          File.read!("package.json")
          File.read!("priv/tools.json")
          File.read!("plugins/shop/plugin.json")
        end
      end
      """

      issues = run(source, input_paths: ["package.json", "./plugins/"])

      assert lines(issues) == [3, 5]
    end
  end

  describe "resolution" do
    test "__DIR__ and the folder of a Code call count from the folder of the test file" do
      issues =
        run(
          """
          defmodule Shop.ToolsTest do
            test "reads" do
              File.read!(Path.expand("../../priv/tools.json", __DIR__))
              File.read!(Path.expand("../priv/tools.json", __DIR__))
              Code.compile_file("../../config/tool.exs", __DIR__)
              Code.eval_file("config/tool.exs", __DIR__)
              Code.require_file("tool.exs", "config")
            end
          end
          """,
          [],
          "test/shop/tools_test.exs"
        )

      assert issues
             |> Enum.map(&{&1.line_no, &1.message =~ "reads priv/tools.json,"})
             |> Enum.sort() == [{3, true}, {5, false}, {7, false}]
    end
  end

  describe "declarations" do
    test "only a declaration of the same file covers a read, however it is written" do
      declarations = [
        {~S|@external_resource "priv/tools.json"|, 0},
        {~S|@external_resource "./priv/tools.json"|, 0},
        {~S|@external_resource Path.expand("../priv/tools.json", __DIR__)|, 0},
        {~S|@external_resource Path.join(__DIR__, "../priv/tools.json")|, 0},
        {~s|@tools "priv/tools.json"\n  @external_resource @tools|, 0},
        {~S|@external_resource "priv/other.json"|, 1},
        {~S|@external_resource "priv"|, 1}
      ]

      assert Enum.map(declarations, fn {declaration, _} ->
               {declaration, count(~S|File.read!("priv/tools.json")|, declaration)}
             end) == declarations
    end

    test "cover only the module that makes them" do
      issues =
        run("""
        defmodule Shop.ToolsTest do
          @external_resource "priv/tools.json"
          test "first", do: File.read!("priv/tools.json")

          defmodule Inner do
            def read, do: File.read!("priv/tools.json")
          end
        end

        defmodule Shop.MoreToolsTest do
          test "second", do: File.read!("priv/tools.json")
        end
        """)

      assert lines(issues) == [6, 11]
    end

    test "do not cover a read outside every module" do
      assert [%{line_no: 1, message: message}] =
               run("""
               Code.require_file("config/tool.exs")

               defmodule Shop.ToolsTest do
                 @external_resource "config/tool.exs"
               end
               """)

      assert message =~ ~S|Move the read into the test module|
      assert message =~ ~S|`@external_resource "config/tool.exs"`|
    end
  end
end
