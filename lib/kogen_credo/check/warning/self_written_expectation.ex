defmodule KogenCredo.Check.Warning.SelfWrittenExpectation do
  use Credo.Check,
    base_priority: :low,
    category: :warning,
    param_defaults: [],
    explanations: [
      check: """
      An assertion whose values all come from text written in the test cannot fail
      because of the product.

      **Bad:**
      ```elixir
      @wanted ~S'{"flows":2,"asks_again":true}'

      test "asks" do
        exp = Jason.decode!(@wanted)
        assert exp["asks_again"]
        assert exp["flows"] == 2
      end
      ```

      **Good:**
      ```elixir
      @wanted ~S'{"flows":2,"asks_again":true}'

      test "counts" do
        exp = Jason.decode!(@wanted)
        assert Shop.flows() == exp["flows"]
      end
      ```

      Read are files ending in `_test.exs`. The check inspects `assert` and
      `refute` calls in any function of the file, not only in `test` blocks.
      Module references for `Jason`, `JSON`, `Map`, `Access` and `System` are
      resolved through file aliases, and pipe expressions are expanded before
      analysis.

      A value is self-written when it is:

        * a literal, a sigil, or a list, tuple or map of self-written values;
        * a module attribute whose value is written that way;
        * a lookup into such a value (`exp["a"]`, `Map.get`, `Map.fetch!`,
          `Map.merge` of self-written values);
        * `Jason.decode!` or `JSON.decode!` of a self-written value;
        * a variable whose every binding in the same function is one of these,
          or a call of a function of the same module whose last expression
          decodes such a value.

      The decoded argument may come from an `if`, `case` or `cond`: at least one
      branch is self-written and every other branch is self-written or is read
      with `System.get_env`, directly or through a variable.

      The check reports an `assert` or `refute` whose expression consists only
      of self-written values and operators, with at least one value coming
      through a decode (`Jason.decode!` or `JSON.decode!`). Each side of `and`
      and `&&` is judged on its own. Matches with `=`, other calls, field access
      on another value and variables not shown to be self-written are not
      reported. Literal assertions without a decode remain `VacuousTest`
      findings and are not reported twice.

      Configuration: enable `{KogenCredo.Check.Warning.SelfWrittenExpectation, []}`
      in `.credo.exs`. A project that turns the check on repairs its existing
      findings, or lists them for repair, in a request of its own; it never
      silences them.
      """
    ]

  alias KogenCredo.CoreSupport.Aliases
  alias KogenCredo.CoreSupport.Ast

  @definers [:def, :defp, :defmacro, :defmacrop]
  @test_blocks [:test, :feature, :property, :setup, :setup_all]
  @pattern_macros [:assert_receive, :assert_received, :destructure]

  @binary_ops [
    :==,
    :!=,
    :===,
    :!==,
    :<,
    :>,
    :<=,
    :>=,
    :and,
    :or,
    :&&,
    :||,
    :+,
    :-,
    :*,
    :/,
    :<>,
    :++,
    :--,
    :in,
    :=~
  ]
  @unary_ops [:not, :!, :+, :-]

  @doc false
  @impl Credo.Check
  def run(%SourceFile{filename: filename} = source_file, params) do
    if String.ends_with?(filename, "_test.exs") do
      ast =
        source_file
        |> SourceFile.ast()
        |> Ast.expand_pipes()

      aliases = Aliases.build(ast)
      issue_meta = IssueMeta.for(source_file, params)

      ast
      |> module_findings(aliases)
      |> Enum.map(&issue(issue_meta, &1))
    else
      []
    end
  end

  defp issue(issue_meta, %{line: line, trigger: trigger}) do
    format_issue(issue_meta,
      message:
        "This assertion compares only what the test wrote. Assert what the code under test produced, or delete it.",
      trigger: trigger,
      line_no: line
    )
  end

  # -- modules and scopes ----------------------------------------------------

  defp module_findings(body, aliases) do
    {attrs, helpers, nested} = scan_module(body, aliases)

    env = %{
      aliases: aliases,
      attrs: attrs,
      helpers: helpers,
      seen_vars: MapSet.new(),
      call_stack: MapSet.new()
    }

    own = walk_scopes(body, %{}, env, [])
    Enum.reverse(own) ++ nested
  end

  defp scan_module(body, aliases) do
    state = %{attrs: %{}, helpers: %{}, nested: []}
    done = scan_node(body, aliases, state)
    {done.attrs, done.helpers, done.nested}
  end

  defp scan_node({:quote, _, _}, _, state), do: state

  defp scan_node({:defmodule, _, [_, [do: body]]}, aliases, state),
    do: %{state | nested: state.nested ++ module_findings(body, aliases)}

  defp scan_node({:@, _, [{name, _, [value]}]}, aliases, state) when is_atom(name) do
    env = %{
      aliases: aliases,
      attrs: state.attrs,
      helpers: state.helpers,
      seen_vars: MapSet.new(),
      call_stack: MapSet.new()
    }

    attrs =
      case eval_value(value, %{}, env, false, false) do
        {:self, decoded?} -> Map.put(state.attrs, name, {:self, decoded?})
        _ -> Map.delete(state.attrs, name)
      end

    %{state | attrs: attrs}
  end

  defp scan_node({definer, _, [head, [do: body]]}, _, state) when definer in @definers do
    {name, args} = head_signature(head)
    key = {name, length(args)}
    entry = {args, body}
    helpers = Map.update(state.helpers, key, [entry], &[entry | &1])
    %{state | helpers: helpers}
  end

  defp scan_node({:__block__, _, exprs}, aliases, state) when is_list(exprs),
    do: Enum.reduce(exprs, state, &scan_node(&1, aliases, &2))

  defp scan_node(list, aliases, state) when is_list(list),
    do: Enum.reduce(list, state, &scan_node(&1, aliases, &2))

  defp scan_node(_, _, state), do: state

  defp head_signature({:when, _, [call, _]}), do: head_signature(call)
  defp head_signature({name, _, args}) when is_atom(name) and is_list(args), do: {name, args}
  defp head_signature({name, _, _}) when is_atom(name), do: {name, []}
  defp head_signature(_), do: {:__unknown__, []}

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

  # -- walking assertions ----------------------------------------------------

  defp walk_scopes({:quote, _, _}, _, _, acc), do: acc
  defp walk_scopes({:defmodule, _, _}, _, _, acc), do: acc

  defp walk_scopes({kind, meta, [expr | _]}, vars, env, acc) when kind in [:assert, :refute] do
    if self_written_assert?(expr, vars, env) do
      [%{line: meta[:line], trigger: Atom.to_string(kind)} | acc]
    else
      acc
    end
  end

  defp walk_scopes(node, vars, env, acc) do
    case function_scope(node) do
      {params, parts} ->
        fn_vars = bindings(params, parts)
        walk_scopes(parts, fn_vars, env, acc)

      nil ->
        walk_children(node, vars, env, acc)
    end
  end

  defp walk_children({form, _, args}, vars, env, acc),
    do: walk_scopes(args, vars, env, walk_scopes(form, vars, env, acc))

  defp walk_children({left, right}, vars, env, acc),
    do: walk_scopes(right, vars, env, walk_scopes(left, vars, env, acc))

  defp walk_children(list, vars, env, acc) when is_list(list),
    do: Enum.reduce(list, acc, &walk_scopes(&1, vars, env, &2))

  defp walk_children(_, _, _, acc), do: acc

  # -- variable bindings -----------------------------------------------------

  defp bindings(patterns, body), do: bind(body, bind_pattern(patterns, %{}))

  defp bind({skipped, _, _}, acc) when skipped in [:quote, :defmodule], do: acc

  defp bind({:=, _, [{name, _, context}, value]}, acc) when is_atom(name) and is_atom(context),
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

  # -- assertion evaluation --------------------------------------------------

  defp self_written_assert?(expr, vars, env) do
    expr
    |> split_conjunction()
    |> Enum.any?(&match?({:self, true}, eval_assert_expr(&1, vars, env)))
  end

  defp split_conjunction({:__block__, _, [single]}), do: split_conjunction(single)

  defp split_conjunction({op, _, [left, right]}) when op in [:and, :&&],
    do: split_conjunction(left) ++ split_conjunction(right)

  defp split_conjunction(expr), do: [expr]

  defp eval_assert_expr({:__block__, _, [single]}, vars, env),
    do: eval_assert_expr(single, vars, env)

  defp eval_assert_expr({op, _, [left, right]}, vars, env) when op in @binary_ops do
    combine_results([
      eval_assert_expr(left, vars, env),
      eval_assert_expr(right, vars, env)
    ])
  end

  defp eval_assert_expr({op, _, [arg]}, vars, env) when op in @unary_ops,
    do: eval_assert_expr(arg, vars, env)

  defp eval_assert_expr(expr, vars, env),
    do: eval_value(expr, vars, env, false, false)

  # -- value evaluation ------------------------------------------------------

  defp eval_value(lit, _, _, _, _) when is_number(lit) or is_binary(lit) or is_atom(lit),
    do: {:self, false}

  defp eval_value({:__block__, _, [single]}, vars, env, allow_branch?, allow_env?),
    do: eval_value(single, vars, env, allow_branch?, allow_env?)

  defp eval_value(
         {sigil, _, [{:<<>>, _, parts}, modifiers]},
         vars,
         env,
         _,
         allow_env?
       )
       when is_atom(sigil) and is_list(modifiers) do
    if Ast.prefixed?(sigil, "sigil_") do
      parts
      |> Enum.map(fn
        part when is_binary(part) -> {:self, false}
        {:"::", _, [inner, _]} -> eval_value(inner, vars, env, false, allow_env?)
        _ -> :unknown
      end)
      |> combine_results()
    else
      :unknown
    end
  end

  defp eval_value(list, vars, env, _, allow_env?) when is_list(list) do
    list
    |> Enum.map(&eval_value(&1, vars, env, false, allow_env?))
    |> combine_results()
  end

  defp eval_value({left, right}, vars, env, _, allow_env?) do
    combine_results([
      eval_value(left, vars, env, false, allow_env?),
      eval_value(right, vars, env, false, allow_env?)
    ])
  end

  defp eval_value({:{}, _, elems}, vars, env, _, allow_env?) when is_list(elems) do
    elems
    |> Enum.map(&eval_value(&1, vars, env, false, allow_env?))
    |> combine_results()
  end

  defp eval_value({:%{}, _, pairs}, vars, env, _, allow_env?) when is_list(pairs) do
    pairs
    |> Enum.map(fn
      {k, v} ->
        combine_results([
          eval_value(k, vars, env, false, allow_env?),
          eval_value(v, vars, env, false, allow_env?)
        ])

      _ ->
        :unknown
    end)
    |> combine_results()
  end

  defp eval_value({:@, _, [{name, _, ctx}]}, _, env, _, _) when is_atom(name) and is_atom(ctx),
    do: Map.get(env.attrs, name, :unknown)

  defp eval_value({:if, _, [_, opts]}, vars, env, true, _) when is_list(opts) do
    branches =
      for key <- [:do, :else], Keyword.has_key?(opts, key), do: Keyword.fetch!(opts, key)

    eval_branches(branches, vars, env)
  end

  defp eval_value({:cond, _, [[do: clauses]]}, vars, env, true, _) when is_list(clauses) do
    branches = for {:->, _, [_, body]} <- clauses, do: body
    eval_branches(branches, vars, env)
  end

  defp eval_value({:case, _, [scrutinee, [do: clauses]]}, vars, env, true, _)
       when is_list(clauses) do
    scrutinee_val = eval_value(scrutinee, vars, env, false, true)

    results =
      Enum.map(clauses, fn
        {:->, _, [[pattern], body]} ->
          clause_vars = bind_case_pattern(pattern, scrutinee_val, vars)
          eval_value(body, clause_vars, env, false, true)

        _ ->
          :unknown
      end)

    check_branch_results(results)
  end

  defp eval_value({{:., _, [module, fun]}, _, args}, vars, env, _, allow_env?)
       when is_atom(fun) and is_list(args),
       do: eval_remote_call(module, fun, args, vars, env, allow_env?)

  defp eval_value({name, _, ctx}, vars, env, allow_branch?, allow_env?)
       when is_atom(name) and is_atom(ctx) do
    if MapSet.member?(env.seen_vars, name) do
      :unknown
    else
      next_env = %{env | seen_vars: MapSet.put(env.seen_vars, name)}
      eval_var_bindings(Map.get(vars, name), vars, next_env, allow_branch?, allow_env?)
    end
  end

  defp eval_value({name, _, args}, vars, env, _, _)
       when is_atom(name) and is_list(args) do
    eval_helper_call(name, args, vars, env)
  end

  defp eval_value(_, _, _, _, _), do: :unknown

  defp eval_remote_call(module, fun, args, vars, env, allow_env?) do
    module
    |> Aliases.resolve(env.aliases)
    |> eval_resolved_call(fun, args, vars, env, allow_env?)
  end

  defp eval_resolved_call(mod, :decode!, [decoded_arg | rest], vars, env, _)
       when mod in ["Jason", "JSON"],
       do: eval_decode(decoded_arg, rest, vars, env)

  defp eval_resolved_call("Access", :get, args, vars, env, allow_env?)
       when length(args) in [2, 3],
       do: eval_all(args, vars, env, allow_env?)

  defp eval_resolved_call("Map", fun, args, vars, env, allow_env?)
       when fun in [:get, :fetch!, :merge] and length(args) in [2, 3],
       do: eval_all(args, vars, env, allow_env?)

  defp eval_resolved_call("System", :get_env, args, _, _, true)
       when length(args) in [1, 2],
       do: :env

  defp eval_resolved_call(_, _, _, _, _, _), do: :unknown

  defp eval_decode(decoded_arg, rest, vars, env) do
    with {:self, _} <- eval_all(rest, vars, env, false),
         {:self, _} <- eval_value(decoded_arg, vars, env, true, false) do
      {:self, true}
    else
      _ -> :unknown
    end
  end

  defp eval_all(args, vars, env, allow_env?) do
    args
    |> Enum.map(&eval_value(&1, vars, env, false, allow_env?))
    |> combine_results()
  end

  defp eval_var_bindings(nil, _, _, _, _), do: :unknown
  defp eval_var_bindings([], _, _, _, _), do: :unknown

  defp eval_var_bindings(bindings, vars, env, allow_branch?, allow_env?) do
    bindings
    |> Enum.map(&eval_binding(&1, vars, env, allow_branch?, allow_env?))
    |> classify_var_results(allow_env?)
  end

  defp eval_binding({:evaluated, value}, _, _, _, _), do: value

  defp eval_binding({:value, expr}, vars, env, allow_branch?, allow_env?),
    do: eval_value(expr, vars, env, allow_branch?, allow_env?)

  defp eval_binding(:pattern, _, _, _, _), do: :unknown

  defp classify_var_results(results, true) do
    cond do
      Enum.any?(results, &(&1 == :unknown)) -> :unknown
      Enum.all?(results, &(&1 == :env)) -> :env
      true -> check_branch_results(results)
    end
  end

  defp classify_var_results(results, false), do: combine_results(results)

  defp eval_branches(branches, vars, env) do
    results = Enum.map(branches, &eval_value(&1, vars, env, false, true))
    check_branch_results(results)
  end

  defp check_branch_results([]), do: :unknown

  defp check_branch_results(results) do
    has_self? = Enum.any?(results, &match?({:self, _}, &1))
    all_valid? = Enum.all?(results, &(match?({:self, _}, &1) or &1 == :env))

    if has_self? and all_valid? do
      {:self, Enum.any?(results, &match?({:self, true}, &1))}
    else
      :unknown
    end
  end

  defp bind_case_pattern({name, _, ctx}, scrutinee_val, vars)
       when is_atom(name) and is_atom(ctx) do
    if Ast.prefixed?(name, "_") do
      vars
    else
      Map.put(vars, name, [{:evaluated, scrutinee_val}])
    end
  end

  defp bind_case_pattern(_, _, vars), do: vars

  defp eval_helper_call(name, args, vars, env) do
    key = {name, length(args)}

    with false <- MapSet.member?(env.call_stack, key),
         [_ | _] = clauses <- Map.get(env.helpers, key) do
      arg_vals = Enum.map(args, &eval_value(&1, vars, env, false, false))
      call_stack = MapSet.put(env.call_stack, key)

      all_decoded? =
        Enum.all?(clauses, fn {params, body} ->
          last = Ast.last_expr(body)

          decode_call?(last, env.aliases) &&
            match?(
              {:self, true},
              eval_helper_clause(params, body, last, arg_vals, %{
                env
                | seen_vars: MapSet.new(),
                  call_stack: call_stack
              })
            )
        end)

      if all_decoded?, do: {:self, true}, else: :unknown
    else
      _ -> :unknown
    end
  end

  defp decode_call?({{:., _, [module, :decode!]}, _, [_ | _]}, aliases),
    do: Aliases.resolve(module, aliases) in ["Jason", "JSON"]

  defp decode_call?(_, _), do: false

  defp eval_helper_clause(params, body, last, arg_vals, helper_env) do
    base_vars =
      params
      |> Enum.zip(arg_vals)
      |> Enum.reduce(%{}, fn
        {{name, _, ctx}, val}, acc when is_atom(name) and is_atom(ctx) ->
          if Ast.prefixed?(name, "_"), do: acc, else: Map.put(acc, name, [{:evaluated, val}])

        {pattern, _}, acc ->
          bind_pattern(pattern, acc)
      end)

    helper_vars = bind(body, base_vars)
    eval_value(last, helper_vars, helper_env, false, false)
  end

  defp combine_results(results) do
    if Enum.all?(results, &match?({:self, _}, &1)) do
      {:self, Enum.any?(results, &match?({:self, true}, &1))}
    else
      :unknown
    end
  end
end
