checks = %{
  "KogenCredo.Check.Warning.RepoAllThenTrim" => KogenCredo.Check.Warning.RepoAllThenTrim,
  "KogenCredo.Check.Warning.LimitWithoutStableOrder" =>
    KogenCredo.Check.Warning.LimitWithoutStableOrder,
  "KogenCredo.Check.Warning.RepoInLoop" => KogenCredo.Check.Warning.RepoInLoop
}

%{"runs" => runs, "docs" => doc_names} = :stdio |> IO.read(:eof) |> Jason.decode!()

to_params = fn
  params when is_map(params) ->
    Enum.map(params, fn
      {"unique_groups", groups} ->
        {:unique_groups, groups}

      {"unique_groups_atoms", groups} ->
        {:unique_groups, Enum.map(groups, fn g -> Enum.map(g, &String.to_atom/1) end)}

      {"unique_fields", fields} ->
        {:unique_fields, fields}
    end)

  _ ->
    []
end

findings =
  for %{"check" => check_name, "filename" => filename, "source" => source} = run <- runs do
    check = Map.fetch!(checks, check_name)
    params = to_params.(Map.get(run, "params", %{}))
    source_file = Credo.SourceFile.parse(source, filename)
    :valid = source_file.status

    for issue <- Credo.Test.CheckRunner.run_check(source_file, check, params) do
      %{line: issue.line_no, message: issue.message, trigger: issue.trigger}
    end
  end

docs =
  Map.new(doc_names, fn check_name ->
    check = Map.fetch!(checks, check_name)
    {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(check)
    {check_name, moduledoc}
  end)

IO.puts("FINDINGS " <> Jason.encode!(%{findings: findings, docs: docs}))
