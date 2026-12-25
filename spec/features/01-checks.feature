Feature: Credo checks and catalog parity
  KogenCredo checks run through Credo's check runner on parsed Elixir source files without loading analyzed modules.

  @CRD-1
  Scenario: BroadRescue reports only clauses that lose the error and FailOpenWith reports silent fallbacks
    Given Elixir source "lib/shop/orders.ex":
      """
      defmodule Shop.Orders do
        def swallow do
          work()
        rescue
          _ -> :error
        end

        def kept do
          work()
        rescue
          e -> {:error, e}
        end

        def stack do
          work()
        rescue
          _ -> Logger.error(Exception.format_stacktrace(__STACKTRACE__))
        end
      end
      """
    When I run check "KogenCredo.Check.Warning.BroadRescue" with params ""
    Then reported lines are:
      | 5 |
    Given Elixir source "lib/shop/lookup.ex":
      """
      defmodule Shop.Lookup do
        def find(id) do
          with {:ok, item} <- fetch(id) do
            item
          else
            {:error, _} -> nil
          end
        end
      end
      """
    When I run check "KogenCredo.Check.Warning.FailOpenWith" with params ""
    Then reported lines are:
      | 6 |

  @CRD-2
  Scenario: TestReadsSource catches source reads and honors whole-text comparisons and source_paths
    Given Elixir source "test/shop_test.exs":
      """
      defmodule Shop.DocsTest do
        use ExUnit.Case, async: true

        test "reads docs" do
          assert File.read!("docs/guide.md") =~ "title"
        end

        test "compares whole response" do
          expected = File.read!("docs/guide.md")
          assert get("/guide") == expected
        end
      end
      """
    When I run check "KogenCredo.Check.Warning.TestReadsSource" with params ""
    Then reported lines are:
      | 5 |
    Given Elixir source "test/custom_test.exs":
      """
      defmodule Shop.CustomTest do
        use ExUnit.Case, async: true

        test "reads custom" do
          assert File.read!("app/cart.py") =~ "total"
          assert File.read!("lib/shop/cart.ex") =~ "total"
        end
      end
      """
    When I run check "KogenCredo.Check.Warning.TestReadsSource" with params 'source_paths: ["app"]'
    Then reported lines are:
      | 5 |

  @CRD-2
  Scenario: SelfWrittenExpectation catches decoded test-only assertions and helper decodes while allowing product checks
    Given Elixir source "test/self_written_test.exs":
      """
      defmodule Shop.SelfWrittenTest do
        use ExUnit.Case, async: true

        @wanted ~S'{"flows":2,"asks_again":true}'
        @all %{"kept" => ~S'{"kept":true}'}

        defp wanted(id), do: Jason.decode!(Map.fetch!(@all, id))

        test "self written" do
          exp = Jason.decode!(@wanted)
          assert exp["flows"] == 2
        end

        test "helper decode" do
          exp = wanted("kept")
          assert Shop.status() == 200 and exp["kept"]
        end

        test "real check" do
          exp = Jason.decode!(@wanted)
          assert Shop.flows() == exp["flows"]
        end
      end
      """
    When I run check "KogenCredo.Check.Warning.SelfWrittenExpectation" with params ""
    Then reported lines are:
      | 11 |
      | 16 |

  @CRD-2
  Scenario: TestStartsOsProcess, UnlistedStartHelper, and UndeclaredTestInput enforce test boundaries
    Given Elixir source "test/proc_test.exs":
      """
      defmodule Shop.ProcTest do
        use ExUnit.Case, async: true

        test "unannotated" do
          System.cmd("echo", ["hi"])
        end

        @tag os_process: :product_program
        test "annotated" do
          System.cmd("echo", ["hi"])
        end
      end
      """
    When I run check "KogenCredo.Check.Warning.TestStartsOsProcess" with params ""
    Then reported lines are:
      | 5 |
    Given Elixir source "test/support/vm_helper.ex":
      """
      defmodule Shop.VmHelper do
        def boot, do: System.cmd("elixir", ["-e", "1"])
      end
      """
    When I run check "KogenCredo.Check.Warning.UnlistedStartHelper" with params ""
    Then reported lines are:
      | 2 |
    When I run check "KogenCredo.Check.Warning.UnlistedStartHelper" with params 'start_calls: ["Shop.VmHelper.boot"]'
    Then no issues are reported
    Given Elixir source "test/input_test.exs":
      """
      defmodule Shop.InputTest do
        use ExUnit.Case, async: true

        test "reads readme" do
          assert File.read!("README.md") != ""
        end
      end
      """
    When I run check "KogenCredo.Check.Warning.UndeclaredTestInput" with params ""
    Then reported lines are:
      | 5 |

  @CRD-3
  Scenario: SerialReason reads Case templates and accepts string or module allowed_modules
    Given Elixir source "test/shop_cart_test.exs":
      """
      defmodule Shop.CartTest do
        use Shop.ConnCase, async: false

        test "serial" do
          assert 1 == 1
        end
      end
      """
    When I run check "KogenCredo.Check.Warning.SerialReason" with params ""
    Then reported lines are:
      | 1 |
    When I run check "KogenCredo.Check.Warning.SerialReason" with params 'allowed_modules: ["Shop.CartTest"]'
    Then no issues are reported

  @CRD-3
  Scenario: SingletonTestGroup, TableLockInAsync, and GlobalNameInventory catch isolation faults
    Given Elixir files:
      | path                | source                                                                         |
      | test/only_test.exs  | defmodule OnlyTest do\n  use ExUnit.Case, async: true, group: :lonely\nend    |
      | test/pair1_test.exs | defmodule Pair1Test do\n  use ExUnit.Case, async: true, group: :shared\nend   |
      | test/pair2_test.exs | defmodule Pair2Test do\n  use ExUnit.Case, async: true, group: :shared\nend   |
    When I run check "KogenCredo.Check.Warning.SingletonTestGroup" across those files with params ""
    Then reported files and lines are:
      | test/only_test.exs:2 |
    Given Elixir source "test/lock_test.exs":
      """
      defmodule Shop.LockTest do
        use Shop.DataCase, async: true

        test "locks table" do
          Repo.query!("LOCK TABLE orders IN EXCLUSIVE MODE")
        end
      end
      """
    When I run check "KogenCredo.Check.Warning.TableLockInAsync" with params ""
    Then reported lines are:
      | 5 |
    Given Elixir source "lib/shop/worker.ex":
      """
      defmodule Shop.Worker do
        def literal_via, do: GenServer.start_link(__MODULE__, :ok, name: {:via, Registry, {Shop.Registry, "worker"}})
        def dynamic_via(id), do: GenServer.start_link(__MODULE__, :ok, name: {:via, Registry, {Shop.Registry, id}})
      end
      """
    When I run check "KogenCredo.Check.Warning.GlobalNameInventory" with params ""
    Then reported lines are:
      | 2 |

  @CRD-4
  Scenario: Query, runtime-env, and domain-reach checks catch regressions and honor documented exceptions
    Given Elixir source "lib/shop/queries.ex":
      """
      defmodule Shop.Queries do
        import Ecto.Query

        def paged(query) do
          query |> limit(21) |> Repo.all() |> Enum.take(20)
        end

        def unpaged(query) do
          query |> Repo.all() |> Enum.take(20)
        end
      end
      """
    When I run check "KogenCredo.Check.Warning.RepoAllThenTrim" with params ""
    Then reported lines are:
      | 9 |
    Given Elixir source "lib/shop/items.ex":
      """
      defmodule Shop.Items do
        import Ecto.Query

        def stable(account_id) do
          from(r in Item, where: r.account_id == ^account_id and r.active == true, order_by: [asc: r.seq], limit: 20)
        end

        def unstable_or_where(account_id) do
          from(r in Item, where: r.account_id == ^account_id, or_where: r.active == true, order_by: [asc: r.seq], limit: 20)
        end

        def unstable_missing_fix do
          from(r in Item, order_by: [asc: r.seq], limit: 20)
        end
      end
      """
    When I run check "KogenCredo.Check.Warning.LimitWithoutStableOrder" with params 'unique_groups: [[:account_id, :seq]]'
    Then reported lines are:
      | 9 |
      | 13 |
    Given Elixir source "lib/shop/search.ex":
      """
      defmodule Shop.Search do
        import Ecto.Query

        def safe(q, term) do
          escaped = String.replace(term, ~r/([%_])/, "\\1")
          from(u in q, where: ilike(u.name, ^"%#{escaped}%"))
        end

        def unsafe(q, term) do
          bad = String.replace(term, ~r/[a-z]/, "x")
          from(u in q, where: ilike(u.name, ^"%#{bad}%"))
        end
      end
      """
    When I run check "KogenCredo.Check.Warning.UnescapedLikeInput" with params ""
    Then reported lines are:
      | 11 |
    Given Elixir source "config/runtime.exs":
      """
      import Config

      if config_env() == :prod do
        config :shop, host: System.get_env("PHX_HOST", "example.com")
      end
      """
    When I run check "KogenCredo.Check.Warning.RuntimeEnvDevDefault" with params ""
    Then reported lines are:
      | 4 |
    Given Elixir source "lib/shop/accounts/user.ex":
      """
      defmodule Shop.Accounts.User do
        alias Shop.Billing.{Invoice, Payment}
        def ref, do: {Invoice, Payment}
      end
      """
    When I run check "KogenCredo.Check.Warning.DomainReach" with params 'domains: [%{name: "accounts", namespace: Shop.Accounts, paths: ["lib/shop/accounts"]}, %{name: "billing", namespace: Shop.Billing, paths: ["lib/shop/billing"]}]'
    Then reported lines are:
      | 2 |
      | 2 |

  @CRD-5
  Scenario: Analyzing an uncompiled module name creates no atom for it
    When I analyze source referencing a fresh uncompiled module name
    Then no atom exists for that module name

  @CRD-6
  Scenario: Catalog docs and example configuration match every check module in lib
    Then every check module under lib/kogen_credo/check is listed in docs/checks.md and .credo.example.exs
    And .credo.example.exs enables DuplicateHelper and DuplicatedCode excluding test/
    And docs/configuration.md embeds .credo.example.exs verbatim
