# Reads {"runs": [{"file", "source", "params"}], "docs": boolean} as JSON on stdin; "params" is
# the text of the check's parameters as .credo.exs would hold them. Runs UndeclaredTestInput on
# each source through Credo's own check runner and prints one marked JSON line with the findings
# per run and, when asked, the category and the published documentation of the check.
check = Module.concat(["KogenCredo.Check.Warning.UndeclaredTestInput"])

if match?({:error, _}, Code.ensure_loaded(check)) do
  IO.puts(:stderr, "the check #{inspect(check)} does not exist")
  System.halt(1)
end

%{"runs" => runs, "docs" => docs?} = :stdio |> IO.read(:eof) |> Jason.decode!()

findings =
  for %{"file" => file, "source" => source, "params" => text} <- runs do
    source_file = Credo.SourceFile.parse(source, file)
    :valid = source_file.status
    {params, _} = Code.eval_string("[" <> text <> "]")

    for issue <- Credo.Test.CheckRunner.run_check([source_file], check, params) do
      %{line: issue.line_no, message: issue.message}
    end
  end

about =
  if docs? do
    {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(check)
    %{category: check.category(), documentation: moduledoc}
  end

IO.puts("RESULT " <> Jason.encode!(%{findings: findings, about: about}))
