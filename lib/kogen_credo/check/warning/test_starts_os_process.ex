defmodule KogenCredo.Check.Warning.TestStartsOsProcess do
  use Credo.Check,
    base_priority: :low,
    category: :warning,
    param_defaults: [start_calls: []],
    explanations: [
      check: """
      A test runs in the test VM. Another VM or a program is started only for
      what cannot be had there, and the test states why.

      **Bad:**
      ```elixir
      test "lists branches" do
        assert {_, 0} = System.cmd("git", ["branch"])
      end
      ```

      **Good:**
      ```elixir
      @tag os_process: :product_program
      test "lists branches" do
        assert Shop.Git.branches() == ["main"]
        assert {"* main" <> _, 0} = System.cmd("git", ["branch"])
      end
      ```

      Read are files ending in `_test.exs`. A start is a call of `System.cmd`,
      `System.shell`, `:os.cmd`, `Port.open`, `:erlang.open_port`,
      `:peer.start`, `:peer.start_link`, `:slave.start` or `:slave.start_link`,
      or of a function named in `start_calls`. Calls are resolved through
      aliases and imports, and count when piped or captured. Quoted code, text
      in strings and ports opened on file descriptors (`{:fd, _, _}`) are not
      starts.

      A start counts where a `test`, `property`, `feature`, `setup` or
      `setup_all` makes it. A function of the test module that holds a start
      counts as a start at each place those blocks call it, also through further
      functions of the module. `setup :name` calls that function, and so does
      passing its name as an atom to a `start_calls` call. A start that no block
      reaches is reported at its own line. Each module is read on its own.

      The reason is a literal atom under the `os_process` tag, one of
      `:restart`, `:os_env`, `:independent_writers`, `:packaged_install`,
      `:product_program` and `:node_state`:

        * `@tag os_process: :restart` before one test;
        * `@describetag` for a describe block, including its setup;
        * `@moduletag` for the module, including `setup_all`, `setup` and starts
          that no block calls.

      Between tags that state an `os_process` value the innermost wins, also
      when it states no reason. A bare tag, `true`, `nil`, another atom, a value
      that is no literal atom and a comment state no reason.

      What stays with review: whether the stated reason is true; whether the
      start is shared by all tests that can share it; whether the other VM
      returns what it saw and the test body asserts it.

      Limits: helpers not listed in `start_calls`, starts in case templates,
      support modules and `test_helper.exs`, starts made by product code and
      dynamic calls are not seen.

      A project that turns the check on repairs its existing findings, or lists
      them for repair, in a request of its own; it never silences them.
      """,
      params: [
        start_calls: """
        Full names of functions that start a VM or a program, such as
        `"MyApp.ProbeSupport.run!"`, in any arity.
        """
      ]
    ]

  alias KogenCredo.CoreSupport.Aliases
  alias KogenCredo.CoreSupport.Ast
  alias KogenCredo.CoreSupport.Scope
  alias KogenCredo.CoreSupport.Settings
  alias KogenCredo.TestModuleInfo

  @reasons [
    :restart,
    :os_env,
    :independent_writers,
    :packaged_install,
    :product_program,
    :node_state
  ]
  @test_blocks [:test, :property, :feature]
  @setup_blocks [:setup, :setup_all]
  @definers [:def, :defp, :defmacro, :defmacrop]
  @typespecs [:spec, :type, :typep, :opaque, :callback, :macrocallback]
  @text_sigils [:sigil_s, :sigil_S, :sigil_c, :sigil_C]

  # Metadata key that tells which module and which block or function a node belongs to.
  @owner :kogen_start_owner

  @doc false
  @impl Credo.Check
  def run(%SourceFile{filename: filename} = source_file, params) do
    if String.ends_with?(filename, "_test.exs"),
      do: issues(source_file, params),
      else: []
  end

  defp issues(source_file, params) do
    start_calls =
      params
      |> Params.get(:start_calls, __MODULE__)
      |> Settings.strings!(:start_calls)

    ast =
      source_file
      |> SourceFile.ast()
      |> Ast.expand_pipes()

    top = %{module: 0, place: :body, explained?: false, describe: nil, module_tag: nil}

    {marked, %{functions: functions}} =
      mark(ast, top, %{modules: 0, pending: nil, functions: %{}})

    issue_meta = IssueMeta.for(source_file, params)

    marked
    |> facts(%{functions: functions, start_calls: start_calls})
    |> unexplained()
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp issue(issue_meta, %{line: line, trigger: trigger, what: what}) do
    reasons = Enum.map_join(@reasons, ", ", &inspect/1)

    format_issue(issue_meta,
      message:
        "#{what} without a stated reason. Do the work in the test VM, or state which of " <>
          "the six reasons applies under the `os_process` tag: #{reasons}.",
      trigger: trigger,
      line_no: line
    )
  end

  # -- marking -----------------------------------------------------------------

  # Gives every node its owner, registers the functions of each module, drops
  # quoted code, and rewrites captures and named setup callbacks into calls.
  defp mark({:quote, _, args}, _, state) when is_list(args), do: {nil, state}

  defp mark({:defmodule, meta, [name, [do: body]]}, context, state) do
    {marked_name, named} = mark(name, context, state)
    id = named.modules + 1
    tag = scope_tag(body, :moduletag)

    inner = %{
      module: id,
      place: :body,
      explained?: explained?(tag),
      describe: nil,
      module_tag: tag
    }

    {marked_body, done} = mark(body, inner, %{named | modules: id, pending: nil})
    node = {:defmodule, put_owner(meta, context), [marked_name, [do: marked_body]]}

    {node, %{done | pending: state.pending}}
  end

  defp mark({definer, meta, [head | rest]}, context, state) when definer in @definers do
    {name, args, guard} = head_parts(head)

    {inner, registered} =
      if definer in [:def, :defp] and name != nil,
        do: enter_function(name, args, context, state),
        else: {context, state}

    {children, done} = mark([args, guard | rest], inner, registered)

    {{definer, put_owner(meta, context), children}, done}
  end

  defp mark({:describe, meta, [name, [do: body]]}, %{place: :body} = context, state) do
    inner = %{context | describe: scope_tag(body, :describetag)}
    {children, done} = mark([name, [do: body]], inner, state)

    {{:describe, put_owner(meta, context), children}, done}
  end

  defp mark({block, meta, args}, %{place: :body} = context, state)
       when block in @test_blocks and is_list(args) do
    tag = state.pending || context.describe || context.module_tag
    inner = %{context | place: :block, explained?: explained?(tag)}
    {children, done} = mark(args, inner, state)

    {{block, put_owner(meta, context), children}, %{done | pending: nil}}
  end

  defp mark({block, meta, args}, %{place: :body} = context, state)
       when block in @setup_blocks and is_list(args) do
    tag = context.describe || context.module_tag
    inner = %{context | place: :block, explained?: explained?(tag)}
    {children, done} = mark(setup_args(args, meta), inner, state)

    {{block, put_owner(meta, context), children}, done}
  end

  defp mark({:@, meta, [{name, _, [value]}]}, context, state) when is_atom(name) do
    kept = if name in @typespecs, do: nil, else: value
    {marked, done} = mark(kept, context, state)

    {{:@, put_owner(meta, context), [marked]}, pending_tag(done, name, value)}
  end

  defp mark({:&, _, [{:/, _, [{{:., _, _} = dot, meta, []}, arity]}]}, context, state)
       when is_integer(arity),
       do: mark({dot, Keyword.put(meta, :captured, arity), []}, context, state)

  defp mark({:&, _, [{:/, _, [{name, meta, variable}, arity]}]}, context, state)
       when is_atom(name) and is_atom(variable) and is_integer(arity),
       do: mark({name, Keyword.put(meta, :captured, arity), []}, context, state)

  defp mark({form, meta, args}, context, state) do
    {marked_form, formed} = mark(form, context, state)
    {marked_args, done} = mark(args, context, formed)

    {{marked_form, put_owner(meta, context), marked_args}, done}
  end

  defp mark({left, right}, context, state) do
    {marked_left, halfway} = mark(left, context, state)
    {marked_right, done} = mark(right, context, halfway)

    {{marked_left, marked_right}, done}
  end

  defp mark(list, context, state) when is_list(list),
    do: Enum.map_reduce(list, state, &mark(&1, context, &2))

  defp mark(other, _, state), do: {other, state}

  defp put_owner(meta, context),
    do: Keyword.put(meta, @owner, Map.take(context, [:module, :place, :explained?]))

  defp head_parts({:when, _, [call, guard]}) do
    {name, args, _} = head_parts(call)
    {name, args, guard}
  end

  defp head_parts({name, _, args}) when is_atom(name) and is_list(args), do: {name, args, nil}
  defp head_parts({name, _, _}) when is_atom(name), do: {name, [], nil}
  defp head_parts(other), do: {nil, [other], nil}

  # A function is known by its full arity; default arguments let shorter calls reach it.
  defp enter_function(name, args, context, state) do
    full = length(args)
    defaults = Enum.count(args, &match?({:\\, _, _}, &1))

    functions =
      Enum.reduce((full - defaults)..full, state.functions, fn arity, known ->
        Map.put(known, {context.module, name, arity}, full)
      end)

    inner = %{
      context
      | place: {:function, {name, full}},
        explained?: explained?(context.module_tag)
    }

    {inner, %{state | functions: functions}}
  end

  # `setup :name`, `setup [:a, :b]` and `setup {Module, :name}` call those functions.
  defp setup_args(args, meta) do
    if match?([{:do, _} | _], List.last(args)) do
      args
    else
      args
      |> List.flatten()
      |> Enum.map(&callback(&1, meta))
    end
  end

  defp callback(name, meta) when is_atom(name), do: {name, meta, [nil]}

  defp callback({module, name}, meta) when is_atom(name),
    do: {{:., meta, [module, name]}, meta, [nil]}

  defp callback(other, _), do: other

  # -- tags --------------------------------------------------------------------

  # The `os_process` value a tag argument states, as `{:stated, value}`, or nil.
  defp stated(:os_process), do: {:stated, true}

  defp stated(tags) when is_list(tags) do
    tags
    |> Enum.reverse()
    |> Enum.find_value(fn
      :os_process -> {:stated, true}
      {:os_process, value} -> {:stated, value}
      _ -> nil
    end)
  end

  defp stated(_), do: nil

  # The last value that `@moduletag` or `@describetag` states anywhere in the body.
  defp scope_tag(body, attribute) do
    body
    |> TestModuleInfo.strip_out_of_scope()
    |> Ast.walk(nil, fn
      {:@, _, [{^attribute, _, [value]}]}, found -> stated(value) || found
      _, found -> found
    end)
  end

  defp pending_tag(state, :tag, value), do: %{state | pending: stated(value) || state.pending}
  defp pending_tag(state, _, _), do: state

  defp explained?({:stated, value}), do: value in @reasons
  defp explained?(nil), do: false

  # -- calls -------------------------------------------------------------------

  # Starts (`keys: nil`) and calls of functions of the same module (`keys: [...]`).
  defp facts(ast, setting), do: Scope.walk(ast, [], &(node_facts(&1, &2, setting) ++ &3))

  defp node_facts({{:., _, [module, name]}, meta, args}, env, setting)
       when is_atom(name) and is_list(args) do
    resolved = Aliases.resolve(module, env.aliases)

    call = %{
      module: resolved,
      name: name,
      written: "#{Macro.to_string(module)}.#{name}",
      own?: resolved != nil and resolved == env.aliases[:__MODULE__]
    }

    call_facts(call, args, meta, setting)
  end

  defp node_facts({name, meta, args}, env, setting) when is_atom(name) and is_list(args) do
    module = import_of(name, arity(args, meta), env.imports, setting)
    call = %{module: module, name: name, written: to_string(name), own?: true}

    call_facts(call, args, meta, setting)
  end

  defp node_facts(_, _, _), do: []

  # A function of the module itself comes before an imported one of the same name.
  defp call_facts(%{name: name} = call, args, meta, setting) do
    full = call.own? && local_arity(name, args, meta, setting)

    if full,
      do: [local_call(meta, to_string(name), [{meta[@owner].module, {name, full}}])],
      else: start_facts(call, args, meta, setting)
  end

  defp arity(args, meta), do: meta[:captured] || length(args)

  defp local_arity(name, args, meta, %{functions: functions}),
    do: functions[{meta[@owner].module, name, arity(args, meta)}]

  # The module that a start called by its bare name is imported from.
  defp import_of(name, arity, imports, %{start_calls: start_calls}) do
    Enum.find_value(imports, fn {module, only} ->
      if imports?(only, {name, arity}) and kind(module, name, start_calls), do: module
    end)
  end

  defp imports?(:all, _), do: true
  defp imports?({:except, pairs}, pair), do: pair not in pairs
  defp imports?(pairs, pair), do: pair in pairs

  defp kind(nil, _, _), do: nil
  defp kind("System", :cmd, _), do: :program
  defp kind("System", :shell, _), do: :command_line
  defp kind(":os", :cmd, _), do: :command_line
  defp kind("Port", :open, _), do: :port
  defp kind(":erlang", :open_port, _), do: :port

  defp kind(module, name, _) when module in [":peer", ":slave"] and name in [:start, :start_link],
    do: :second_vm

  defp kind(module, name, start_calls), do: if("#{module}.#{name}" in start_calls, do: :helper)

  defp start_facts(%{module: module, name: name, written: written}, args, meta, setting) do
    case kind(module, name, setting.start_calls) do
      nil ->
        []

      :port when is_tuple(hd(args)) ->
        if file_descriptors?(hd(args)), do: [], else: [start(meta, written, :port, args)]

      :helper ->
        what = "Calls `#{module}.#{name}`, which starts a VM or a program,"
        [fact(meta, written, what, nil) | passed_functions(args, meta, setting)]

      kind ->
        [start(meta, written, kind, args)]
    end
  end

  defp file_descriptors?({:{}, _, [:fd, _, _]}), do: true
  defp file_descriptors?(_), do: false

  # A function whose name is itself an argument of a `start_calls` call is called there.
  defp passed_functions(args, meta, %{functions: functions}) do
    module = meta[@owner].module

    for name <- args, is_atom(name), keys = keys_named(functions, module, name), keys != [] do
      local_call(meta, to_string(name), keys)
    end
  end

  defp keys_named(functions, module, name) do
    for {{^module, ^name, _}, full} <- functions, uniq: true, do: {module, {name, full}}
  end

  defp local_call(meta, name, keys),
    do: fact(meta, name, "Calls `#{name}`, which holds a start,", keys)

  defp start(meta, written, :second_vm, _),
    do: fact(meta, written, "Starts a second Erlang VM", nil)

  defp start(meta, written, kind, args),
    do: fact(meta, written, "Starts `#{started(kind, args, written)}`", nil)

  defp fact(meta, trigger, what, keys),
    do: %{owner: meta[@owner], line: meta[:line], trigger: trigger, what: what, keys: keys}

  # -- what is started ---------------------------------------------------------

  defp started(_, [], call), do: call
  defp started(:program, [program | _], call), do: program_name(program, call)
  defp started(:command_line, [line | _], call), do: first_word(line, call)

  defp started(:port, [{mode, line} | _], call) when mode in [:spawn, :spawn_driver],
    do: first_word(line, call)

  defp started(:port, [{:spawn_executable, path} | _], call), do: program_name(path, call)
  defp started(:port, [port | _], call), do: program_name(port, call)

  # A capture that takes the program as its argument is named by the call.
  defp program_name({:&, _, [index]}, call) when is_integer(index), do: call
  defp program_name(node, _), do: literal_text(node) || Macro.to_string(node)

  defp first_word({:<<>>, _, [text | _]} = node, call) when is_binary(text),
    do: word_before_interpolation(text, node, call)

  defp first_word({sigil, _, [{:<<>>, _, [text, _ | _]}, _]} = node, call)
       when sigil in [:sigil_s, :sigil_c] and is_binary(text),
       do: word_before_interpolation(text, node, call)

  defp first_word(node, call) do
    case literal_text(node) do
      nil ->
        program_name(node, call)

      text ->
        text
        |> String.split()
        |> List.first(call)
    end
  end

  # The word is whole only when whitespace ends it before the interpolation.
  defp word_before_interpolation(text, node, call) do
    case Regex.run(~r/\A\s*(\S+)\s/, text) do
      [_, word] -> word
      nil -> program_name(node, call)
    end
  end

  defp literal_text(text) when is_binary(text), do: text

  defp literal_text({sigil, _, [{:<<>>, _, [text]}, _]})
       when sigil in @text_sigils and is_binary(text),
       do: text

  defp literal_text([_ | _] = chars) do
    if Enum.all?(chars, &is_integer/1), do: List.to_string(chars)
  end

  defp literal_text(_), do: nil

  # -- reach -------------------------------------------------------------------

  defp unexplained(facts) do
    calls = function_calls(facts)
    callers = Enum.map(calls, fn {caller, callee} -> {callee, caller} end)
    holding = closure(starting_functions(facts), callers)
    reached = closure(called_by_blocks(facts), calls)

    Enum.filter(facts, &(not &1.owner.explained? and reported?(&1, holding, reached)))
  end

  # From caller to callee, between functions of a module.
  defp function_calls(facts) do
    for %{keys: [_ | _] = keys, owner: %{place: {:function, key}, module: module}} <- facts,
        callee <- keys,
        do: {{module, key}, callee}
  end

  defp starting_functions(facts) do
    for %{keys: nil, owner: %{place: {:function, key}, module: module}} <- facts,
        into: MapSet.new(),
        do: {module, key}
  end

  defp called_by_blocks(facts) do
    for %{keys: [_ | _] = keys, owner: %{place: :block}} <- facts,
        callee <- keys,
        into: MapSet.new(),
        do: callee
  end

  # Adds to `set` the ends of the edges that begin in it, until nothing is new.
  defp closure(set, edges) do
    grown = for {from, to} <- edges, MapSet.member?(set, from), into: set, do: to

    if MapSet.equal?(grown, set), do: set, else: closure(grown, edges)
  end

  # A start in a function that a block reaches is reported at the calls in the blocks.
  defp reported?(%{keys: nil, owner: %{place: {:function, key}, module: module}}, _, reached),
    do: not MapSet.member?(reached, {module, key})

  defp reported?(%{keys: nil}, _, _), do: true

  defp reported?(%{keys: keys, owner: %{place: :block}}, holding, _),
    do: Enum.any?(keys, &MapSet.member?(holding, &1))

  defp reported?(_, _, _), do: false
end
