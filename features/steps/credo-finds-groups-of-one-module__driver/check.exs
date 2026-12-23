# Reads {"runs": [{"files": {path: source}, "params"}], "docs": boolean} as JSON on stdin;
# "params" is the text of the check's parameters as .credo.exs would hold them. Runs
# SingletonTestGroup on the files of each run through Credo's own check runner and prints one
# marked JSON line with the findings per run and, when asked, what the check says about itself.
check = Module.concat(["KogenCredo.Check.Warning.SingletonTestGroup"])

if match?({:error, _}, Code.ensure_loaded(check)) do
  IO.puts(:stderr, "the check #{inspect(check)} does not exist")
  System.halt(1)
end

%{"runs" => runs, "docs" => docs?} = :stdio |> IO.read(:eof) |> Jason.decode!()

findings =
  for %{"files" => files, "params" => text} <- runs do
    source_files =
      for {path, source} <- Enum.sort(files) do
        source_file = Credo.SourceFile.parse(source, path)
        :valid = source_file.status
        source_file
      end

    {params, _} = Code.eval_string("[" <> text <> "]")

    for issue <- Credo.Test.CheckRunner.run_check(source_files, check, params) do
      %{file: issue.filename, line: issue.line_no, message: issue.message}
    end
  end

about =
  if docs? do
    {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(check)

    %{
      category: check.category(),
      run_on_all: check.run_on_all?(),
      documentation: moduledoc
    }
  end

IO.puts("RESULT " <> Jason.encode!(%{findings: findings, about: about}))
