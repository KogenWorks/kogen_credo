# Reads {"runs": [{"check", "files": [{"filename", "source"}], "params": {...}}], "docs": [module]}
# as JSON on stdin. Runs each check through Credo's check runner (catching exceptions so the caller
# can assert on them) and prints one marked JSON line with results and @moduledoc strings.
%{"runs" => runs, "docs" => modules} = :stdio |> IO.read(:eof) |> Jason.decode!()

build_params = fn params ->
  allowed_atoms = Enum.map(params["allowed_modules_atoms"] || [], &Module.concat([&1]))
  allowed_strings = params["allowed_modules_strings"] || []

  allowed_opt =
    if allowed_atoms != [] or allowed_strings != [],
      do: [allowed_modules: allowed_atoms ++ allowed_strings],
      else: []

  domains_opt =
    case params["domains"] do
      list when is_list(list) ->
        [
          domains:
            Enum.map(list, fn d ->
              [
                name: d["name"],
                namespace: Module.concat([d["namespace"]]),
                paths: d["paths"]
              ]
            end)
        ]

      _ ->
        []
    end

  shared_opt =
    case params["shared"] do
      list when is_list(list) -> [shared: Enum.map(list, &Module.concat([&1]))]
      _ -> []
    end

  allowed_opt ++ domains_opt ++ shared_opt
end

results =
  for %{"check" => check, "files" => files} = run <- runs do
    source_files =
      for %{"filename" => filename, "source" => source} <- files do
        source_file = Credo.SourceFile.parse(source, filename)
        :valid = source_file.status
        source_file
      end

    params = build_params.(run["params"] || %{})
    check_mod = Module.concat(KogenCredo.Check.Warning, check)

    try do
      findings =
        for issue <- Credo.Test.CheckRunner.run_check(source_files, check_mod, params) do
          %{
            filename: issue.filename,
            line: issue.line_no,
            trigger: issue.trigger,
            message: issue.message
          }
        end

      %{error: nil, findings: findings}
    rescue
      e -> %{error: Exception.format(:error, e), findings: []}
    end
  end

docs =
  for module <- modules do
    {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(Module.concat([module]))
    moduledoc
  end

IO.puts("RESULT " <> Jason.encode!(%{results: results, docs: docs}))
