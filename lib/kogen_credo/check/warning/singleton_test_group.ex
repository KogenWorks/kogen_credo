defmodule KogenCredo.Check.Warning.SingletonTestGroup do
  use Credo.Check,
    base_priority: :low,
    category: :warning,
    run_on_all: true,
    param_defaults: [included_files: ["test/**/*_test.exs"]],
    explanations: [
      check: """
      ExUnit runs modules with the same `group:` one after another. A group that
      only one module names protects nothing, because every module outside it
      still runs beside it. It only costs: ExUnit starts grouped modules after
      all ungrouped ones, so such a module starts late and can end the run alone.

      **Bad:** no other test module names `:billing`.

      ```elixir
      use ExUnit.Case, async: true, group: :billing
      ```

      **Good:** `use ExUnit.Case, async: true`, or one group in every module that
      touches a shared state.

      The `group:` option of every `use` line is read, with `ExUnit.Case` or any
      case template, unless the line has the literal `async: false` or no
      `async:` option. A literal atom, a module attribute holding a literal atom
      and `__MODULE__` are known groups.

      A known group that exactly one module names is reported when its line has
      the literal `async: true`. A line with any other `async:` value counts as a
      member and is not reported. A module whose line has `parameterize:` is not
      reported: its group orders its own parameter sets.

      A group with any other value is reported, and while one such group exists
      no group is reported as having one module.

      Known interaction: `GlobalStateInAsync` accepts a module that writes
      node-wide state once it has any group, also a group of its own. Such a
      group does not protect the state. Remove the write (pass the value, or use
      a name unique to the test) or put every module that touches the state into
      one group. A function that already runs in a VM of its own belongs in
      `probe_calls`; do not add a VM to satisfy a check.

      Limits: the check sees only the files Credo gives it that match
      `included_files`, so a run over part of the test folder can report a group
      whose other modules were left out. Modules generated in a loop from one
      `use` line count once.
      """,
      params: [
        included_files: "Path globs of files to check. A file outside them does not count."
      ]
    ]

  alias Credo.Execution.ExecutionIssues
  alias KogenCredo.CoreSupport.Aliases
  alias KogenCredo.CoreSupport.Ast
  alias KogenCredo.CoreSupport.Scope
  alias KogenCredo.SafetySupport

  @unknown_message "The value of this `group:` option is not a literal atom, so it cannot be " <>
                     "compared with the groups of other modules. Write a literal atom."

  @doc false
  @spec run_on_all_source_files(Credo.Execution.t(), [Credo.SourceFile.t()], keyword()) :: :ok
  def run_on_all_source_files(exec, source_files, params) do
    included = Params.get(params, :included_files, __MODULE__)

    lines =
      for source_file <- source_files,
          SafetySupport.path_matches?(source_file.filename, included),
          line <- group_lines(source_file),
          do: line

    for {%{source_file: source_file} = line, message} <- findings(lines) do
      issue =
        source_file
        |> IssueMeta.for(params)
        |> format_issue(message: message, trigger: "use", line_no: line.line)

      ExecutionIssues.append(exec, source_file, issue)
    end

    :ok
  end

  # -- findings --------------------------------------------------------------

  # While one group is unknown, it may be any of the others: no group is known to be alone.
  defp findings(lines) do
    case Enum.filter(lines, &(&1.group == :unknown)) do
      [] ->
        lines
        |> Enum.group_by(& &1.group)
        |> Enum.flat_map(&lone_group/1)

      unknown ->
        Enum.map(unknown, &{&1, @unknown_message})
    end
  end

  defp lone_group({{_, label}, [first | _] = lines}) do
    alone? = Enum.all?(lines, &(&1.module == first.module and not &1.parameterized?))

    case alone? && Enum.find(lines, & &1.async?) do
      %{} = line -> [{line, lone_message(label)}]
      _ -> []
    end
  end

  defp lone_message(label) do
    "No other module shares the group #{label}, so it orders nothing. Delete the `group:` " <>
      "option. If another check asked for the group, first remove the shared state."
  end

  # -- use lines -------------------------------------------------------------

  # The `use` lines of a file that are read and name a group, in source order. Modules are
  # told apart by their `defmodule` in the source, so one that a loop generates counts once.
  defp group_lines(source_file) do
    ast = Credo.SourceFile.ast(source_file)
    aliases = aliases_by_position(ast)
    outside = %{id: {source_file.filename, :outside}, name: nil, attrs: %{}}

    {_, {_, lines}} =
      Macro.traverse(ast, {[outside], []}, &enter(&1, &2, source_file, aliases), &leave/2)

    Enum.reverse(lines)
  end

  # The aliases in force at each `defmodule`, module attribute and `use`.
  defp aliases_by_position(ast) do
    Scope.walk(ast, %{}, fn
      {form, meta, _}, env, acc when form in [:defmodule, :@, :use] ->
        Map.put(acc, position(meta), env.aliases)

      _, _, acc ->
        acc
    end)
  end

  defp position(meta), do: {meta[:line], meta[:column]}

  # The accumulator holds the enclosing modules, innermost first, and the lines found.
  defp enter({:defmodule, meta, [name, _]} = node, {modules, lines}, source_file, aliases) do
    module = %{
      id: {source_file.filename, position(meta)},
      name: module_name(name, modules, Map.fetch!(aliases, position(meta))),
      attrs: %{}
    }

    {node, {[module | modules], lines}}
  end

  defp enter({:@, meta, [{name, _, [value]}]} = node, {[module | modules], lines}, _, aliases) do
    group = group_of(value, module, Map.fetch!(aliases, position(meta)))

    {node, {[put_in(module.attrs[name], group) | modules], lines}}
  end

  defp enter({:use, meta, [_, opts]} = node, {[module | _] = modules, lines}, file, aliases) do
    case group_line(opts, module, Map.fetch!(aliases, position(meta))) do
      nil ->
        {node, {modules, lines}}

      line ->
        {node, {modules, [Map.merge(line, %{source_file: file, line: meta[:line]}) | lines]}}
    end
  end

  defp enter(node, acc, _, _), do: {node, acc}

  defp leave({:defmodule, _, [_, _]} = node, {[_ | modules], lines}),
    do: {node, {modules, lines}}

  defp leave(node, acc), do: {node, acc}

  # A line with the literal `async: false` or no `async:` is not read, and neither is one that
  # names no group.
  defp group_line(opts, module, aliases) do
    with true <- Keyword.keyword?(opts),
         {:ok, async} when async != false <- Keyword.fetch(opts, :async),
         {:ok, value} <- Keyword.fetch(opts, :group),
         group when group != nil <- group_of(value, module, aliases) do
      %{
        module: module.id,
        group: group,
        async?: async == true,
        parameterized?: Keyword.has_key?(opts, :parameterize)
      }
    else
      _ -> nil
    end
  end

  # The full name of a `defmodule` inside `modules`, or `nil` when it cannot be read. The
  # last of `modules` stands for the code outside every module.
  defp module_name({:__aliases__, _, [first | _] = parts}, [%{name: outer}, _ | _], _)
       when is_atom(first) and first != :"Elixir" do
    if outer && Enum.all?(parts, &is_atom/1), do: Ast.join_name([outer | parts])
  end

  defp module_name(name, [%{name: nil} | _], aliases),
    do: Aliases.resolve(name, Map.delete(aliases, :__MODULE__))

  defp module_name(name, [%{name: outer} | _], aliases),
    do: Aliases.resolve(name, Map.put(aliases, :__MODULE__, outer))

  # -- groups ----------------------------------------------------------------

  # `nil` names no group and `:unknown` is a value that is no literal atom. A known group is
  # `{key, label}`: modules with equal keys share it, and the label is what `inspect/1` writes.
  defp group_of(nil, _, _), do: nil

  defp group_of(atom, _, _) when is_atom(atom), do: {inspect(atom), inspect(atom)}

  defp group_of({:@, _, [{name, _, context}]}, module, _) when is_atom(context),
    do: Map.get(module.attrs, name, :unknown)

  defp group_of({:__MODULE__, _, context}, module, _) when is_atom(context),
    do: own_group(module, [])

  defp group_of({:__aliases__, _, [{:__MODULE__, _, context} | rest]}, module, _)
       when is_atom(context),
       do: own_group(module, rest)

  defp group_of({:__aliases__, _, _} = node, _, aliases) do
    case Aliases.resolve(node, aliases) do
      nil -> :unknown
      name -> {name, name}
    end
  end

  defp group_of(_, _, _), do: :unknown

  # `__MODULE__`, alone or before `rest`. Where the module's name cannot be read, the group
  # belongs to that module alone.
  defp own_group(module, rest) do
    cond do
      not Enum.all?(rest, &is_atom/1) ->
        :unknown

      module.name ->
        name = Ast.join_name([module.name | rest])
        {name, name}

      true ->
        label = Enum.join(["__MODULE__" | rest], ".")
        {{module.id, label}, label}
    end
  end
end
