defmodule KogenCredo.Check.Warning.RuntimeEnvDevDefaultTest do
  use Credo.Test.Case, async: true

  alias KogenCredo.Check.Warning.RuntimeEnvDevDefault

  test "it should report System.get_env with /Users/ default in config/runtime.exs" do
    """
    codegen_dir = System.get_env("CODEGEN_DIR", "/Users/me/codegen")
    """
    |> to_source_file("config/runtime.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> assert_issue(fn issue ->
      assert issue.message =~ "/Users/me/codegen"
    end)
  end

  test "it should report System.get_env with /home/ default in config/runtime.exs" do
    """
    base_dir = System.get_env("BASE_DIR", "/home/deploy/app")
    """
    |> to_source_file("config/runtime.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> assert_issue(fn issue ->
      assert issue.message =~ "/home/deploy/app"
    end)
  end

  test "it should report System.get_env with ~/ default in config/runtime.exs" do
    """
    config_path = System.get_env("CONFIG_PATH", "~/config/app.exs")
    """
    |> to_source_file("config/runtime.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> assert_issue(fn issue ->
      assert issue.message =~ "~/config/app.exs"
    end)
  end

  test "it should NOT report System.get_env with a production default string" do
    """
    pool_size = System.get_env("POOL_SIZE", "10")
    """
    |> to_source_file("config/runtime.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> refute_issues()
  end

  test "it should NOT report System.get_env with no default" do
    """
    codegen_dir = System.get_env("CODEGEN_DIR")
    """
    |> to_source_file("config/runtime.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> refute_issues()
  end

  test "it should report a developer-machine path after System.get_env ||" do
    """
    codegen_dir = System.get_env("CODEGEN_DIR") || "/Users/me/fallback"
    """
    |> to_source_file("config/runtime.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> assert_issue(fn issue ->
      assert issue.message =~ "/Users/me/fallback"
      assert issue.line_no == 1
    end)
  end

  test "it should NOT report System.get_env with /Users/ default in config/dev.exs" do
    """
    codegen_dir = System.get_env("CODEGEN_DIR", "/Users/me/codegen")
    """
    |> to_source_file("config/dev.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> refute_issues()
  end

  test "it should NOT report System.get_env with /Users/ default in a lib file" do
    """
    defmodule MyModule do
      def get_dir do
        System.get_env("DIR", "/Users/me/dir")
      end
    end
    """
    |> to_source_file("lib/my_module.ex")
    |> run_check(RuntimeEnvDevDefault)
    |> refute_issues()
  end

  test "it should report the correct line number" do
    """
    import Config

    codegen_dir = System.get_env("CODEGEN_DIR", "/Users/me/codegen")
    """
    |> to_source_file("config/runtime.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> assert_issue(fn issue ->
      assert issue.line_no == 3
    end)
  end

  test "it should report an example host in a production if block, in both forms" do
    """
    import Config

    if config_env() == :prod do
      host = System.get_env("PHX_HOST") || "example.com"
      url = System.get_env("SITE_URL", "https://shop.example.org/start")
    end
    """
    |> to_source_file("config/runtime.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> assert_issues(fn issues ->
      findings = Enum.map(issues, &{&1.line_no, &1.message})
      assert [{4, host}, {5, url}] = Enum.sort(findings)
      assert host =~ "PHX_HOST"
      assert host =~ ~s("example.com")
      assert host =~ "links and mails"
      assert host =~ "System.fetch_env!/1"
      assert url =~ "SITE_URL"
      assert url =~ "https://shop.example.org/start"
    end)
  end

  test "it should report an example host in the :prod clause, with piped get_env" do
    """
    case config_env() do
      :prod -> "PHX_HOST" |> System.get_env() || "shop.example"
      _ -> :ok
    end
    """
    |> to_source_file("config/runtime.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> assert_issue(fn issue -> assert issue.line_no == 2 end)
  end

  test "it should report one finding for a default in nested production blocks" do
    """
    if config_env() == :prod do
      case config_env() do
        :prod -> System.get_env("PHX_HOST", "example.net")
      end
    end
    """
    |> to_source_file("config/runtime.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> assert_issue(fn issue -> assert issue.line_no == 3 end)
  end

  test "it should NOT report an example host outside a production block" do
    """
    System.get_env("PHX_HOST") || "example.com"

    if config_env() == :prod do
      :ok
    else
      System.get_env("PHX_HOST", "example.com")
    end

    case config_env() do
      :prod -> :ok
      _ -> System.get_env("PHX_HOST") || "example.com"
    end
    """
    |> to_source_file("config/runtime.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> refute_issues()
  end

  test "it should NOT report an example host in another file" do
    """
    if config_env() == :prod do
      System.get_env("PHX_HOST") || "example.com"
    end
    """
    |> to_source_file("config/dev.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> refute_issues()
  end

  test "it should NOT report other production defaults" do
    """
    if config_env() == :prod do
      System.get_env("PORT") || "4000"
      System.get_env("HOST", "localhost")
      System.get_env("IP") || "127.0.0.1"
      System.get_env("HOST") || "counterexample.com"
      System.get_env("HOST") || "example.com:4000"
      System.get_env("FROM") || "shop@mail.example.com"
      System.get_env("HINT") || "see https://example.com"
      System.get_env("A") || System.get_env("B") || "example.com"
    end
    """
    |> to_source_file("config/runtime.exs")
    |> run_check(RuntimeEnvDevDefault)
    |> refute_issues()
  end
end
