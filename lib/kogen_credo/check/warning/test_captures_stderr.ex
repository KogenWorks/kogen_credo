defmodule KogenCredo.Check.Warning.TestCapturesStderr do
  use Credo.Check,
    base_priority: :low,
    category: :warning,
    param_defaults: [],
    explanations: [
      check: """
      Capturing `:stderr` or `:standard_error` with `ExUnit.CaptureIO` replaces
      the VM-wide `:standard_error` process with a temporary `StringIO` and
      closes it when the capture ends. Concurrent async tests writing to
      standard error during the swap can fail on a terminated device.

      **Bad:**
      ```elixir
      # test/support/helper.ex
      defmodule Shop.Helper do
        def run(fun), do: ExUnit.CaptureIO.with_io(:stderr, fun)
      end
      ```

      **Good:** inject a per-test error IO device such as `StringIO`, or move
      the capture into an `async: false` test module.

      Read are files under a `test/` folder (matched on path segments, including
      umbrella paths such as `apps/shop/test/`). Reported are calls to
      `ExUnit.CaptureIO.capture_io/2,3` and `ExUnit.CaptureIO.with_io/2,3` whose
      first argument after pipe expansion is the literal `:stderr` or
      `:standard_error`. Calls are resolved through lexical aliases and imports,
      without creating atoms for uncompiled module names.

      In files under `test/` outside `test/support`, calls directly inside a
      serial test module are exempt: a module with a top-level `use ExUnit.Case`
      with no `async` option or literal `async: false`, or a template whose last
      dotted name part ends in `Case` with literal `async: false`. When a module
      uses both `ExUnit.Case` and a template, the `ExUnit.Case` line alone
      decides. Nested modules are classified independently. In files under
      `test/support`, matching calls are always reported regardless of `use`
      options.

      Not reported: process-local captures (`:stdio`, `:standard_io`, `self()`,
      or default-device calls), dynamic device expressions, locally shadowed
      definitions, quoted code, strings, macro-injected imports, and dynamic
      `apply` calls.
      """
    ]

  alias KogenCredo.CoreSupport.Aliases
  alias KogenCredo.CoreSupport.Ast
  alias KogenCredo.CoreSupport.Calls
  alias KogenCredo.CoreSupport.Paths
  alias KogenCredo.CoreSupport.Scope

  @capture_module "ExUnit.CaptureIO"
  @capture_funs [:capture_io, :with_io]
  @capture_arities [2, 3]
  @stderr_devices [:stderr, :standard_error]

  @module_id :kogen_stderr_module_id
  @top_use :kogen_stderr_top_use

  @doc false
  @impl Credo.Check
  def run(%SourceFile{filename: filename} = source_file, params) do
    if Paths.in_paths?(filename, ["test"]) do
      in_support? = Paths.in_paths?(filename, ["test/support"])
      issues(source_file, params, in_support?)
    else
      []
    end
  end

  defp issues(source_file, params, in_support?) do
    ast =
      source_file
      |> SourceFile.ast()
      |> Ast.expand_pipes()

    {marked, _} = mark(ast, nil, false, 0)
    %{uses: uses, calls: calls} = Scope.walk(marked, %{uses: %{}, calls: []}, &collect/3)
    serial_ids = if in_support?, do: MapSet.new(), else: serial_module_ids(uses)
    issue_meta = IssueMeta.for(source_file, params)

    calls
    |> Enum.reject(&MapSet.member?(serial_ids, &1.module_id))
    |> Enum.sort_by(& &1.line)
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp issue(issue_meta, %{call: call, arity: arity, device: device, line: line}) do
    format_issue(issue_meta,
      message:
        "`#{call}/#{arity}` on `#{inspect(device)}` replaces the VM-wide `:standard_error` " <>
          "process and races with async tests. Inject a per-test error IO device such as " <>
          "`StringIO`, or move the capture into an `async: false` test module.",
      trigger: to_string(call),
      line_no: line
    )
  end

  # -- marking -----------------------------------------------------------------

  defp mark({:quote, _, args}, _, _, next_id) when is_list(args), do: {nil, next_id}

  defp mark({:defmodule, meta, [name, body]}, module_id, _, next_id) do
    inner_id = next_id + 1
    {marked_name, after_name} = mark(name, module_id, false, inner_id)
    {marked_body, done} = mark_module_body(body, inner_id, after_name)

    {{:defmodule, meta, [marked_name, marked_body]}, done}
  end

  defp mark({block, meta, args}, _, _, next_id)
       when block in [:defimpl, :defprotocol] and is_list(args) do
    inner_id = next_id + 1
    {marked_args, done} = mark(args, inner_id, false, inner_id)

    {{block, meta, marked_args}, done}
  end

  defp mark({:use, meta, args}, module_id, true, next_id) when is_list(args) do
    {marked_args, done} = mark(args, module_id, false, next_id)

    tagged =
      meta
      |> Keyword.put(@module_id, module_id)
      |> Keyword.put(@top_use, module_id)

    {{:use, tagged, marked_args}, done}
  end

  defp mark({:__block__, meta, exprs}, module_id, top?, next_id) when is_list(exprs) do
    {marked_exprs, done} =
      Enum.map_reduce(exprs, next_id, &mark(&1, module_id, top?, &2))

    {{:__block__, Keyword.put(meta, @module_id, module_id), marked_exprs}, done}
  end

  defp mark({form, meta, args}, module_id, _, next_id) when is_list(args) do
    {marked_form, after_form} = mark(form, module_id, false, next_id)
    {marked_args, done} = mark(args, module_id, false, after_form)

    {{marked_form, Keyword.put(meta, @module_id, module_id), marked_args}, done}
  end

  defp mark({left, right}, module_id, _, next_id) do
    {marked_left, after_left} = mark(left, module_id, false, next_id)
    {marked_right, done} = mark(right, module_id, false, after_left)

    {{marked_left, marked_right}, done}
  end

  defp mark(list, module_id, _, next_id) when is_list(list),
    do: Enum.map_reduce(list, next_id, &mark(&1, module_id, false, &2))

  defp mark(other, _, _, next_id), do: {other, next_id}

  defp mark_module_body([do: body], module_id, next_id) do
    {marked, done} = mark(body, module_id, true, next_id)
    {[do: marked], done}
  end

  defp mark_module_body(other, module_id, next_id),
    do: mark(other, module_id, false, next_id)

  # -- collection --------------------------------------------------------------

  defp collect({:use, meta, [mod | rest]}, env, acc) do
    case meta[@top_use] do
      id when is_integer(id) ->
        case Aliases.resolve(mod, env.aliases) do
          nil ->
            acc

          name ->
            opts = List.first(rest) || []
            entry = {name, opts}
            %{acc | uses: Map.update(acc.uses, id, [entry], &[entry | &1])}
        end

      _ ->
        acc
    end
  end

  defp collect({{:., _, [target, fun]}, meta, args}, env, acc)
       when fun in @capture_funs and is_list(args) do
    with arity when arity in @capture_arities <- length(args),
         [device | _] when device in @stderr_devices <- args,
         @capture_module <- Aliases.resolve(target, env.aliases) do
      record_call(acc, meta, fun, arity, device)
    else
      _ -> acc
    end
  end

  defp collect({fun, meta, args}, env, acc)
       when fun in @capture_funs and is_list(args) do
    arity = length(args)

    with true <- arity in @capture_arities,
         [device | _] when device in @stderr_devices <- args,
         false <- MapSet.member?(env.locals, {fun, arity}),
         @capture_module <- Calls.imported(env.imports, {fun, arity}, &(&1 == @capture_module)) do
      record_call(acc, meta, fun, arity, device)
    else
      _ -> acc
    end
  end

  defp collect(_, _, acc), do: acc

  defp record_call(acc, meta, fun, arity, device) do
    call = %{
      module_id: meta[@module_id],
      call: fun,
      arity: arity,
      device: device,
      line: meta[:line] || 1
    }

    %{acc | calls: [call | acc.calls]}
  end

  # -- serial module classification --------------------------------------------

  defp serial_module_ids(uses_by_module) do
    for {id, reversed_uses} <- uses_by_module,
        serial_uses?(Enum.reverse(reversed_uses)),
        into: MapSet.new(),
        do: id
  end

  defp serial_uses?(uses) do
    case Enum.find(uses, fn {name, _} -> name == "ExUnit.Case" end) do
      {_, opts} -> ex_unit_serial?(opts)
      nil -> Enum.any?(uses, &template_serial?/1)
    end
  end

  defp ex_unit_serial?(opts) when is_list(opts) do
    if Keyword.keyword?(opts) do
      case Keyword.fetch(opts, :async) do
        :error -> true
        {:ok, false} -> true
        _ -> false
      end
    else
      false
    end
  end

  defp ex_unit_serial?(_), do: false

  defp template_serial?({name, opts}) when is_list(opts) do
    last_part =
      name
      |> String.split(".")
      |> List.last()

    String.ends_with?(last_part, "Case") and Keyword.keyword?(opts) and
      Keyword.fetch(opts, :async) == {:ok, false}
  end

  defp template_serial?(_), do: false
end
