defmodule KogenCredo.Check.Warning.UndeclaredTestInput do
  use Credo.Check,
    base_priority: :low,
    category: :warning,
    param_defaults: [input_paths: ["lib", "priv", "docs", "scripts", "config", "README.md"]],
    explanations: [
      check: """
      `mix test --stale` decides from compiled references which test files to run.
      A test that reads a repository file, such as a manifest, is not rerun when
      only that file changes, unless its module declares the file with
      `@external_resource`.

      **Bad:**
      ```elixir
      test "lists tools" do
        assert File.read!("priv/tools.json") =~ "add"
      end
      ```

      **Good:**
      ```elixir
      @external_resource "priv/tools.json"

      test "lists tools" do
        assert File.read!("priv/tools.json") =~ "add"
      end
      ```

      Read are files ending in `_test.exs`. A read is a call of `File.read`,
      `File.read!`, `File.stream!`, `File.open`, `File.open!`, `File.cp`,
      `File.cp!`, `File.cp_r`, `File.cp_r!`, `Code.require_file`,
      `Code.eval_file` or `Code.compile_file`, also piped. The path is the first
      argument. `File.open` and `File.stream!` with a literal `:write` or
      `:append` mode are not reads.

      A path is known when it is a string literal, a module attribute holding a
      known value, a variable bound once in the same function to a known value,
      or `Path.join` or `Path.expand` of known values and `__DIR__`. A plain
      relative path counts from the folder Credo runs in, a path built on
      `__DIR__` from the folder of the test file, and the second argument of a
      `Code` call is the folder its first argument counts from.

      A known path under an entry of `input_paths` is reported unless the same
      module declares exactly that file with `@external_resource`. A read
      outside every module is reported; move it into the module that declares
      the file. `mix.exs` is not in the default `input_paths`, because
      `mix test --stale` already reruns everything when it changes.

      Limits: a path handed in by a caller or taken from data, such as the result
      of `Application.app_dir`, is missed. Folder listings (`File.ls`,
      `Path.wildcard`) are not read, because one attribute cannot name a set of
      files. Reads in support modules and by programs the test starts are not
      seen.
      """,
      params: [
        input_paths: """
        Folders and single files of the repository, from the folder Credo runs in,
        whose reads need a declaration.
        """
      ]
    ]

  alias KogenCredo.CoreSupport.Aliases
  alias KogenCredo.CoreSupport.Ast
  alias KogenCredo.CoreSupport.Settings

  @definers [:def, :defp, :defmacro, :defmacrop]
  @test_blocks [:test, :feature, :property, :setup, :setup_all]
  @pattern_macros [:assert_receive, :assert_received, :destructure]
  @plain_reads [:read, :read!, :cp, :cp!, :cp_r, :cp_r!]
  @moded_reads [:open, :open!, :stream!]
  @code_reads [:require_file, :eval_file, :compile_file]
  @write_modes [:write, :append]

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

    inputs =
      params
      |> Params.get(:input_paths, __MODULE__)
      |> Settings.strings!(:input_paths)
      |> Enum.map(&from_root(&1, env))

    issue_meta = IssueMeta.for(source_file, params)

    ast
    |> findings(env, false)
    |> Enum.filter(&under?(&1.path, inputs))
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

  defp under?(path, inputs),
    do: Enum.any?(inputs, &(path == &1 or String.starts_with?(path, &1 <> "/")))

  defp issue(issue_meta, %{line: line, call: call, path: path, in_module?: in_module?}) do
    declaration = "`@external_resource #{inspect(path)}`"

    repair =
      if in_module?,
        do: "Add #{declaration} to this module.",
        else: "Move the read into the test module and add #{declaration} there."

    format_issue(issue_meta,
      message:
        "`#{call}` reads #{path}, which is not declared, so `mix test --stale` does not rerun " <>
          "this test when only that file changes. " <> repair,
      trigger: call,
      line_no: line
    )
  end

  # -- modules and scopes ----------------------------------------------------

  # The undeclared reads of one module body, or of the file outside every module,
  # followed by those of the modules defined inside it.
  defp findings(body, env, in_module?) do
    state = %{attrs: %{}, declared: MapSet.new(), reads: [], nested: []}
    done = walk(body, bindings([], body), env, state)

    own =
      for read <- Enum.reverse(done.reads),
          not MapSet.member?(done.declared, read.path),
          do: Map.put(read, :in_module?, in_module?)

    own ++ done.nested
  end

  # `{parameter patterns, parts to read}` of a node that is a function of its own.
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

  # Every binding of each name in one function: `{:value, expression}` for
  # `name = expression`, `:pattern` for any other.
  defp bindings(patterns, body), do: bind(body, bind_pattern(patterns, %{}))

  defp bind({skipped, _, _}, acc) when skipped in [:quote, :defmodule], do: acc

  defp bind({:=, _, [{name, _, context}, value]}, acc) when is_atom(context),
    do: bind(value, add_binding(acc, name, {:value, value}))

  defp bind({operator, _, [pattern, value]}, acc) when operator in [:=, :<-],
    do: bind(value, bind_pattern(pattern, acc))

  # The left side of a `cond` or `after` clause is an expression, not a pattern.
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

  # Pinned names, module attributes and guards use values; they bind nothing.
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

  # -- walk ------------------------------------------------------------------

  defp walk({:quote, _, _}, _, _, state), do: state

  defp walk({:defmodule, _, [_, [do: body]]}, _, env, state),
    do: %{state | nested: state.nested ++ findings(body, env, true)}

  defp walk({:@, _, [{name, _, [value]}]}, vars, env, state) do
    walked = walk(value, vars, env, state)
    known = known(value, vars, env, walked.attrs)

    attribute(name, known, env, walked)
  end

  defp walk(node, vars, env, state) do
    case function_scope(node) do
      {patterns, parts} -> walk(parts, bindings(patterns, parts), env, state)
      nil -> walk_node(node, vars, env, state)
    end
  end

  defp walk_node({{:., _, [module, fun]}, meta, args}, vars, env, state) do
    noted = note_read(module, fun, args, meta[:line], vars, env, state)

    walk([module | args], vars, env, noted)
  end

  defp walk_node({form, _, args}, vars, env, state),
    do: walk(args, vars, env, walk(form, vars, env, state))

  defp walk_node({left, right}, vars, env, state),
    do: walk(right, vars, env, walk(left, vars, env, state))

  defp walk_node(list, vars, env, state) when is_list(list),
    do: Enum.reduce(list, state, &walk(&1, vars, env, &2))

  defp walk_node(_, _, _, state), do: state

  defp attribute(:external_resource, {:ok, path}, env, state),
    do: %{state | declared: MapSet.put(state.declared, from_root(path, env))}

  defp attribute(name, {:ok, value}, _, state),
    do: %{state | attrs: Map.put(state.attrs, name, value)}

  defp attribute(name, :error, _, state), do: %{state | attrs: Map.delete(state.attrs, name)}

  # -- reads -----------------------------------------------------------------

  defp note_read(module, fun, [source | rest], line, vars, env, state) do
    value = &known(&1, vars, env, state.attrs)

    case read_path(Aliases.resolve(module, env.aliases), fun, source, rest, value, env) do
      {:ok, path} ->
        call = "#{Macro.to_string(module)}.#{fun}"
        read = %{line: line, call: call, path: from_root(path, env)}

        %{state | reads: [read | state.reads]}

      :error ->
        state
    end
  end

  defp note_read(_, _, _, _, _, _, state), do: state

  defp read_path("File", fun, source, _, value, _) when fun in @plain_reads, do: value.(source)

  defp read_path("File", fun, source, rest, value, _) when fun in @moded_reads do
    if Enum.any?(rest, &write_mode?/1),
      do: :error,
      else: value.(source)
  end

  defp read_path("Code", fun, source, [folder], value, env)
       when fun in @code_reads and not is_nil(folder) do
    with {:ok, path} <- value.(source),
         {:ok, base} <- value.(folder) do
      {:ok, Path.expand(path, Path.expand(base, env.root))}
    end
  end

  defp read_path("Code", fun, source, _, value, _) when fun in @code_reads, do: value.(source)
  defp read_path(_, _, _, _, _, _), do: :error

  defp write_mode?(modes) when is_list(modes), do: Enum.any?(modes, &(&1 in @write_modes))
  defp write_mode?(_), do: false

  # -- known values ----------------------------------------------------------

  # `{:ok, text}` when the expression is a path the source spells out, else `:error`.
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

  defp known({{:., _, [module, fun]}, _, args}, vars, env, attrs) when fun in [:join, :expand] do
    if Aliases.resolve(module, env.aliases) == "Path",
      do: path_call(fun, args, &known(&1, vars, env, attrs), env),
      else: :error
  end

  defp known(_, _, _, _), do: :error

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
