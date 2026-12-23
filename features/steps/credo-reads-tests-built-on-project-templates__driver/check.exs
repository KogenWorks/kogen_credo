# Reads {"runs": [{"check", "files": [{"filename", "source"}], "case_templates": {name: kind},
# "probe_calls": [name] | null}], "docs": [module]} as JSON on stdin. Runs each check on its
# files through Credo's own check runner, giving it only the parameters that are present, and
# prints one marked JSON line with the findings per run and the documentation per module.
%{"runs" => runs, "docs" => modules} = :stdio |> IO.read(:eof) |> Jason.decode!()

findings =
  for %{"check" => check, "files" => files} = run <- runs do
    source_files =
      for %{"filename" => filename, "source" => source} <- files do
        source_file = Credo.SourceFile.parse(source, filename)
        :valid = source_file.status
        source_file
      end

    templates = Map.new(run["case_templates"], fn {name, kind} -> {name, String.to_atom(kind)} end)

    params =
      if(templates == %{}, do: [], else: [case_templates: templates]) ++
        if(run["probe_calls"], do: [probe_calls: run["probe_calls"]], else: [])

    check = Module.concat(KogenCredo.Check.Warning, check)

    for issue <- Credo.Test.CheckRunner.run_check(source_files, check, params) do
      %{filename: issue.filename, line: issue.line_no, message: issue.message}
    end
  end

docs =
  for module <- modules do
    {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(Module.concat([module]))
    moduledoc
  end

IO.puts("RESULT " <> Jason.encode!(%{findings: findings, docs: docs}))
