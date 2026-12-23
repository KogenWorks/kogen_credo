# Reads {"runs": [{"file", "source"}], "docs": boolean} as JSON on stdin. Runs
# SelfWrittenExpectation on each source through Credo's own check runner and prints one marked
# JSON line with the findings per run and, when asked, the category and published documentation.
check = Module.concat(["KogenCredo.Check.Warning.SelfWrittenExpectation"])

if match?({:error, _}, Code.ensure_loaded(check)) do
  IO.puts(:stderr, "the check #{inspect(check)} does not exist")
  System.halt(1)
end

%{"runs" => runs, "docs" => docs?} = :stdio |> IO.read(:eof) |> Jason.decode!()

findings =
  for %{"file" => file, "source" => source} <- runs do
    source_file = Credo.SourceFile.parse(source, file)
    :valid = source_file.status

    for issue <- Credo.Test.CheckRunner.run_check([source_file], check, []) do
      %{line: issue.line_no, message: issue.message}
    end
  end

about =
  if docs? do
    {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(check)
    %{category: check.category(), documentation: moduledoc}
  end

IO.puts("RESULT " <> Jason.encode!(%{findings: findings, about: about}))
