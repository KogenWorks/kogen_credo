# Reads {"runs": [{"file", "source", "start_calls"}], "docs": boolean} as JSON on stdin. Runs
# TestStartsOsProcess on each source through Credo's own check runner and prints one marked
# JSON line with the findings per run and, when asked, the category and published documentation.
# A run whose "start_calls" is null leaves the setting at its default.
check = Module.concat(["KogenCredo.Check.Warning.TestStartsOsProcess"])

if match?({:error, _}, Code.ensure_loaded(check)) do
  IO.puts(:stderr, "the check #{inspect(check)} does not exist")
  System.halt(1)
end

%{"runs" => runs, "docs" => docs?} = :stdio |> IO.read(:eof) |> Jason.decode!()

findings =
  for %{"file" => file, "source" => source, "start_calls" => start_calls} <- runs do
    source_file = Credo.SourceFile.parse(source, file)
    :valid = source_file.status
    params = if start_calls, do: [start_calls: start_calls], else: []

    for issue <- Credo.Test.CheckRunner.run_check([source_file], check, params) do
      %{file: issue.filename, line: issue.line_no, message: issue.message}
    end
  end

about =
  if docs? do
    {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(check)
    %{category: check.category(), documentation: moduledoc}
  end

IO.puts("RESULT " <> Jason.encode!(%{findings: findings, about: about}))
