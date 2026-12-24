# Reads {"runs": [{"file", "source", "start_calls"}], "about": boolean} as JSON on stdin. Runs
# UnlistedStartHelper on each source through Credo's own check runner and prints one marked
# JSON line with the findings or the raised error per run and, when asked, what the check
# publishes about itself. A run whose "start_calls" is null leaves the setting at its default.
check = Module.concat(["KogenCredo.Check.Warning.UnlistedStartHelper"])

if match?({:error, _}, Code.ensure_loaded(check)) do
  IO.puts(:stderr, "the check #{inspect(check)} does not exist")
  System.halt(1)
end

%{"runs" => runs, "about" => about?} = :stdio |> IO.read(:eof) |> Jason.decode!()

results =
  for %{"file" => file, "source" => source, "start_calls" => start_calls} <- runs do
    source_file = Credo.SourceFile.parse(source, file)
    :valid = source_file.status
    params = if start_calls, do: [start_calls: start_calls], else: []

    try do
      # Credo's runner runs a check in a linked process, so a refused setting is read from the
      # check itself before the runner gets the file.
      check.run(source_file, params)
    rescue
      error -> %{error: inspect(error.__struct__)}
    else
      _ ->
        issues = Credo.Test.CheckRunner.run_check([source_file], check, params)

        %{
          findings: for(i <- issues, do: %{file: i.filename, line: i.line_no, message: i.message})
        }
    end
  end

about =
  if about? do
    {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(check)
    sibling = Module.concat(["KogenCredo.Check.Warning.TestStartsOsProcess"])

    %{
      category: check.category(),
      priority: check.base_priority(),
      sibling_priority: sibling.base_priority(),
      documentation: moduledoc
    }
  end

IO.puts("RESULT " <> Jason.encode!(%{results: results, about: about}))
