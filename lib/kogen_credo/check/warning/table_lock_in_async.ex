defmodule KogenCredo.Check.Warning.TableLockInAsync do
  use Credo.Check,
    base_priority: :low,
    category: :warning,
    param_defaults: [
      case_templates: ["DataCase", "ConnCase", "LiveCase", "FeatureCase"],
      isolated_tags: [],
      wrappers: [],
      probe_calls: []
    ],
    explanations: [
      check: """
      Database tests that run at the same time share one database, each inside a
      transaction that is undone at its end. A test that creates a trigger or
      changes a table keeps a lock on that table until its transaction ends.
      Other tests that write to the table wait, or the database stops one of
      them with a deadlock (PostgreSQL error 40P01).

      **Bad:**
      ```elixir
      use MyApp.DataCase, async: true

      test "orders are away" do
        MyApp.Repo.query!("ALTER TABLE orders RENAME TO orders_away")
      end
      ```

      **Good:** give the test a schema or database of its own, or keep the module
      serial (`async: false`) and write down the reason.

      Read are modules that use a case template listed in `case_templates` with a
      literal `async: true`. In their tests, setup blocks and functions, a call of
      `query` or `query!` that names a module ending in `Repo` as receiver or
      argument is reported when its literal statement starts with `CREATE TRIGGER`,
      `CREATE OR REPLACE TRIGGER`, `CREATE CONSTRAINT TRIGGER`, `DROP TRIGGER`,
      `ALTER TABLE`, `DROP TABLE`, `CREATE INDEX`, `CREATE UNIQUE INDEX`,
      `DROP INDEX`, `TRUNCATE` or `LOCK TABLE`. `CREATE INDEX CONCURRENTLY` and
      `CREATE FUNCTION` are not reported.

      Limits: the check is syntactic. A statement built in a variable or a module
      attribute is not followed, and neither is a statement in a helper module. A
      function listed in `wrappers` is trusted: a trigger created inside it still
      blocks other writers for as long as the wrapper runs, and is not reported.
      """,
      params: [
        case_templates: """
        Last name parts of the case templates whose `async: true` modules are read.
        """,
        isolated_tags: """
        Tags, as atoms, that mark a module, describe block or test as isolated from
        other tests. What they mark is not reported.
        """,
        wrappers: """
        Names of functions, called locally or remotely, whose arguments are trusted
        and not reported.
        """,
        probe_calls: """
        Names of calls such as `"Shop.Probe.run!"` that run a function of the test
        module in a database of its own. A function whose name is passed as an atom
        to one of them is not read.
        """
      ]
    ]

  alias KogenCredo.CoreSupport.Ast
  alias KogenCredo.QuerySupport
  alias KogenCredo.SafetySupport
  alias KogenCredo.TestModuleInfo

  @test_blocks [:test, :feature, :property]

  # The interpolated parts of a statement. No locking words contain it.
  @gap "{}"

  @locking ~r/\A\s*(CREATE\s+(OR\s+REPLACE\s+|CONSTRAINT\s+)?TRIGGER|DROP\s+TRIGGER|ALTER\s+TABLE|DROP\s+TABLE|CREATE\s+INDEX(?!\s+CONCURRENTLY\b)|CREATE\s+UNIQUE\s+INDEX|DROP\s+INDEX|TRUNCATE|LOCK\s+TABLE)\b/i

  @doc false
  @spec run(Credo.SourceFile.t(), keyword()) :: [Credo.Issue.t()]
  def run(%Credo.SourceFile{} = source_file, params) do
    case QuerySupport.expanded_ast(source_file) do
      nil -> []
      ast -> issues(ast, IssueMeta.for(source_file, params), config(ast, params))
    end
  end

  defp config(ast, params) do
    wrappers = Params.get(params, :wrappers, __MODULE__)

    %{
      aliases: SafetySupport.aliases(ast),
      case_templates: Params.get(params, :case_templates, __MODULE__),
      isolated_tags: Params.get(params, :isolated_tags, __MODULE__),
      wrappers: QuerySupport.names(wrappers),
      probe_calls: Params.get(params, :probe_calls, __MODULE__)
    }
  end

  defp issues(ast, issue_meta, config) do
    for {_, _, body} <- Ast.modules(ast),
        read_module?(body, config),
        {line, fun, words} <- module_hits(body, config) do
      issue(issue_meta, line, fun, words)
    end
  end

  defp issue(issue_meta, line, fun, words) do
    format_issue(issue_meta,
      message:
        "#{words} in an async test locks the table until the test's transaction ends and blocks " <>
          "other tests that write to the table. Give the test a schema or database of its own, " <>
          "or make the module serial and state the reason.",
      trigger: to_string(fun),
      line_no: line
    )
  end

  # -- modules ---------------------------------------------------------------

  defp read_module?(body, config) do
    body
    |> statements()
    |> Enum.any?(&async_template?(&1, config))
  end

  defp async_template?({:use, _, [{:__aliases__, _, parts}, opts]}, config) when is_list(opts) do
    last_part(parts, config) in config.case_templates and {:async, true} in opts
  end

  defp async_template?(_, _), do: false

  # The last name part of an alias after expansion, or `nil` when it is not a literal.
  defp last_part(parts, config) do
    last =
      parts
      |> SafetySupport.expand(config.aliases)
      |> List.last()

    if is_atom(last), do: Atom.to_string(last)
  end

  defp module_hits(body, config) do
    body
    |> TestModuleInfo.strip_out_of_scope()
    |> TestModuleInfo.strip_probed(config.aliases, config.probe_calls)
    |> block_hits(:moduletag, config)
  end

  # -- blocks and tags -------------------------------------------------------

  # A module or describe body: `block_tag` is the attribute that covers all of it.
  defp block_hits(block, block_tag, config) do
    stmts = statements(block)

    if Enum.any?(stmts, &isolated_attribute?(&1, block_tag, config)),
      do: [],
      else: statement_hits(stmts, config)
  end

  # `@tag` covers the next test of the same block only.
  defp statement_hits(stmts, config) do
    {hits, _} =
      Enum.flat_map_reduce(stmts, false, fn
        {test, _, [_ | _]}, tagged? when test in @test_blocks and tagged? ->
          {[], false}

        {test, _, [_ | _]} = node, _ when test in @test_blocks ->
          {hits(node, config), false}

        node, tagged? ->
          {hits(node, config), tagged? or isolated_attribute?(node, :tag, config)}
      end)

    hits
  end

  defp isolated_attribute?({:@, _, [{name, _, [value]}]}, name, config) do
    value
    |> List.wrap()
    |> Enum.any?(fn
      {key, _} -> key in config.isolated_tags
      tag -> tag in config.isolated_tags
    end)
  end

  defp isolated_attribute?(_, _, _), do: false

  defp statements({:__block__, _, stmts}), do: stmts
  defp statements(stmt), do: [stmt]

  # -- calls -----------------------------------------------------------------

  # Module attributes are values, not statements a test runs.
  defp hits({:@, _, _}, _), do: []

  defp hits({:describe, _, [_, [do: block]]}, config),
    do: block_hits(block, :describetag, config)

  # A function head is a pattern, not a call.
  defp hits({definer, _, [_, body]}, config) when definer in [:def, :defp],
    do: hits(body, config)

  defp hits({:__block__, _, stmts}, config), do: statement_hits(stmts, config)

  defp hits({callee, meta, args}, config) when is_list(args) do
    name = call_name(callee)

    if wrapper?(name, config),
      do: [],
      else: query_hit(name, callee, meta, args, config) ++ hits([callee | args], config)
  end

  defp hits({left, right}, config), do: hits(left, config) ++ hits(right, config)
  defp hits(list, config) when is_list(list), do: Enum.flat_map(list, &hits(&1, config))
  defp hits(_, _), do: []

  defp call_name({:., _, [_, name]}) when is_atom(name), do: name
  defp call_name(name) when is_atom(name), do: name
  defp call_name(_), do: nil

  defp wrapper?(name, config), do: QuerySupport.listed?(name, config.wrappers)

  defp query_hit(name, callee, meta, args, config) when name in [:query, :query!] do
    words =
      args
      |> Enum.find_value(&literal_text/1)
      |> locking_words()

    names_repo? =
      callee
      |> operands(args)
      |> Enum.any?(&repo?(&1, config))

    if words && names_repo?, do: [{meta[:line], name, words}], else: []
  end

  defp query_hit(_, _, _, _, _), do: []

  # The receiver and the arguments of a call: the repo may be any of them.
  defp operands({:., _, [receiver, _]}, args), do: [receiver | args]
  defp operands(_, args), do: args

  defp repo?({:__aliases__, _, parts}, config) do
    case last_part(parts, config) do
      nil -> false
      last -> String.ends_with?(last, "Repo")
    end
  end

  defp repo?(_, _), do: false

  # The text of a string, heredoc or `s` sigil written in the call, else `nil`.
  defp literal_text(text) when is_binary(text), do: text

  defp literal_text({sigil, _, [{:<<>>, _, _} = string, _]}) when sigil in [:sigil_s, :sigil_S],
    do: literal_text(string)

  defp literal_text({:<<>>, _, parts}),
    do: Enum.map_join(parts, &if(is_binary(&1), do: &1, else: @gap))

  defp literal_text(_), do: nil

  # The first words of a statement that locks a table, else `nil`.
  defp locking_words(nil), do: nil

  defp locking_words(text) do
    case Regex.run(@locking, text) do
      [_, words | _] ->
        words
        |> String.upcase()
        |> String.split()
        |> Enum.join(" ")

      nil ->
        nil
    end
  end
end
