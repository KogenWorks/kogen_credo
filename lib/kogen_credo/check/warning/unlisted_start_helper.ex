defmodule KogenCredo.Check.Warning.UnlistedStartHelper do
  use Credo.Check,
    base_priority: :low,
    category: :warning,
    param_defaults: [start_calls: []],
    explanations: [
      check: """
      `TestStartsOsProcess` sees a start in a support helper only when the helper
      is listed in its `start_calls`. This check reports the helpers that are not.

      **Bad:**
      ```elixir
      # test/support/probe.ex, with start_calls: []
      defmodule Shop.Probe do
        def boot!, do: :peer.start(%{})
      end
      ```

      **Good:** the same helper, listed for this check and for
      `TestStartsOsProcess` as `start_calls: ["Shop.Probe.boot!"]`, or a helper
      that does its work in the test VM.

      Read are files under a `test/support` folder. Reported is each public
      function (`def`) that starts a second Erlang VM, itself or through
      functions of its module, and whose full name is not in `start_calls`.
      Listing one function does not cover another public function that calls
      it. There is one finding per full name.

      A second Erlang VM start is a call of `:peer.start`, `:peer.start_link`,
      `:slave.start` or `:slave.start_link`, or a call of `System.cmd`,
      `Port.open` or `:erlang.open_port` whose program is the whole literal
      `elixir`, `mix`, `erl` or `iex`, written directly or as
      `System.find_executable` of that literal (also inside a
      `:spawn_executable` tuple). Calls are resolved through aliases and
      imports, and count when piped or captured.

      Limits, none of which is reported: other programs (database tools, `git`,
      `sh`), a program held in a variable, a command line given as one string
      (also a `:spawn` or `:spawn_driver` tuple), quoted code, text in strings,
      and calls into other modules, listed or not. Macros, `defdelegate`,
      dynamic calls such as `apply` and modules whose name is not written
      literally are not reported either.

      No tag or comment silences a finding. Credo's own disable comments still
      filter the findings of any check after it ran, outside this check.
      """,
      params: [
        start_calls: """
        Full names of support functions that are known to start a VM, such as
        `"MyApp.ProbeSupport.run!"`, in any arity. Give `TestStartsOsProcess`
        the same names.
        """
      ]
    ]

  alias KogenCredo.CoreSupport.Aliases
  alias KogenCredo.CoreSupport.Ast
  alias KogenCredo.CoreSupport.Calls
  alias KogenCredo.CoreSupport.Paths
  alias KogenCredo.CoreSupport.Scope
  alias KogenCredo.CoreSupport.Settings

  @programs ["elixir", "mix", "erl", "iex"]

  # Imported functions that this check needs to know by their bare name.
  @importable [
    {"System", :cmd},
    {"System", :find_executable},
    {"Port", :open},
    {":erlang", :open_port},
    {":peer", :start},
    {":peer", :start_link},
    {":slave", :start},
    {":slave", :start_link}
  ]

  # Metadata key that tells which module and which function clause a node belongs to.
  @owner :kogen_helper_owner

  @doc false
  @impl Credo.Check
  def run(%SourceFile{filename: filename} = source_file, params) do
    if Paths.in_paths?(filename, ["test/support"]),
      do: issues(source_file, params),
      else: []
  end

  defp issues(source_file, params) do
    listed =
      params
      |> Params.get(:start_calls, __MODULE__)
      |> Settings.strings!(:start_calls)

    ast =
      source_file
      |> SourceFile.ast()
      |> Ast.expand_pipes()

    {marked, %{functions: functions}} = mark(ast, nil, %{modules: 0, functions: %{}})
    facts = Scope.walk(marked, [], &(node_facts(&1, &2, functions) ++ &3))
    issue_meta = IssueMeta.for(source_file, params)

    facts
    |> unlisted(listed)
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp issue(issue_meta, {full_name, %{function: {name, _}, line: line}}) do
    format_issue(issue_meta,
      message:
        "`#{full_name}` starts a second Erlang VM and is not listed. Add it to `start_calls` " <>
          "of this check and of `TestStartsOsProcess`, or remove the start.",
      trigger: to_string(name),
      line_no: line
    )
  end

  # -- marking -----------------------------------------------------------------

  # Gives every node its owner, registers the functions of each module, drops
  # quoted code and macros, and rewrites captures into calls.
  defp mark({:quote, _, args}, _, state) when is_list(args), do: {nil, state}

  defp mark({macro, _, [_ | _]}, _, state) when macro in [:defmacro, :defmacrop],
    do: {nil, state}

  defp mark({:defmodule, meta, [name, body]}, owner, state) do
    {marked_name, named} = mark(name, owner, state)
    {marked_body, done} = mark_module(body, naming(name, owner), named)

    {{:defmodule, meta, [marked_name, marked_body]}, done}
  end

  # What these define is not named by a `defmodule`, nor is it part of the enclosing module.
  defp mark({block, meta, args}, _, state)
       when block in [:defimpl, :defprotocol] and is_list(args) do
    {marked, done} = mark_module(args, nil, state)

    {{block, meta, marked}, done}
  end

  defp mark({definer, meta, [head | rest]}, owner, state) when definer in [:def, :defp] do
    {name, args, guard} = Calls.head_parts(head)
    {inner, registered} = enter_function({definer, name, meta[:line]}, args, owner, state)
    {children, done} = mark([args, guard | rest], inner, registered)

    {{definer, put_owner(meta, inner), children}, done}
  end

  defp mark({form, meta, args} = node, owner, state) do
    case Calls.capture(node) do
      {:ok, call} ->
        mark(call, owner, state)

      :error ->
        {marked_form, formed} = mark(form, owner, state)
        {marked_args, done} = mark(args, owner, formed)

        {{marked_form, put_owner(meta, owner), marked_args}, done}
    end
  end

  defp mark({left, right}, owner, state) do
    {marked_left, halfway} = mark(left, owner, state)
    {marked_right, done} = mark(right, owner, halfway)

    {{marked_left, marked_right}, done}
  end

  defp mark(list, owner, state) when is_list(list),
    do: Enum.map_reduce(list, state, &mark(&1, owner, &2))

  defp mark(other, _, state), do: {other, state}

  defp mark_module(body, naming, state) do
    id = state.modules + 1

    mark(body, %{module: id, naming: naming, clause: nil}, %{state | modules: id})
  end

  defp put_owner(meta, owner), do: Keyword.put(meta, @owner, owner)

  # How the full name of a module is found: `:scope` takes it from the lexical walk,
  # a string is the name of a literal atom, and nil means that it has none.
  defp naming(_, %{naming: nil}), do: nil

  defp naming({:__aliases__, _, [first | rest]}, _) do
    literal? = is_atom(first) or match?({:__MODULE__, _, _}, first)

    if literal? and Enum.all?(rest, &is_atom/1), do: :scope
  end

  defp naming(name, _) when is_atom(name), do: Ast.atom_name(name)
  defp naming(_, _), do: nil

  # A function is known by its full arity; default arguments let shorter calls reach it.
  defp enter_function({_, name, _}, _, owner, state) when is_nil(name) or is_nil(owner),
    do: {owner && %{owner | clause: nil}, state}

  defp enter_function({definer, name, line}, args, owner, state) do
    {full, reaching} = Calls.arities(args)

    functions =
      Enum.reduce(reaching, state.functions, fn arity, known ->
        Map.put(known, {owner.module, name, arity}, full)
      end)

    clause = %{function: {name, full}, public?: definer == :def, line: line}

    {%{owner | clause: clause}, %{state | functions: functions}}
  end

  # -- calls -------------------------------------------------------------------

  # Starts (`callee: nil`) and calls of functions of the same module, made by a function clause.
  defp node_facts({{:., _, [target, name]}, meta, args}, env, functions)
       when is_atom(name) and is_list(args) do
    resolved = Aliases.resolve(target, env.aliases)

    call = %{
      module: resolved,
      name: name,
      own?: &own?(target, resolved, &1),
      args: args
    }

    call_facts(call, meta, env, functions)
  end

  defp node_facts({name, meta, args}, env, functions) when is_atom(name) and is_list(args) do
    pair = {name, Calls.arity(args, meta)}
    module = Calls.imported(env.imports, pair, &({&1, name} in @importable))
    call = %{module: module, name: name, own?: fn _ -> true end, args: args}

    call_facts(call, meta, env, functions)
  end

  defp node_facts(_, _, _), do: []

  defp own?({:__MODULE__, _, context}, _, _) when is_atom(context), do: true
  defp own?(_, resolved, module_name), do: resolved != nil and resolved == module_name

  # A function of the module itself comes before an imported one of the same name.
  defp call_facts(call, meta, env, functions) do
    case meta[@owner] do
      %{clause: %{} = clause, module: id, naming: naming} ->
        module_name = if naming == :scope, do: env.aliases[:__MODULE__], else: naming
        arity = Calls.arity(call.args, meta)
        full = call.own?.(module_name) && functions[{id, call.name, arity}]
        fact = %{module: id, module_name: module_name, clause: clause, callee: nil}

        cond do
          full -> [%{fact | callee: {id, {call.name, full}}}]
          start?(call, env, {id, functions}) -> [fact]
          true -> []
        end

      _ ->
        []
    end
  end

  defp start?(%{module: "System", name: :cmd, args: [program | _]}, env, local),
    do: vm_program?(program, env, local)

  defp start?(%{module: "Port", name: :open, args: [port | _]}, env, local),
    do: port_program?(port, env, local)

  defp start?(%{module: ":erlang", name: :open_port, args: [port | _]}, env, local),
    do: port_program?(port, env, local)

  defp start?(%{module: module, name: name}, _, _), do: Calls.second_vm?(module, name)

  # A `:spawn` or `:spawn_driver` tuple takes a command line, not a program.
  defp port_program?({:spawn_executable, path}, env, local), do: vm_program?(path, env, local)

  defp port_program?({mode, _}, _, _) when mode in [:spawn, :spawn_driver], do: false

  defp port_program?(program, env, local), do: vm_program?(program, env, local)

  defp vm_program?({{:., _, [target, :find_executable]}, _, [program]}, env, _),
    do: Aliases.resolve(target, env.aliases) == "System" and literal_program?(program)

  defp vm_program?({:find_executable, _, [program]}, env, {id, functions}) do
    imported = Calls.imported(env.imports, {:find_executable, 1}, &(&1 == "System"))

    imported != nil and not Map.has_key?(functions, {id, :find_executable, 1}) and
      literal_program?(program)
  end

  defp vm_program?(program, _, _), do: literal_program?(program)

  defp literal_program?(node), do: Calls.literal_text(node) in @programs

  # -- reach -------------------------------------------------------------------

  # Each unlisted public function that starts, by full name, with its first clause that does.
  defp unlisted(facts, listed) do
    holding = starting_functions(facts)

    facts
    |> Enum.filter(&public_start?(&1, holding))
    |> Enum.map(fn %{module_name: module, clause: %{function: {name, _}} = clause} ->
      {"#{module}.#{name}", clause}
    end)
    |> Enum.reject(fn {full_name, _} -> full_name in listed end)
    |> Enum.sort_by(fn {_, clause} -> clause.line end)
    |> Enum.uniq_by(fn {full_name, _} -> full_name end)
  end

  # The functions that start, themselves or through calls within their module.
  defp starting_functions(facts) do
    direct =
      for %{callee: nil, module: module, clause: clause} <- facts,
          into: MapSet.new(),
          do: {module, clause.function}

    callers =
      for %{callee: callee, module: module, clause: clause} <- facts,
          callee != nil,
          do: {callee, {module, clause.function}}

    Calls.closure(direct, callers)
  end

  defp public_start?(%{module_name: nil}, _), do: false
  defp public_start?(%{clause: %{public?: false}}, _), do: false
  defp public_start?(%{callee: nil}, _), do: true
  defp public_start?(%{callee: callee}, holding), do: MapSet.member?(holding, callee)
end
