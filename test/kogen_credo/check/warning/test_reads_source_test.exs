defmodule KogenCredo.Check.Warning.TestReadsSourceTest do
  use Credo.Test.Case, async: true

  alias KogenCredo.Check.Warning.TestReadsSource

  defp run(source, params \\ [], filename \\ "test/shop_test.exs") do
    source
    |> to_source_file(filename)
    |> run_check(TestReadsSource, params)
  end

  defp run_code(code, attrs \\ "") do
    run("""
    defmodule Shop.SourceTest do
      use ExUnit.Case, async: true
      #{attrs}

      test "reads", %{conn: conn, name: name, dir: dir} do
        #{code}
      end
    end
    """)
  end

  defp counts(codes), do: Enum.map(codes, &{&1, count(&1)})

  defp count(code, attrs \\ "") do
    code
    |> run_code(attrs)
    |> length()
  end

  defp lines(issues) do
    issues
    |> Enum.map(& &1.line_no)
    |> Enum.sort()
  end

  describe "findings" do
    test "reports the read line and states product behaviour and one-time proof" do
      assert [issue] = run_code(~S|assert File.read!("docs/protocol.md") =~ "invalid_input"|)
      assert issue.line_no == 6
      assert issue.trigger == "File.read!"
      assert issue.message =~ "product"
      assert issue.message =~ "one-time"
      assert issue.message =~ "docs/protocol.md"
    end

    test "does not inspect files that do not end in _test.exs" do
      source = """
      defmodule Shop.Reader do
        def read, do: File.read!("lib/shop/cart.ex")
      end
      """

      assert run(source, [], "test/support/reader.ex") == []
      assert length(run(source, [], "test/reader_test.exs")) == 1
    end

    test "resolves aliased File, Path, List and Kernel modules" do
      assert [%{trigger: "F.read!", line_no: 7}] =
               run("""
               defmodule Shop.AliasTest do
                 alias File, as: F
                 alias Path, as: P
                 alias List, as: L

                 test "reads" do
                   F.read!(L.first(P.wildcard("priv/repo/migrations/*_note.exs")))
                 end
               end
               """)

      assert run("""
             defmodule Shop.OtherFileTest do
               alias Shop.File
               test "reads", do: File.read!("lib/shop/cart.ex")
             end
             """) == []

      assert [%{line_no: 3}] =
               run("""
               defmodule Shop.KernelHdTest do
                 test "reads" do
                   File.read!(Kernel.hd(Path.wildcard("priv/repo/migrations/*_note.exs")))
                 end
               end
               """)
    end
  end

  describe "reads and known paths" do
    test "reports reads of source, docs, migrations and root markdown" do
      codes = [
        ~S|File.read("lib/shop/cart.ex")|,
        ~S|File.read!("lib/shop/cart.ex")|,
        ~S|File.stream!("lib/shop/cart.ex")|,
        ~S{"lib/shop/cart.ex" |> File.read!()},
        ~S|path = "lib/shop/cart.ex"; File.read!(path)|,
        ~S|File.read!(Path.join("lib", "shop/cart.ex"))|,
        ~S|File.read!(Path.join(["lib", "shop", "cart.ex"]))|,
        ~S|File.read!(Path.expand("cart.ex", "lib/shop"))|,
        ~S{File.read!(Path.wildcard("priv/repo/migrations/*_note.exs") |> hd())},
        ~S|File.read!(List.first(Path.wildcard("priv/repo/migrations/*_note.exs")))|,
        ~S|File.read!("README.md")|,
        ~S|File.read!("docs/protocol.md")|
      ]

      assert counts(codes) == Enum.map(codes, &{&1, 1})
    end

    test "reports reads through module attributes and Path.expand with __DIR__" do
      issues =
        run("""
        defmodule Shop.MigrationAndGuideTest do
          use ExUnit.Case, async: true

          @file_path Path.expand("../priv/repo/migrations/1_add_note.exs", __DIR__)
          setup do: %{text: File.read!(@file_path)}

          test "reads migration wildcard" do
            assert File.read!(Path.wildcard("priv/repo/migrations/*_note.exs") |> hd()) =~ "note"
          end
        end
        """)

      assert lines(issues) == [5, 8]
    end

    test "ignores .json, test fixtures, priv markdown, unknown paths and rebound variables" do
      codes = [
        ~S|File.read!("docs/cases.json")|,
        ~S|File.read!("priv/templates/a.md")|,
        ~S|File.read!("test/fixtures/page.md")|,
        ~S|File.read!("docs/#{name}")|,
        ~S|File.read!(name)|,
        ~S|File.read!(Path.join(dir, "report.md"))|,
        ~S|path = "lib/shop/cart.ex"; path = String.trim(path); File.read!(path)|,
        ~S|assert Shop.render(File.read!("test/fixtures/page.md")) == "<h1>A</h1>"|
      ]

      assert counts(codes) == Enum.map(codes, &{&1, 0})
    end

    test "keeps variables scoped per function" do
      issues =
        run("""
        defmodule Shop.ScopeTest do
          setup do
            path = "lib/a.ex"
            %{a: File.read!(path)}
          end

          test "reads" do
            path = "lib/b.ex"
            File.read!(path)
          end

          defp read(path), do: File.read!(path)
        end
        """)

      assert lines(issues) == [4, 9]
    end
  end

  describe "allowed whole-text comparisons" do
    test "allows direct comparisons against non-test-text expressions" do
      codes = [
        ~S|assert get(conn, "/guide").resp_body == File.read!("docs/guide.md")|,
        ~S|assert File.read!("docs/guide.md") === get(conn, "/guide").resp_body|,
        ~S|assert File.read!("docs/guide.md") != get(conn, "/other").resp_body|,
        ~S|assert File.read!("docs/guide.md") !== get(conn, "/other").resp_body|
      ]

      assert counts(codes) == Enum.map(codes, &{&1, 0})
    end

    test "allows a single-bound variable used only in comparisons against non-test text" do
      code = """
      expected = File.read!("docs/guide.md")
      assert get(conn, "/guide").resp_body == expected
      """

      assert count(code) == 0
    end

    test "reports comparisons against literals or attributes holding text" do
      assert count(~S|assert File.read!("docs/guide.md") == "# Guide\n"|) == 1

      assert count(~S|expected = File.read!("docs/guide.md"); assert expected == "# Guide\n"|) ==
               1

      assert count(
               ~S|assert File.read!("docs/guide.md") == @expected|,
               ~S|@expected "# Guide\n"|
             ) == 1
    end

    test "reports a bound variable when it is also used outside a comparison" do
      code = """
      expected = File.read!("docs/guide.md")
      assert get(conn, "/guide").resp_body == expected
      assert expected =~ "Guide"
      """

      assert count(code) == 1
    end
  end

  describe "source_paths" do
    test "custom source_paths replaces default folders" do
      source = """
      defmodule Shop.CartTest do
        use ExUnit.Case, async: true

        test "reads" do
          assert File.read!("app/cart.py") =~ "total"
          assert File.read!("lib/shop/cart.ex") =~ "total"
        end
      end
      """

      assert lines(run(source, source_paths: ["app"])) == [5]
      assert lines(run(source)) == [6]
    end
  end
end
