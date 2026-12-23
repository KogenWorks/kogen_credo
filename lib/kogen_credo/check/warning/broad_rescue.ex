defmodule KogenCredo.Check.Warning.BroadRescue do
  @moduledoc """
  Flags broad `rescue`/`catch` clauses that lose the error:

    * `rescue _ ->` and `rescue e ->` (any exception);
    * `rescue e in [Exception]` / `RuntimeError` / `ErlangError` (`broad_exceptions`);
    * `catch kind, reason ->` and `catch _, _ ->` with a variable kind.

  Narrow rescues (`rescue e in [File.Error]`), `catch :exit, _ ->`, and one-argument
  `catch value ->` (throws only) pass. A clause whose body contains `raise`,
  `reraise`, `throw` or `exit` counts as re-raising and passes.

  A clause also keeps the error, and passes, when its body uses the bound exception or
  reason variable in any expression (logs, reports or returns it) or names `__STACKTRACE__`.
  A clause that binds nothing (`_ ->`, `_error ->`, `_, _ ->`) loses the error unless it
  raises again or names `__STACKTRACE__`. For `catch kind, reason`, using `reason` is enough;
  using only `kind` is not. A name that the body binds again (by a match, a clause or function
  head or a generator) is another variable within that binding's scope.

  With `report_kept_errors: true` the clauses that keep the error are reported too.

  ## Limitations

  Syntactic. A body that raises a *different* exception is treated as a re-raise, and any
  use of the variable keeps the error, whatever then happens to the value.
  Where a boundary really must absorb every error, list its path in `excluded_paths`.
  """

  use Credo.Check,
    category: :warning,
    base_priority: :low,
    param_defaults: [
      broad_exceptions: [Exception, RuntimeError, ErlangError],
      included_paths: ["lib/"],
      excluded_paths: [],
      report_kept_errors: false
    ],
    explanations: [
      check: """
      Rescuing every exception and dropping it launders bugs (`FunctionClauseError`, `KeyError`,
      a typo) into a value and hides defects from supervisors and tests. A broad clause is
      reported when it loses the error: it does not raise again, does not use the bound exception
      or reason variable and does not name `__STACKTRACE__`. Log or return the error, rescue the
      specific exception at the I/O edge (`rescue e in File.Error`), or let it crash.
      """,
      params: [
        broad_exceptions: "Exception modules treated as 'any exception'.",
        included_paths: "Only files under these path prefixes are checked.",
        excluded_paths: "Files under these path prefixes are skipped.",
        report_kept_errors:
          "Also report broad clauses that keep the error by using the exception, the reason or `__STACKTRACE__`."
      ]
    ]

  alias KogenCredo.CoreSupport.Aliases
  alias KogenCredo.CoreSupport.Ast
  alias KogenCredo.CoreSupport.Paths
  alias KogenCredo.CoreSupport.Scope
  alias KogenCredo.CoreSupport.Settings

  @reraise_kernel [:reraise, :raise, :throw, :exit]
  @reraise_erlang [:raise, :error, :exit, :throw]

  @impl Credo.Check
  def run(%SourceFile{filename: filename} = source_file, params) do
    included = Params.get(params, :included_paths, __MODULE__)
    excluded = Params.get(params, :excluded_paths, __MODULE__)

    if Paths.in_scope?(filename, included, excluded) do
      issue_meta = IssueMeta.for(source_file, params)
      report_kept? = Params.get(params, :report_kept_errors, __MODULE__)

      broad =
        params
        |> Params.get(:broad_exceptions, __MODULE__)
        |> Settings.modules!(:broad_exceptions)

      source_file
      |> SourceFile.ast()
      |> Scope.walk([], &collect_issues(&1, &2, &3, broad, report_kept?, issue_meta))
      |> Enum.sort_by(& &1.line_no)
    else
      []
    end
  end

  defp collect_issues({:try, _, [kw]}, env, acc, broad, report_kept?, issue_meta)
       when is_list(kw),
       do: clauses_issues(kw, broad, env.aliases, report_kept?, issue_meta) ++ acc

  defp collect_issues({kind, _, [_, kw]}, env, acc, broad, report_kept?, issue_meta)
       when kind in [:def, :defp, :defmacro, :defmacrop] and is_list(kw),
       do: clauses_issues(kw, broad, env.aliases, report_kept?, issue_meta) ++ acc

  defp collect_issues(_, _, acc, _, _, _), do: acc

  defp clauses_issues(kw, broad, aliases, report_kept?, issue_meta) do
    for {kind, clauses} <- kw,
        kind in [:rescue, :catch],
        is_list(clauses),
        {:->, meta, [args, body]} <- clauses,
        broad?(kind, args, broad, aliases),
        not reraises?(body, aliases),
        kept? <- [keeps_error?(args, body)],
        report_kept? or not kept? do
      issue(kind, kept?, meta, issue_meta)
    end
  end

  defp issue(kind, kept?, meta, issue_meta) do
    format_issue(issue_meta,
      message: message(kind, kept?),
      trigger: to_string(kind),
      line_no: meta[:line]
    )
  end

  defp message(kind, false) do
    "Broad `#{kind}` loses the error: the exception is neither logged, returned nor raised. " <>
      "Log or return it, rescue the specific exception at the I/O edge, or let it crash."
  end

  defp message(kind, true) do
    "Broad `#{kind}` without re-raise swallows bugs. Rescue the specific exception at the I/O edge " <>
      "and return a typed {:error, reason}, or let it crash."
  end

  defp broad?(:rescue, [pattern], broad, aliases) do
    case pattern do
      {:in, _, [_, mods]} ->
        mods
        |> List.wrap()
        |> Enum.any?(&(Aliases.resolve(&1, aliases) in broad))

      {name, _, ctx} when is_atom(name) and is_atom(ctx) ->
        true

      {:__aliases__, _, _} = mod ->
        Aliases.resolve(mod, aliases) in broad

      _ ->
        false
    end
  end

  defp broad?(:catch, [kind, reason], _, _),
    do: Ast.any_var?(kind) and Ast.any_var?(reason)

  defp broad?(_, _, _, _), do: false

  defp reraises?(body, aliases), do: Ast.walk(body, false, &reraise_step(&1, &2, aliases))

  defp reraise_step(_, true, _), do: true

  defp reraise_step({f, _, args}, _, _) when f in @reraise_kernel and is_list(args), do: true

  defp reraise_step({{:., _, [mod, f]}, _, args}, _, aliases) when is_atom(f) and is_list(args) do
    case Aliases.resolve(mod, aliases) do
      ":erlang" -> f in @reraise_erlang
      "Kernel" -> f in @reraise_kernel
      _ -> false
    end
  end

  defp reraise_step(_, found, _), do: found

  defp keeps_error?(args, body),
    do: mentions?(body, :__STACKTRACE__) or reads_bound_variable?(args, body)

  # Only the exception of a `rescue` and the reason of a `catch` carry the error.
  defp reads_bound_variable?([{:in, _, [variable, _]}], body),
    do: reads_bound_variable?([variable], body)

  defp reads_bound_variable?([_, reason], body), do: reads_bound_variable?([reason], body)

  defp reads_bound_variable?([{name, _, _} = pattern], body),
    do: Ast.var?(pattern) and scan(body, name) == :used

  defp mentions?(ast, name),
    do: Ast.walk(ast, false, &(&2 or match?({^name, _, c} when is_atom(c), &1)))

  # Follows `ast` in evaluation order until it reads the variable `name` (`:used`) or binds that
  # name again for the code that follows (`:rebound`); `:unused` when it does neither.
  defp scan({name, _, context}, name) when is_atom(context), do: :used

  # `@name` is a module attribute, not the variable.
  defp scan({:@, _, _}, _), do: :unused

  defp scan({operator, _, [pattern, value]}, name) when operator in [:=, :<-] do
    with :unused <- scan(value, name), do: scan_pattern(pattern, name)
  end

  defp scan({:match?, _, [pattern, value]}, name) do
    with :unused <- scan(value, name), do: close_scope(scan_pattern(pattern, name))
  end

  defp scan({:->, _, [head, body]}, name) do
    close_scope(with :unused <- scan_pattern(head, name), do: scan(body, name))
  end

  # What stands before `->` in `cond` and after `receive ... after` is an expression.
  defp scan({:cond, _, [[do: clauses]]}, name), do: scan_expression_clauses(clauses, name)

  defp scan({:after, [{:->, _, _} | _] = clauses}, name),
    do: scan_expression_clauses(clauses, name)

  # Only the `do` block sees what the generators and `with` clauses bind, not `else` or `into:`.
  defp scan({form, _, args}, name) when form in [:for, :with] and is_list(args) do
    {options, qualifiers} = Enum.split_with(args, &Keyword.keyword?/1)

    {blocks, outside} =
      options
      |> Enum.concat()
      |> Keyword.split([:do])

    with :unused <- close_scope(scan_in_order(qualifiers ++ Keyword.values(blocks), name)),
         do: scan(outside, name)
  end

  defp scan({block, body}, name) when block in [:do, :else, :rescue, :catch, :after],
    do: close_scope(scan(body, name))

  defp scan({form, _, args}, name) when is_list(args), do: scan_in_order([form | args], name)
  defp scan({left, right}, name), do: scan_in_order([left, right], name)
  defp scan(list, name) when is_list(list), do: scan_in_order(list, name)
  defp scan(_, _), do: :unused

  defp scan_in_order(nodes, name) do
    Enum.reduce_while(nodes, :unused, fn node, :unused ->
      case scan(node, name) do
        :unused -> {:cont, :unused}
        found -> {:halt, found}
      end
    end)
  end

  defp scan_expression_clauses(clauses, name) do
    clauses
    |> Enum.map(fn {:->, _, [[expression], body]} -> {:do, [expression, body]} end)
    |> scan_in_order(name)
  end

  # A pattern or clause head reads the variable only through `^name` or a bitstring size; any
  # other occurrence of the name binds a new variable. A guard sees what the head binds.
  defp scan_pattern([{:when, _, _} = guarded], name), do: scan_pattern(guarded, name)

  defp scan_pattern({:when, _, parts}, name) do
    {patterns, guard} = Enum.split(parts, -1)
    with :unused <- scan_pattern(patterns, name), do: scan(guard, name)
  end

  defp scan_pattern(pattern, name) do
    {binding, reads} =
      Macro.prewalk(pattern, [], fn
        {:^, _, [pinned]}, reads -> {nil, [pinned | reads]}
        {:"::", _, [segment, spec]}, reads -> {segment, [spec | reads]}
        {:@, _, _}, reads -> {nil, reads}
        node, reads -> {node, reads}
      end)

    cond do
      scan(reads, name) == :used -> :used
      mentions?(binding, name) -> :rebound
      true -> :unused
    end
  end

  # A binding made inside a block or clause ends with it.
  defp close_scope(:rebound), do: :unused
  defp close_scope(found), do: found
end
