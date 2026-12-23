# Reads {"files": [{"filename", "source"}], "report_kept_errors": boolean} as JSON on stdin,
# runs BroadRescue on each file through Credo's own check runner, with the parameter only when
# it is true, and prints one marked JSON line with the findings per file and the module
# documentation.
check = KogenCredo.Check.Warning.BroadRescue

%{"files" => files, "report_kept_errors" => report_kept_errors} =
  :stdio |> IO.read(:eof) |> Jason.decode!()

params = if report_kept_errors, do: [report_kept_errors: true], else: []

findings =
  for %{"filename" => filename, "source" => source} <- files do
    source_file = Credo.SourceFile.parse(source, filename)
    :valid = source_file.status

    for issue <- Credo.Test.CheckRunner.run_check(source_file, check, params) do
      %{line: issue.line_no, message: issue.message}
    end
  end

{:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(check)

IO.puts("FINDINGS " <> Jason.encode!(%{findings: findings, moduledoc: moduledoc}))
