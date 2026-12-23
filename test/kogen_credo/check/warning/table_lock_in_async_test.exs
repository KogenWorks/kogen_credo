defmodule KogenCredo.Check.Warning.TableLockInAsyncTest do
  use Credo.Test.Case, async: true

  alias KogenCredo.Check.Warning.TableLockInAsync

  @call ~S|Shop.Repo.query!("ALTER TABLE orders RENAME TO away")|

  defp run(source, params \\ []) do
    source
    |> to_source_file("test/shop/order_test.exs")
    |> run_check(TableLockInAsync, params)
  end

  defp run_body(body, params \\ [], use_line \\ "use Shop.DataCase, async: true") do
    run(
      """
      defmodule Shop.OrderTest do
        #{use_line}

        #{body}
      end
      """,
      params
    )
  end

  defp run_call(call, params \\ [], use_line \\ "use Shop.DataCase, async: true") do
    run_body(~s|test "orders" do\n    #{call}\n  end|, params, use_line)
  end

  defp reported_lines(body, params \\ []) do
    body
    |> run_body(params)
    |> Enum.map(& &1.line_no)
    |> Enum.sort()
  end

  describe "statements" do
    test "reports each locking statement in any letter case on the line of its call" do
      for statement <- [
            "CREATE TRIGGER t BEFORE INSERT ON orders EXECUTE FUNCTION f()",
            "create or replace trigger t AFTER INSERT ON orders EXECUTE FUNCTION f()",
            "Create Constraint Trigger t AFTER INSERT ON orders EXECUTE FUNCTION f()",
            "DROP TRIGGER t ON orders",
            "alter table orders drop constraint total",
            "DROP TABLE orders",
            "CREATE INDEX i ON orders (id)",
            "CREATE UNIQUE INDEX i ON orders (id)",
            "CREATE UNIQUE INDEX CONCURRENTLY i ON orders (id)",
            "DROP INDEX CONCURRENTLY i",
            "TRUNCATE orders",
            "LOCK TABLE orders"
          ] do
        assert [%{line_no: 5, trigger: "query!"}] = run_call(~s|Shop.Repo.query!("#{statement}")|),
               statement
      end
    end

    test "does not report other statements" do
      for statement <- [
            "CREATE INDEX CONCURRENTLY i ON orders (id)",
            "CREATE FUNCTION f() RETURNS trigger AS 'x' LANGUAGE plpgsql",
            "SELECT * FROM notes WHERE body = 'alter table orders'",
            "ALTER TABLESPACE fast RENAME TO slow"
          ] do
        assert run_call(~s|Shop.Repo.query!("#{statement}")|) == [], statement
      end
    end

    test "reads heredocs, s sigils and interpolated table names" do
      body = ~S'''
      test "orders", %{table: table} do
          Shop.Repo.query!("""
          ALTER
            TABLE #{table} ADD note text
          """)

          Shop.Repo.query!(~s|DROP TABLE "#{table}"|)
          Shop.Repo.query!(~S|TRUNCATE orders|, [])
        end
      '''

      assert reported_lines(body) == [5, 10, 11]
    end

    test "does not follow variables, attributes or concatenations" do
      body = ~S'''
      @statement "DROP TABLE orders"

        test "orders", %{table: table} do
          statement = "DROP TABLE orders"
          Shop.Repo.query!(statement)
          Shop.Repo.query!(@statement)
          Shop.Repo.query!("DROP TABLE " <> table)
          Shop.Repo.query!("#{table} DROP TABLE orders")
        end
      '''

      assert run_body(body) == []
    end
  end

  describe "repo calls" do
    test "recognises a repo as receiver, argument, alias, pipe start and in an imported call" do
      body = ~S'''
      alias Shop.ReadRepo
        alias Shop.Repo, as: DB
        import Ecto.Adapters.SQL

        test "orders" do
          ReadRepo.query("TRUNCATE orders")
          DB.query!("TRUNCATE orders")
          Ecto.Adapters.SQL.query!(Shop.Repo, "TRUNCATE orders", [])
          Shop.Repo |> Ecto.Adapters.SQL.query!("TRUNCATE orders")
          "TRUNCATE orders" |> Shop.Repo.query!()
          query!(Shop.Repo, "TRUNCATE orders")
          query!("TRUNCATE orders", Shop.Repo)
          Shop.Db.query!(Shop.Repo, :primary, "TRUNCATE orders")
        end
      '''

      assert reported_lines(body) == [9, 10, 11, 12, 13, 14, 15, 16]
    end

    test "does not report another module, function or a function head" do
      body = ~S'''
      test "orders", %{repo: repo} do
          Shop.Client.query!("TRUNCATE orders")
          Ecto.Adapters.SQL.query!(repo, "TRUNCATE orders")
          Shop.Repo.explain("TRUNCATE orders")
          query!("TRUNCATE orders")
        end

        def query!(Shop.Repo, "TRUNCATE orders"), do: :ok
      '''

      assert run_body(body) == []
    end
  end

  describe "modules" do
    test "reads only async modules of a listed case template" do
      for template <- ["DataCase", "ConnCase", "LiveCase", "FeatureCase"] do
        assert [_] = run_call(@call, [], "use Shop.#{template}, async: true")
      end

      for use_line <- [
            "use Shop.DataCase, async: false",
            "use Shop.DataCase",
            "use Shop.DataCase, async: @async",
            "use ExUnit.Case, async: true",
            "use Shop.StoreCase, async: true"
          ] do
        assert run_call(@call, [], use_line) == [], use_line
      end
    end

    test "case_templates replaces the list and is compared after alias expansion" do
      params = [case_templates: ["StoreCase"]]

      assert [_] = run_call(@call, params, "use Shop.StoreCase, async: true")
      assert run_call(@call, params, "use Shop.DataCase, async: true") == []

      assert [_] =
               run_call(@call, [], "alias Shop.DataCase, as: Store\n  use Store, async: true")
    end

    test "reads a nested module as a module of its own" do
      source = """
      defmodule Shop.OrderTest do
        use Shop.DataCase, async: true

        defmodule Helper do
          def empty, do: #{@call}
        end

        defmodule Nested do
          use Shop.DataCase, async: true

          test "orders" do
            #{@call}
          end
        end
      end
      """

      assert [%{line_no: 12}] = run(source)
    end
  end

  describe "isolated_tags" do
    @params [isolated_tags: [:own_schema]]

    test "a module tag covers its tests, setups and functions" do
      for tag <- [":own_schema", "own_schema: false"] do
        body = """
        @moduletag #{tag}

          setup do: #{@call}
          test "orders", do: #{@call}
          defp empty, do: #{@call}
        """

        assert run_body(body, @params) == []
        assert length(run_body(body)) == 3
      end
    end

    test "a test tag covers the next test and a describe tag its block" do
      body = """
      @tag :own_schema
        setup do: :ok
        test "tagged", do: #{@call}
        test "next", do: #{@call}

        describe "tagged block" do
          @describetag own_schema: true
          setup do: #{@call}
          test "inside", do: #{@call}
        end

        @tag :slow
        test "another tag", do: #{@call}

        @tag :own_schema
        describe "other block" do
          test "outside", do: #{@call}
        end
      """

      assert reported_lines(body, @params) == [7, 16, 20]
    end
  end

  describe "wrappers" do
    test "trusts local, remote and piped wrapper calls only" do
      body = """
      test "orders" do
          Shop.DataCase.undo_after(fn -> #{@call} end)
          undo_after(fn -> #{@call} end)
          fn -> #{@call} end |> undo_after()
          #{@call}
        end
      """

      assert reported_lines(body, wrappers: [:undo_after]) == [8]
      assert reported_lines(body) == [5, 6, 7, 8]
    end
  end

  describe "probe_calls" do
    test "does not read a function passed to a probe call" do
      body = """
      test "orders" do
          assert __MODULE__ |> Shop.Probe.run!(:probed) == :ok
        end

        def probed, do: #{@call}
        def other, do: #{@call}
      """

      assert reported_lines(body, probe_calls: ["Shop.Probe.run!"]) == [9]
      assert reported_lines(body) == [8, 9]
    end
  end

  test "the message names the statement, the lock and the ways out" do
    [issue] = run_call(~S|Shop.Repo.query!("create   unique index i ON orders (id)")|)

    assert issue.message ==
             "CREATE UNIQUE INDEX in an async test locks the table until the test's transaction " <>
               "ends and blocks other tests that write to the table. Give the test a schema or " <>
               "database of its own, or make the module serial and state the reason."
  end
end
