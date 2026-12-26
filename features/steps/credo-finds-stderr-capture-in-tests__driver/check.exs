check = Module.concat(["KogenCredo.Check.Warning.TestCapturesStderr"])

if match?({:error, _}, Code.ensure_loaded(check)) do
  IO.puts(:stderr, "the check #{inspect(check)} does not exist")
  System.halt(1)
end

%{"runs" => runs, "about" => about?, "check_no_atom" => check_no_atom?} =
  :stdio |> IO.read(:eof) |> Jason.decode!()

results =
  for %{"file" => file, "source" => source} <- runs do
    source_file = Credo.SourceFile.parse(source, file)
    :valid = source_file.status
    issues = Credo.Test.CheckRunner.run_check([source_file], check, [])

    %{
      findings:
        for(
          i <- issues,
          do: %{file: i.filename, line: i.line_no, message: i.message, trigger: i.trigger}
        )
    }
  end

about =
  if about? do
    {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(check)

    %{
      category: check.category(),
      priority: check.base_priority(),
      param_defaults: check.param_defaults(),
      documentation: moduledoc
    }
  end

no_atom_ok =
  if check_no_atom? do
    unique = "ZzStderrAtom#{System.unique_integer([:positive])}"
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

    source_file = Credo.SourceFile.parse(source, "test/atom_probe_test.exs")
    _ = Credo.Test.CheckRunner.run_check([source_file], check, [])

    Enum.all?(["Elixir.#{case_mod}", "Elixir.#{other_mod}"], fn full ->
      try do
        _ = String.to_existing_atom(full)
        false
      rescue
        ArgumentError -> true
      end
    end)
  end

IO.puts(
  "RESULT " <> Jason.encode!(%{results: results, about: about, no_atom_ok: no_atom_ok})
)
