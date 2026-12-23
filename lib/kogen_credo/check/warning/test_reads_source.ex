defmodule KogenCredo.Check.Warning.TestReadsSource do
  use Credo.Check,
    base_priority: :low,
    category: :warning,
    param_defaults: [source_paths: ["lib", "docs", "priv/repo/migrations"]],
    explanations: [
      check: """
      A test that asserts words of a source file, a migration or a document tests
      no behaviour. It fails when someone rewrites a sentence and passes when the
      product is broken.

      **Bad:**
      ```elixir
      test "documents the error" do
        assert File.read!("docs/protocol.md") =~ "invalid_input"
      end
      ```

      **Good:**
      ```elixir
      test "serves the guide", %{conn: conn} do
        expected = File.read!("docs/guide.md")
        assert get(conn, "/guide").resp_body == expected
      end
      ```

      Read are files ending in `_test.exs`. The check reports a call of
      `File.read`, `File.read!` or `File.stream!`, also piped, whose path is
      known from the source and is source or prose: it lies under one of
      `source_paths` (default `["lib", "docs", "priv/repo/migrations"]`), or it
      ends in `.md` and lies under neither `priv` nor `test`. A file ending in
      `.json`, a file under `test` and a path with any unknown part are never
      reported.

      A path is known when it is a string literal, a module attribute holding a
      known value, a variable bound once in the same function to a known value,
      `Path.join` or `Path.expand` of known values and `__DIR__`, or the first
      element taken with `hd` or `List.first` from `Path.wildcard` of a literal
      pattern. A resolved path lies under an entry of `source_paths` (or under
      `priv` or `test`) when it equals the entry or starts with the entry and a
      slash, counted from the folder Credo runs in.

      One use is allowed: the whole text is compared with what something else
      produced, for example a served document. The read is itself one side of
      `==`, `===`, `!=` or `!==`, or is bound to a variable used only as such a
      side, and the other side is not text written in the test (a literal or an
      attribute holding one).

      Limits: a path handed in by a caller or taken from data is missed, as are
      reads in support modules.

      Configuration: enable this check in `.credo.exs`, and change
      `source_paths` if the project's sources lie elsewhere. A test of a tool
      whose subject really is source text passes it to the tool as a file in a
      temporary folder that the test writes. A project that turns the check on
      repairs its existing findings, or lists them for repair, in a request of
      its own; it never silences them.
      """,
      params: [
        source_paths: """
        Folders from the folder Credo runs in whose files count as source or prose.
        """
      ]
    ]

  alias KogenCredo.CoreSupport.Aliases
  alias KogenCredo.CoreSupport.Ast
  alias KogenCredo.CoreSupport.Settings

  @definers [:def, :defp, :defmacro, :defmacrop]
  @test_blocks [:test, :feature, :property, :setup, :setup_all]
  @pattern_macros [:assert_receive, :assert_received, :destructure]
  @reads [:read, :read!, :stream!]
  @compare_ops [:==, :===, :!=, :!==]

  @doc false
  @impl Credo.Check
  def run(%SourceFile{filename: filename} = source_file, params) do
    if String.ends_with?(filename, "_test.exs"),
      do: issues(source_file, params),
      else: []
  end

  defp issues(source_file, params) do
    ast =
      source_file
      |> SourceFile.ast()
      |> Ast.expand_pipes()

    env = env(ast, source_file.filename)

    source_paths =
      params
      |> Params.get(:source_paths, __MODULE__)
      |> Settings.strings!(:source_paths)
      |> Enum.map(&from_root(&1, env))

    issue_meta = IssueMeta.for(source_file, params)

    ast
    |> findings(env)
    |> Enum.filter(&source_or_prose?(&1.path, source_paths))
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp env(ast, filename) do
    root = File.cwd!()
    folder = Path.dirname(filename)

    %{aliases: Aliases.build(ast), root: root, dir: Path.expand(folder, root)}
  end

  defp from_root(path, %{root: root}) do
    path
    |> Path.expand(root)
    |> Path.relative_to(root)
  end

  defp under?(path, entries),
    do: Enum.any?(entries, &(path == &1 or String.starts_with?(path, &1 <> "/")))

  defp source_or_prose?(path, source_paths) do
    cond do
      String.ends_with?(path, ".json") -> false
      under?(path, ["test"]) -> false
      under?(path, source_paths) -> true
      String.ends_with?(path, ".md") and not under?(path, ["priv"]) -> true
      true -> false
    end
  end

  defp issue(issue_meta, %{line: line, call: call, path: path}) do
    format_issue(issue_meta,
      message:
        "`#{call}` reads #{path}. A test must assert what the product does, not the words " <>
          "of a file; a one-time proof about a change belongs to that change, not to the suite.",
      trigger: call,
      line_no: line
    )
  end

  # -- modules and scopes ----------------------------------------------------

  defp findings(body, env) do
    state = new_state()
    done = walk(body, bindings([], body), env, state)
    unallowed_reads(done) ++ done.nested
  end

  defp new_state do
    %{attrs: %{}, reads: [], var_uses: %{}, nested: []}
  end

  defp unallowed_reads(state) do
    state.reads
    |> Enum.reverse()
    |> Enum.reject(&allowed_read?(&1, state.var_uses))
  end

  defp allowed_read?(%{direct_allowed?: true}, _), do: true

  defp allowed_read?(%{bound_to: name}, var_uses) when is_atom(name) and not is_nil(name) do
    case Map.get(var_uses, name, []) do
      [_ | _] = uses -> Enum.all?(uses, &(&1 == {:compare, false}))
      [] -> false
    end
  end

  defp allowed_read?(_, _), do: false

  defp function_scope({definer, _, [head, body]}) when definer in @definers,
    do: {parameters(head), [head, body]}

  defp function_scope({block, _, [_ | _] = args}) when block in @test_blocks do
    case List.last(args) do
      [{:do, _} | _] -> {Enum.drop(args, -1), args}
      _ -> nil
    end
  end

  defp function_scope(_), do: nil

  defp parameters({:when, _, [call, _]}), do: parameters(call)
  defp parameters({_, _, args}) when is_list(args), do: args
  defp parameters(_), do: []

  # -- variables -------------------------------------------------------------

  defp bindings(patterns, body), do: bind(body, bind_pattern(patterns, %{}))

  defp bind({skipped, _, _}, acc) when skipped in [:quote, :defmodule], do: acc

  defp bind({:=, _, [{name, _, context}, value]}, acc) when is_atom(context),
    do: bind(value, add_binding(acc, name, {:value, value}))

  defp bind({operator, _, [pattern, value]}, acc) when operator in [:=, :<-],
    do: bind(value, bind_pattern(pattern, acc))

  defp bind({:cond, _, [[do: clauses]]}, acc), do: bind_expressions(clauses, acc)
  defp bind({:after, [{:->, _, _} | _] = clauses}, acc), do: bind_expressions(clauses, acc)

  defp bind({:->, _, [patterns, body]}, acc), do: bind(body, bind_pattern(patterns, acc))

  defp bind({macro, _, [pattern | rest]}, acc) when macro in @pattern_macros,
    do: bind(rest, bind_pattern(pattern, acc))

  defp bind({form, _, args} = node, acc) do
    if function_scope(node),
      do: acc,
      else: bind(args, bind(form, acc))
  end

  defp bind({left, right}, acc), do: bind(right, bind(left, acc))
  defp bind(list, acc) when is_list(list), do: Enum.reduce(list, acc, &bind/2)
  defp bind(_, acc), do: acc

  defp bind_expressions(clauses, acc) do
    Enum.reduce(clauses, acc, fn {:->, _, [left, right]}, inner ->
      bind(right, bind(left, inner))
    end)
  end

  defp bind_pattern({operator, _, _}, acc) when operator in [:^, :@], do: acc

  defp bind_pattern({:when, _, parts}, acc) do
    parts
    |> Enum.drop(-1)
    |> bind_pattern(acc)
  end

  defp bind_pattern({name, _, context}, acc) when is_atom(name) and is_atom(context),
    do: add_binding(acc, name, :pattern)

  defp bind_pattern({form, _, args}, acc), do: bind_pattern(args, bind_pattern(form, acc))
  defp bind_pattern({left, right}, acc), do: bind_pattern(right, bind_pattern(left, acc))
  defp bind_pattern(list, acc) when is_list(list), do: Enum.reduce(list, acc, &bind_pattern/2)
  defp bind_pattern(_, acc), do: acc

  defp add_binding(acc, name, binding), do: Map.update(acc, name, [binding], &[binding | &1])

  defp single_binding?(vars, name) do
    case vars do
      %{^name => [_]} -> true
      _ -> false
    end
  end

  # -- walk ------------------------------------------------------------------

  defp walk(node, vars, env, state, ctx \\ %{direct_allowed?: false, bound_to: nil})

  defp walk({:quote, _, _}, _, _, state, _), do: state

  defp walk({:defmodule, _, [_, [do: body]]}, _, env, state, _),
    do: %{state | nested: state.nested ++ findings(body, env)}

  defp walk({:@, _, [{name, _, [value]}]}, vars, env, state, _) do
    walked = walk(value, vars, env, state)
    known = known(value, vars, env, walked.attrs)

    attribute(name, known, walked)
  end

  defp walk(node, vars, env, state, ctx) do
    case function_scope(node) do
      {patterns, parts} ->
        inner_state = %{state | reads: [], var_uses: %{}}
        walked = walk(parts, bindings(patterns, parts), env, inner_state)
        kept = unallowed_reads(walked)
        %{state | reads: Enum.reverse(kept) ++ state.reads, nested: walked.nested}

      nil ->
        walk_node(node, vars, env, state, ctx)
    end
  end

  defp walk_node({op, _, [left, right]}, vars, env, state, _) when op in @compare_ops do
    right_is_text? = test_text?(right, state.attrs)
    left_is_text? = test_text?(left, state.attrs)

    state = walk_compare_side(left, right_is_text?, vars, env, state)
    walk_compare_side(right, left_is_text?, vars, env, state)
  end

  defp walk_node({:=, _, [{name, _, context}, value]}, vars, env, state, _)
       when is_atom(name) and is_atom(context) do
    bound_to = if single_binding?(vars, name), do: name, else: nil
    walk(value, vars, env, state, %{direct_allowed?: false, bound_to: bound_to})
  end

  defp walk_node({name, _, context}, _, _, state, _) when is_atom(name) and is_atom(context),
    do: record_var_use(state, name, :other)

  defp walk_node({{:., _, [module, fun]}, meta, args}, vars, env, state, ctx) do
    noted = note_read(module, fun, args, meta[:line], vars, env, state, ctx)
    walk([module | args], vars, env, noted)
  end

  defp walk_node({form, _, args}, vars, env, state, _),
    do: walk(args, vars, env, walk(form, vars, env, state))

  defp walk_node({left, right}, vars, env, state, _),
    do: walk(right, vars, env, walk(left, vars, env, state))

  defp walk_node(list, vars, env, state, _) when is_list(list),
    do: Enum.reduce(list, state, &walk(&1, vars, env, &2))

  defp walk_node(_, _, _, state, _), do: state

  defp walk_compare_side({name, _, context}, other_is_text?, _, _, state)
       when is_atom(name) and is_atom(context),
       do: record_var_use(state, name, {:compare, other_is_text?})

  defp walk_compare_side(side, other_is_text?, vars, env, state),
    do: walk(side, vars, env, state, %{direct_allowed?: not other_is_text?, bound_to: nil})

  defp record_var_use(state, name, use),
    do: %{state | var_uses: Map.update(state.var_uses, name, [use], &[use | &1])}

  defp attribute(name, {:ok, value}, state),
    do: %{state | attrs: Map.put(state.attrs, name, value)}

  defp attribute(name, :error, state),
    do: %{state | attrs: Map.delete(state.attrs, name)}

  defp test_text?(text, _) when is_binary(text), do: true

  defp test_text?({sigil, _, [{:<<>>, _, [text]}, []]}, _)
       when sigil in [:sigil_s, :sigil_S] and is_binary(text),
       do: true

  defp test_text?({:@, _, [{name, _, context}]}, attrs) when is_atom(context),
    do: Map.has_key?(attrs, name)

  defp test_text?(_, _), do: false

  # -- reads -----------------------------------------------------------------

  defp note_read(module, fun, [source | _], line, vars, env, state, ctx) when fun in @reads do
    with "File" <- Aliases.resolve(module, env.aliases),
         {:ok, path} <- known(source, vars, env, state.attrs) do
      call = "#{Macro.to_string(module)}.#{fun}"

      read = %{
        line: line,
        call: call,
        path: from_root(path, env),
        direct_allowed?: ctx.direct_allowed?,
        bound_to: ctx.bound_to
      }

      %{state | reads: [read | state.reads]}
    else
      _ -> state
    end
  end

  defp note_read(_, _, _, _, _, _, state, _), do: state

  # -- known values ----------------------------------------------------------

  defp known(text, _, _, _) when is_binary(text), do: {:ok, text}

  defp known({sigil, _, [{:<<>>, _, [text]}, []]}, _, _, _)
       when sigil in [:sigil_s, :sigil_S] and is_binary(text),
       do: {:ok, text}

  defp known({:__DIR__, _, context}, _, env, _) when is_atom(context), do: {:ok, env.dir}

  defp known({:@, _, [{name, _, context}]}, _, _, attrs) when is_atom(context),
    do: Map.fetch(attrs, name)

  defp known({name, _, context}, vars, env, attrs) when is_atom(name) and is_atom(context) do
    case vars do
      %{^name => [{:value, value}]} -> known(value, Map.delete(vars, name), env, attrs)
      _ -> :error
    end
  end

  defp known({:hd, _, [arg]}, _, env, _), do: wildcard_pattern(arg, env)

  defp known({{:., _, [module, fun]}, _, args}, vars, env, attrs) do
    case {Aliases.resolve(module, env.aliases), fun, args} do
      {"Path", join_or_expand, _} when join_or_expand in [:join, :expand] ->
        path_call(join_or_expand, args, &known(&1, vars, env, attrs), env)

      {"Kernel", :hd, [arg]} ->
        wildcard_pattern(arg, env)

      {"List", :first, [arg | _]} ->
        wildcard_pattern(arg, env)

      _ ->
        :error
    end
  end

  defp known(_, _, _, _), do: :error

  defp wildcard_pattern({{:., _, [module, :wildcard]}, _, [pattern | _]}, env) do
    if Aliases.resolve(module, env.aliases) == "Path",
      do: literal_string(pattern),
      else: :error
  end

  defp wildcard_pattern(_, _), do: :error

  defp literal_string(text) when is_binary(text), do: {:ok, text}

  defp literal_string({sigil, _, [{:<<>>, _, [text]}, []]})
       when sigil in [:sigil_s, :sigil_S] and is_binary(text),
       do: {:ok, text}

  defp literal_string(_), do: :error

  defp path_call(:join, [[_ | _] = parts], value, _) do
    with {:ok, texts} <- all_known(parts, value), do: {:ok, Path.join(texts)}
  end

  defp path_call(:join, [left, right], value, _) do
    with {:ok, texts} <- all_known([left, right], value), do: {:ok, Path.join(texts)}
  end

  defp path_call(:expand, [path], value, env) do
    with {:ok, text} <- value.(path), do: {:ok, Path.expand(text, env.root)}
  end

  defp path_call(:expand, [path, folder], value, env) do
    with {:ok, [text, base]} <- all_known([path, folder], value),
         do: {:ok, Path.expand(text, Path.expand(base, env.root))}
  end

  defp path_call(_, _, _, _), do: :error

  defp all_known(expressions, value) do
    results = Enum.map(expressions, value)

    if Enum.all?(results, &match?({:ok, _}, &1)),
      do: {:ok, Enum.map(results, &elem(&1, 1))},
      else: :error
  end
end
