defmodule KogenCredo.Check.Warning.RuntimeEnvDevDefault do
  @moduledoc """
  A check that finds literal `System.get_env` defaults in `config/runtime.exs` that cannot be
  right on a production server: developer-machine paths and example hosts.

  When the variable is missing, the application starts anyway. It then uses a path that does
  not exist on the server, or puts the example host into every link and mail it sends.

  A default is the second argument of `System.get_env/2` or the literal right side of `||`
  after `System.get_env/1`.

  Developer-machine paths are detected anywhere in the file, in both forms:

  - `System.get_env("VAR", "/Users/...")` — macOS home directory
  - `System.get_env("VAR") || "/home/..."` — Linux home directory
  - `System.get_env("VAR", "~/...")` — tilde-expanded home path

  Example hosts are detected in both forms, but only inside the do block of an
  `if config_env() == :prod` or inside the `:prod ->` clause of `case config_env()`:

  - `System.get_env("PHX_HOST") || "example.com"` — `example.com`, `example.org`,
    `example.net` or a name below one of them
  - `System.get_env("PHX_HOST", "shop.example")` — a name ending in `.example`
  - `System.get_env("SITE_URL") || "https://example.com/start"` — such a host in a URL

  The check does NOT fire on:

  - `System.get_env("VAR")` — no default, safe
  - `"localhost"`, `"127.0.0.1"` or any other default, including text that only contains an
    example name, such as `"counterexample.com"`
  - An example host outside the production blocks named above
  - `Path.expand("~/foo")` — a function call, not a string literal default
  - Files other than `config/runtime.exs`

  This check is file-scoped to `config/runtime.exs` only.
  """

  use Credo.Check,
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      Developer-machine paths and, in production blocks, example hosts as `System.get_env`
      defaults (second argument or `||`) let the application start without the variable, with
      a path that does not exist on the server or with an example host in its links and mails.

      ## Examples

      **Bad:**
      ```elixir
      # config/runtime.exs
      codegen_dir = System.get_env("CODEGEN_DIR", "/Users/me/codegen")

      if config_env() == :prod do
        host = System.get_env("PHX_HOST") || "example.com"
      end
      ```

      **Good:**
      ```elixir
      # config/runtime.exs
      codegen_dir = System.get_env("CODEGEN_DIR")
      # Require the var to be set in prod; use a .env file locally.

      if config_env() == :prod do
        host = System.fetch_env!("PHX_HOST")
      end
      ```
      """
    ]

  @doc false
  @spec run(Credo.SourceFile.t(), keyword()) :: [Credo.Issue.t()]
  def run(%Credo.SourceFile{} = source_file, params) do
    filename = source_file.filename || ""

    if String.ends_with?(filename, "config/runtime.exs") do
      issue_meta = IssueMeta.for(source_file, params)
      path_issues(source_file, issue_meta) ++ host_issues(source_file, issue_meta)
    else
      []
    end
  end

  defp path_issues(source_file, issue_meta) do
    for {_, default, line_no} <- literal_defaults(source_file),
        dev_machine_path?(default) do
      path_issue(issue_meta, default, line_no)
    end
  end

  defp host_issues(source_file, issue_meta) do
    for block <- Credo.Code.prewalk(source_file, &collect_production_blocks/2),
        {variable, default, line_no} <- literal_defaults(block),
        example_host?(default) do
      host_issue(issue_meta, variable, default, line_no)
    end
  end

  # A collected block is taken out of the walk, so that a production block inside it is not
  # collected again and each default gives one finding.
  defp collect_production_blocks(
         {:if, _, [{:==, _, [{:config_env, _, []}, :prod]}, [{:do, block} | other]]},
         blocks
       ),
       do: {other, [block | blocks]}

  defp collect_production_blocks({:case, _, [{:config_env, _, []}, [do: clauses]]}, blocks) do
    {production, other} = Enum.split_with(clauses, &match?({:->, _, [[:prod], _]}, &1))
    {other, production ++ blocks}
  end

  defp collect_production_blocks(ast, blocks), do: {ast, blocks}

  defp literal_defaults(ast), do: Credo.Code.prewalk(ast, &collect_literal_default/2)

  defp collect_literal_default(ast, defaults) do
    case literal_default(ast) do
      nil -> {ast, defaults}
      default -> {ast, [default | defaults]}
    end
  end

  # System.get_env("KEY") || "default_string"
  defp literal_default({:||, _, [left, default]}) when is_binary(default) do
    case expand_pipe(left) do
      {{:., meta, [{:__aliases__, _, [:System]}, :get_env]}, _, [variable]} ->
        {variable, default, meta[:line] || 1}

      _ ->
        nil
    end
  end

  # System.get_env("KEY", "default_string")
  defp literal_default(ast) do
    case expand_pipe(ast) do
      {{:., meta, [{:__aliases__, _, [:System]}, :get_env]}, _, [variable, default]}
      when is_binary(default) ->
        {variable, default, meta[:line] || 1}

      _ ->
        nil
    end
  end

  # `"KEY" |> System.get_env("default")` is the same call.
  defp expand_pipe({:|>, _, [key, {{:., _, [_, _]} = dot, meta, args}]}) when is_list(args),
    do: {dot, meta, [key | args]}

  defp expand_pipe(ast), do: ast

  defp dev_machine_path?(string) do
    String.starts_with?(string, ["/Users/", "/home/", "~/"])
  end

  # The host of a URL default, otherwise the whole default.
  defp example_host?(default) do
    host =
      case URI.new(default) do
        {:ok, %URI{host: host}} when is_binary(host) -> host
        _ -> default
      end

    String.match?(
      host,
      ~r/\A(([a-z0-9_-]+\.)*example\.(com|org|net)|([a-z0-9_-]+\.)+example)\z/i
    )
  end

  defp path_issue(issue_meta, default, line_no) do
    format_issue(issue_meta,
      message:
        "Hardcoded developer-machine path \"#{default}\" as System.get_env default in " <>
          "runtime.exs — use a non-path default or no default and let the call fail in prod.",
      line_no: line_no
    )
  end

  defp host_issue(issue_meta, variable, default, line_no) do
    format_issue(issue_meta,
      message:
        "Example host \"#{default}\" as production default of #{Macro.to_string(variable)} — " <>
          "links and mails would carry it when the variable is missing. " <>
          "Use System.fetch_env!/1 instead.",
      line_no: line_no
    )
  end
end
