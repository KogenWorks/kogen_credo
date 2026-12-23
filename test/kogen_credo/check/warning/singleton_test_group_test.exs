defmodule KogenCredo.Check.Warning.SingletonTestGroupTest do
  use Credo.Test.Case, async: true

  alias KogenCredo.Check.Warning.SingletonTestGroup

  defp source(name, lines) do
    """
    defmodule #{name} do
      #{lines}
    end
    """
  end

  defp file(name, lines),
    do: to_source_file(source(name, lines), "test/#{Macro.underscore(name)}_test.exs")

  defp use_line(options), do: "use ExUnit.Case, #{options}"

  defp issues(files, params \\ []) do
    files
    |> run_check(SingletonTestGroup, params)
    |> Enum.sort_by(&{&1.filename, &1.line_no})
  end

  # The names of the modules `First` and `Second` that have a finding.
  defp reported(first, second) do
    [file("First", first), file("Second", second)]
    |> issues()
    |> Enum.map(&Path.basename(&1.filename, "_test.exs"))
  end

  describe "a group that one module names" do
    test "is reported on its use line with the group and the repair" do
      assert [issue] = issues([file("Billing", use_line("async: true, group: :billing"))])
      assert issue.line_no == 2

      assert issue.message ==
               "No other module shares the group :billing, so it orders nothing. Delete the " <>
                 "`group:` option. If another check asked for the group, first remove the " <>
                 "shared state."
    end

    test "is reported for a case template, an attribute and __MODULE__" do
      files = [
        file(
          "Mailer",
          "@group :mailer\n  use Shop.DataCase,\n    async: true,\n    group: @group"
        ),
        file("Self", use_line("async: true, group: __MODULE__"))
      ]

      assert [mailer, self] = issues(files)
      assert {mailer.line_no, self.line_no} == {3, 2}
      assert mailer.message =~ "the group :mailer,"
      assert self.message =~ "the group Self,"
    end

    test "is called __MODULE__ in a module whose name cannot be read" do
      source = """
      for name <- [:a, :b] do
        defmodule Module.concat(Shop, name) do
          use ExUnit.Case, async: true, group: __MODULE__
        end
      end
      """

      assert [issue] = issues([to_source_file(source, "test/loop_test.exs")])
      assert issue.message =~ "the group __MODULE__,"
    end
  end

  describe "members" do
    test "a second module makes a member, however it names the group" do
      ledger = use_line("async: true, group: :ledger")

      assert reported(ledger, ledger) == []

      assert reported("@group :ledger\n  " <> use_line("async: true, group: @group"), ledger) ==
               []

      assert reported(ledger, "use Shop.DataCase, async: true, group: :ledger") == []

      assert reported(
               use_line("async: true, group: __MODULE__"),
               use_line("async: true, group: First")
             ) == []
    end

    test "aliases are expanded, also with __MODULE__" do
      full = use_line("async: true, group: Shop.Ledger")

      assert reported("alias Shop.Ledger\n  " <> use_line("async: true, group: Ledger"), full) ==
               []

      assert reported(
               "alias __MODULE__.Lock\n  " <> use_line("async: true, group: Lock"),
               use_line("async: true, group: First.Lock")
             ) == []

      assert reported(
               use_line("async: true, group: __MODULE__.Lock"),
               use_line("async: true, group: First.Lock")
             ) == []
    end

    test "different groups are each reported" do
      assert reported(
               use_line("async: true, group: :billing"),
               use_line("async: true, group: :mailer")
             ) == ["first", "second"]
    end

    test "a nested module is a module of its own" do
      lines = """
      use ExUnit.Case, async: true, group: __MODULE__

        defmodule Inner do
          use ExUnit.Case, async: true, group: Outer.Inner
        end
      """

      assert [%{line_no: 2}, %{line_no: 5}] = issues([file("Outer", lines)])
    end

    test "modules generated in a loop from one use line count once" do
      source = """
      defmodule FirstLedger do
        use ExUnit.Case, async: true, group: :ledger
      end

      defmodule SecondLedger do
        use ExUnit.Case, async: true, group: :ledger
      end

      for name <- [:north, :south] do
        defmodule Module.concat(Shop, name) do
          use ExUnit.Case, async: true, group: :regions
        end
      end
      """

      assert [%{line_no: 11}] = issues([to_source_file(source, "test/many_test.exs")])
    end
  end

  describe "async and parameterize" do
    test "lines with async: false or no async: are not read" do
      billing = use_line("async: true, group: :billing")

      assert reported(billing, use_line("group: :billing")) == ["first"]
      assert reported(billing, use_line("async: false, group: :billing")) == ["first"]
      assert reported(use_line("group: :billing"), "") == []
      assert reported(use_line("async: false, group: :billing"), "") == []
    end

    test "other async: values count and are not reported" do
      assert reported("@async true\n  " <> use_line("async: @async, group: :billing"), "") == []

      assert reported(
               use_line("async: true, group: :billing"),
               use_line("async: System.schedulers() > 1, group: :billing")
             ) == []
    end

    test "parameterize: lines count and are not reported, and nil names no group" do
      parameterized = use_line("async: true, group: :rates, parameterize: [%{n: 1}]")

      assert reported(parameterized, "") == []
      assert reported(parameterized, use_line("async: true, group: :rates")) == []
      assert reported(use_line("async: true, group: nil"), "") == []
    end
  end

  describe "a group that is no literal atom" do
    test "is reported and stops the one-module findings" do
      files = [
        file("Billing", use_line("async: true, group: :billing")),
        file("Dynamic", use_line("async: true, group: String.to_atom(\"x\")"))
      ]

      assert [issue] = issues(files)
      assert issue.filename == "test/dynamic_test.exs"
      assert issue.message =~ "literal atom"
    end

    test "covers variables, interpolation, strings and attributes" do
      billing = use_line("async: true, group: :billing")

      for lines <- [
            "name = :billing\n  " <> use_line("async: true, group: name"),
            use_line("async: true, group: :\"billing_\#{System.schedulers()}\""),
            use_line("async: true, group: \"billing\""),
            "@group System.get_env(\"G\")\n  " <> use_line("async: true, group: @group"),
            use_line("async: true, group: @later") <> "\n  @later :billing",
            use_line("async: @async, group: String.to_atom(\"x\")"),
            use_line("async: true, group: String.to_atom(\"x\"), parameterize: [%{n: 1}]")
          ] do
        assert reported(billing, lines) == ["second"]
      end

      assert reported(billing, use_line("async: false, group: String.to_atom(\"x\")")) ==
               ["first"]
    end
  end

  describe "files and metadata" do
    test "a file outside included_files neither reports nor counts" do
      support =
        to_source_file(
          source("Support", "use Shop.DataCase, async: true, group: :billing"),
          "test/support/billing_case.ex"
        )

      files = [file("Billing", use_line("async: true, group: :billing")), support]

      assert [%{filename: "test/billing_test.exs"}] = issues(files)

      assert [%{filename: "test/support/billing_case.ex"}] =
               issues(files, included_files: ["test/support/**/*.ex"])
    end

    test "runs on all files as a warning" do
      assert SingletonTestGroup.run_on_all?()
      assert SingletonTestGroup.category() == :warning
    end
  end
end
