defmodule KogenCredo.Check.Warning.TestCapturesStderr do
  use Credo.Check,
    base_priority: :low,
    category: :warning,
    param_defaults: [],
    explanations: [
      check: """
      Capturing `:stderr` or `:standard_error` with `ExUnit.CaptureIO` unregisters
      the VM-wide `:standard_error` process, registers a `StringIO` under that
      name, and closes the `StringIO` on release. Concurrent `async: true` tests
      writing to standard error during that window fail with `ArgumentError` or
      `ErlangError` (`:terminated`).

      **Bad:**
      ```elixir
      # test/support/runtime_fixture.ex
      defmodule Shop.RuntimeFixture do
        def run(task), do: ExUnit.CaptureIO.with_io(:stderr, task)
      end
      ```

      **Good:** inject a per-test `StringIO` error device into the code under test,
      or keep the capture inside an `async: false` test module:
      ```elixir
      defmodule Shop.CliTest do
        use ExUnit.Case, async: false
        import ExUnit.CaptureIO

        test "prints usage to stderr" do
          assert capture_io(:stderr, fn -> Shop.Cli.run([]) end) =~ "Usage:"
        end
      end
      ```

      Read are files under a `test/` folder. Reported is any call to
      `ExUnit.CaptureIO.capture_io/2`, `capture_io/3`, `with_io/2` or `with_io/3`
      (qualified, aliased, imported or piped) whose first argument is the literal
      `:stderr` or `:standard_error`, unless the call is inside a serial test
      module (`use ExUnit.Case` with no `async:` option or `async: false`, or a
      template whose last name part ends in `Case` with literal `async: false`).
      `async: true` modules with a `group:` are still reported because other async
      tests run beside them. Files under a `test/support` folder are always
      reported because an async test can call them.

      Limits: process-local captures (`:stdio`, `:standard_io`, `self()`, or the
      default device) are safe and not reported. Dynamic device values, quoted
      code, strings, `use`-injected imports and `apply` are not reported.
      """
    ]

  alias KogenCredo.CoreSupport.Aliases
  alias KogenCredo.CoreSupport.Ast
  alias KogenCredo.CoreSupport.Calls
  alias KogenCredo.CoreSupport.Paths
  alias KogenCredo.CoreSupport.Scope
  alias KogenCredo.TestModuleInfo

  @capture_module "ExUnit.CaptureIO"
  @capture_functions [:capture_io, :with_io]
  @stderr_devices [:stderr, :standard_error]

  @doc false
  @impl Credo.Check
  def run(%SourceFile{filename: filename} = source_file, params) do
    if Paths.in_paths?(filename, ["test/"]) do
      issues(source_file, Paths.in_paths?(filename, ["test/support"]), params)
    else
      []
    end
  end

  defp issues(source_file, support?, params) do
    ast =
      source_file
      |> SourceFile.ast()
      |> Ast.expand_pipes()

    serial =
      if support?,
        do: MapSet.new(),
        else:
          for(
            %{mode: :serial, name: name} <- TestModuleInfo.parse(ast),
            into: MapSet.new(),
            do: name
          )

    issue_meta = IssueMeta.for(source_file, params)

    ast
    |> Macro.prewalk(&drop_quote/1)
    |> Scope.walk([], &collect/3)
    |> Enum.reverse()
    |> Enum.reject(&MapSet.member?(serial, &1.module))
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp drop_quote({:quote, _, args}) when is_list(args), do: nil
  defp drop_quote(node), do: node

  defp issue(issue_meta, %{line: line, fun: fun, device: device}) do
    format_issue(issue_meta,
      message:
        "`ExUnit.CaptureIO.#{fun}(#{inspect(device)}, ...)` replaces the VM-wide " <>
          "`:standard_error` process and races with async tests. Inject an error IO device " <>
          "(such as `StringIO`) per test, or move the capture into an `async: false` test module.",
      trigger: Atom.to_string(fun),
      line_no: line
    )
  end

  defp collect({{:., _, [mod_ast, fun]}, meta, [device | _] = args}, env, acc)
       when fun in @capture_functions and device in @stderr_devices and length(args) in [2, 3] do
    if Aliases.resolve(mod_ast, env.aliases) == @capture_module,
      do: record_call(acc, env, meta, fun, device),
      else: acc
  end

  defp collect({fun, meta, [device | _] = args}, env, acc)
       when fun in @capture_functions and device in @stderr_devices and length(args) in [2, 3] do
    pair = {fun, length(args)}

    if not MapSet.member?(env.locals, pair) and
         Calls.imported(env.imports, pair, &(&1 == @capture_module)) != nil,
       do: record_call(acc, env, meta, fun, device),
       else: acc
  end

  defp collect(_, _, acc), do: acc

  defp record_call(acc, env, meta, fun, device),
    do: [%{module: env.aliases[:__MODULE__], line: meta[:line], fun: fun, device: device} | acc]
end
