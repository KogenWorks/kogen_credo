defmodule KogenCredo.Check.Warning.SelfWrittenExpectationTest do
  use Credo.Test.Case, async: true

  alias KogenCredo.Check.Warning.SelfWrittenExpectation

  defp run(source, filename \\ "test/shop_test.exs") do
    source
    |> to_source_file(filename)
    |> run_check(SelfWrittenExpectation, [])
  end

  defp run_code(code, attrs \\ ~S|@wanted ~S'{"flows":2,"asks_again":true}'|) do
    run("""
    defmodule Shop.ExpectationTest do
      use ExUnit.Case, async: true
      #{attrs}

      test "checks" do
        #{code}
      end
    end
    """)
  end

  defp counts(codes), do: Enum.map(codes, fn code -> {code, length(run_code(code))} end)

  defp lines(issues) do
    issues
    |> Enum.map(& &1.line_no)
    |> Enum.sort()
  end

  describe "reported assertions" do
    test "reports the first example on both assert lines with the required message" do
      source = """
      defmodule Shop.AsksTest do
        use ExUnit.Case, async: true

        @wanted ~S'{"flows":2,"asks_again":true}'

        test "asks" do
          exp = Jason.decode!(@wanted)
          assert exp["asks_again"]
          assert exp["flows"] == 2
        end
      end
      """

      issues = run(source)
      assert lines(issues) == [8, 9]

      for issue <- issues do
        assert issue.trigger == "assert"
        assert issue.message =~ "what the test wrote"
        assert issue.message =~ "code under test"
        assert issue.message =~ "delete"
      end
    end

    test "reports the second example using a same-module helper and and-splitting" do
      source = """
      defmodule Shop.KeptTest do
        use ExUnit.Case, async: true

        @all %{"kept" => ~S'{"kept":true}'}

        defp wanted(id), do: Jason.decode!(Map.fetch!(@all, id))

        test "kept" do
          exp = wanted("kept")
          assert Shop.status() == 200 and exp["kept"]
        end
      end
      """

      assert [%{line_no: 10}] = run(source)
    end

    test "reports System.get_env branch in helper and assertions inside def" do
      source = """
      defmodule Shop.EnvAndDefTest do
        use ExUnit.Case, async: true

        @all %{"kept" => ~S'{"kept":true}'}

        defp wanted(id) do
          override = System.get_env("WANTED_JSON")
          text = if override, do: override, else: Map.fetch!(@all, id)
          Jason.decode!(text)
        end

        def assert_kept do
          exp = wanted("kept")
          assert Shop.status() == 200 and exp["kept"]
        end

        test "kept" do
          assert_kept()
        end
      end
      """

      assert [%{line_no: 14}] = run(source)
    end

    test "reports refute, JSON.decode!, Map.get, Map.fetch!, Map.merge, &&, case and cond" do
      codes = [
        ~S|exp = JSON.decode!(@wanted); assert exp["flows"] == 2|,
        ~S|exp = Jason.decode!(@wanted); refute exp["asks_again"]|,
        ~S|exp = Jason.decode!(@wanted); assert Shop.status() == 200 && Map.get(exp, "asks_again")|,
        ~S|exp = Map.merge(Jason.decode!(@wanted), %{"extra" => 1}); assert exp["extra"] == 1|,
        ~S|exp = Jason.decode!(Map.fetch!(%{"a" => @wanted}, "a")); assert exp["flows"] == 2|,
        ~S|exp = Jason.decode!(@wanted); assert exp["flows"] == 2|,
        ~S|text = case System.get_env("WANTED") do nil -> @wanted; v -> v end; exp = Jason.decode!(text); assert exp["flows"] == 2|,
        ~S|text = cond do System.get_env("WANTED") -> System.get_env("WANTED"); true -> @wanted end; exp = Jason.decode!(text); assert exp["flows"] == 2|
      ]

      assert counts(codes) == Enum.map(codes, &{&1, 1})
    end

    test "reports assertions in defp functions and resolves aliases and pipes" do
      source = """
      defmodule Shop.AliasAndPipeTest do
        use ExUnit.Case, async: true

        alias Jason, as: J
        alias Map, as: M
        alias System, as: Sys

        @wanted ~S'{"flows":2}'

        defp check_it do
          override = Sys.get_env("WANTED")
          text = if override, do: override, else: @wanted
          exp = text |> J.decode!() |> M.merge(%{"extra" => 1})
          refute M.get(exp, "flows") == 3
        end

        test "runs" do
          check_it()
        end
      end
      """

      assert [%{line_no: 14, trigger: "refute"}] = run(source)
    end

    test "still reports when a case clause pins the self-written variable" do
      source = """
      defmodule Shop.CasePinTest do
        use ExUnit.Case, async: true

        @wanted ~S'{"flows":2}'

        test "pinned" do
          exp = Jason.decode!(@wanted)

          case Shop.get("/flows") do
            ^exp -> assert exp["flows"] == 2
          end
        end
      end
      """

      assert [%{line_no: 10, trigger: "assert"}] = run(source)
    end
  end

  describe "not-reported assertions" do
    test "reports nothing for both not-reported examples" do
      source = """
      defmodule Shop.NotReportedTest do
        use ExUnit.Case, async: true

        @wanted ~S'{"flows":2,"asks_again":true}'

        test "counts" do
          exp = Jason.decode!(@wanted)
          assert Shop.flows() == exp["flows"]
        end

        test "answers" do
          body = Jason.decode!(Shop.get("/flows").body)
          assert body["flows"] == 2
        end
      end
      """

      assert run(source) == []
    end

    test "reports nothing when a helper decodes a received response or falls back to an attribute" do
      source = """
      defmodule Shop.ResponseHelperTest do
        use ExUnit.Case, async: true

        @wanted ~S'{"flows":2}'

        defp decode_response(resp), do: Jason.decode!(resp)

        defp decode_or_default(resp) do
          text = if resp, do: resp, else: @wanted
          Jason.decode!(text)
        end

        test "received response" do
          body = decode_response(Shop.get("/flows").body)
          assert body["flows"] == 2
        end

        test "response or attribute" do
          body = decode_or_default(Shop.get("/flows").body)
          assert body["flows"] == 2
        end
      end
      """

      assert run(source) == []
    end

    test "reports nothing for literals without decode, rebound vars, matches, calls and field access" do
      codes = [
        ~S|assert 1 == 1|,
        ~S|exp = Jason.decode!(@wanted); exp = Shop.get("/flows"); assert exp["flows"] == 2|,
        ~S|exp = Jason.decode!(@wanted); assert %{"flows" => 2} = exp|,
        ~S|exp = Jason.decode!(@wanted); assert length(Map.keys(exp)) == 2|,
        ~S|exp = Jason.decode!(@wanted); assert resp.flows == exp["flows"]|
      ]

      assert counts(codes) == Enum.map(codes, &{&1, 0})
    end

    test "reports nothing when a case clause binds the variable name" do
      codes = [
        ~S|exp = Jason.decode!(@wanted); case Shop.get("/flows") do exp -> assert exp["flows"] == 2 end|,
        ~S|exp = Jason.decode!(@wanted); case Shop.get("/flows") do {:ok, exp} -> assert exp["flows"] == 2 end|,
        ~S|exp = Jason.decode!(@wanted); case Shop.get("/flows") do %{body: exp} -> assert exp["flows"] == 2 end|
      ]

      assert counts(codes) == Enum.map(codes, &{&1, 0})
    end

    test "does not inspect files that do not end in _test.exs" do
      source = """
      defmodule Shop.Helper do
        @wanted ~S'{"flows":2}'

        def check do
          exp = Jason.decode!(@wanted)
          assert exp["flows"] == 2
        end
      end
      """

      assert run(source, "test/support/helper.ex") == []
    end
  end
end
