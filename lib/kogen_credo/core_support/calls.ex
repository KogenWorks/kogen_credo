defmodule KogenCredo.CoreSupport.Calls do
  @moduledoc """
  AST helpers for checks that follow calls between the functions of a module.

  Everything here is syntactic: no compilation, no type information.
  """

  alias KogenCredo.CoreSupport.Ast

  @text_sigils [:sigil_s, :sigil_S, :sigil_c, :sigil_C]

  @doc """
  The `{name, args, guard}` of a function head. A head whose name is not written
  literally has no name, and the whole head is its only argument.
  """
  @spec head_parts(Macro.t()) :: {atom() | nil, [Macro.t()], Macro.t()}
  def head_parts({:when, _, [call, guard]}) do
    {name, args, _} = head_parts(call)
    {name, args, guard}
  end

  def head_parts({name, _, args}) when is_atom(name) and is_list(args), do: {name, args, nil}
  def head_parts({name, _, _}) when is_atom(name), do: {name, [], nil}
  def head_parts(other), do: {nil, [other], nil}

  @doc """
  The full arity of a parameter list, and the range of arities that reach it
  through default arguments.
  """
  @spec arities([Macro.t()]) :: {arity(), Range.t()}
  def arities(args) do
    full = length(args)
    defaults = Enum.count(args, &match?({:\\, _, _}, &1))

    {full, (full - defaults)..full}
  end

  @doc """
  Rewrites a capture of a named function (`&name/1`, `&Mod.name/1`) into a call
  without arguments that keeps the arity under the `:captured` metadata key.
  """
  @spec capture(Macro.t()) :: {:ok, Macro.t()} | :error
  def capture({:&, _, [{:/, _, [{{:., _, _} = dot, meta, []}, arity]}]}) when is_integer(arity),
    do: {:ok, {dot, Keyword.put(meta, :captured, arity), []}}

  def capture({:&, _, [{:/, _, [{name, meta, variable}, arity]}]})
      when is_atom(name) and is_atom(variable) and is_integer(arity),
      do: {:ok, {name, Keyword.put(meta, :captured, arity), []}}

  def capture(_), do: :error

  @doc "The arity of a call, also of one that `capture/1` made."
  @spec arity([Macro.t()], keyword()) :: arity()
  def arity(args, meta), do: meta[:captured] || length(args)

  @doc """
  The first imported module (see `KogenCredo.CoreSupport.Scope.walk/3`) that brings
  in `{name, arity}` and for which `relevant?` is truthy, or `nil`.
  """
  @spec imported(list(), {atom(), arity()}, (Ast.module_name() -> term())) ::
          Ast.module_name() | nil
  def imported(imports, pair, relevant?) do
    Enum.find_value(imports, fn {module, only} ->
      if imports?(only, pair) and relevant?.(module), do: module
    end)
  end

  defp imports?(:all, _), do: true
  defp imports?({:except, pairs}, pair), do: pair not in pairs
  defp imports?(pairs, pair), do: pair in pairs

  @doc "True when `module.name` is a call that starts a second Erlang VM."
  @spec second_vm?(Ast.module_name() | nil, atom()) :: boolean()
  def second_vm?(module, name),
    do: module in [":peer", ":slave"] and name in [:start, :start_link]

  @doc "The text of a string, sigil or charlist literal without interpolation, or `nil`."
  @spec literal_text(Macro.t()) :: String.t() | nil
  def literal_text(text) when is_binary(text), do: text

  def literal_text({sigil, _, [{:<<>>, _, [text]}, _]})
      when sigil in @text_sigils and is_binary(text),
      do: text

  def literal_text([_ | _] = chars) do
    if Enum.all?(chars, &is_integer/1), do: List.to_string(chars)
  end

  def literal_text(_), do: nil

  @doc "Adds to `set` the ends of the edges that begin in it, until nothing is new."
  @spec closure(MapSet.t(), [{term(), term()}]) :: MapSet.t()
  def closure(set, edges) do
    grown = for {from, to} <- edges, MapSet.member?(set, from), into: set, do: to

    if MapSet.equal?(grown, set), do: set, else: closure(grown, edges)
  end
end
