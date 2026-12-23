# Reads {"files": [{"filename", "source"}]} as JSON on stdin, runs RuntimeEnvDevDefault on
# each file through Credo's own check runner and prints one marked JSON line with the findings
# per file and the module documentation.
check = KogenCredo.Check.Warning.RuntimeEnvDevDefault
%{"files" => files} = :stdio |> IO.read(:eof) |> Jason.decode!()

findings =
  for %{"filename" => filename, "source" => source} <- files do
    source_file = Credo.SourceFile.parse(source, filename)
    :valid = source_file.status

    for issue <- Credo.Test.CheckRunner.run_check(source_file, check) do
      %{
        line: issue.line_no,
        message: issue.message,
        check: inspect(issue.check),
        severity: issue.severity,
        base_priority: issue.check.base_priority()
      }
    end
  end

{:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(check)

IO.puts("FINDINGS " <> Jason.encode!(%{findings: findings, moduledoc: moduledoc}))
