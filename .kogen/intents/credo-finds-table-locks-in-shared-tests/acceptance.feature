Feature: Async database tests that lock a shared table are reported
  This feature runs KogenCredo.Check.Warning.TableLockInAsync on source text through Credo's own check runner; no database is used.

  Background:
    Given credo-finds-table-locks-in-shared-tests: the package is compiled

  Scenario: A renamed table in an async database test is reported
    Given credo-finds-table-locks-in-shared-tests: the test file:
      """
      defmodule Shop.OrderTest do
        use Shop.DataCase, async: true

        test "orders are away" do
          Shop.Repo.query!("ALTER TABLE orders RENAME TO orders_away")
        end
      end
      """
    Then credo-finds-table-locks-in-shared-tests: the check without parameters reports these lines and no other:
      | Shop.Repo.query!("ALTER TABLE orders RENAME TO orders_away") |
    And credo-finds-table-locks-in-shared-tests: the message of the only finding contains each of:
      | ALTER TABLE        |
      | lock               |
      | until              |
      | transaction ends   |
      | blocks other tests |
      | write to the table |
      | schema or database |
      | serial             |
      | reason             |

  Scenario: Lower case, a multi-line statement and an interpolated name are read
    Given credo-finds-table-locks-in-shared-tests: the test file:
      """
      defmodule Shop.OrderTest do
        use Shop.DataCase, async: true

        setup do
          Shop.Repo.query!("alter table orders rename to orders_away")
          :ok
        end

        describe "refusals" do
          test "an order is refused" do
            table = "orders"
            Ecto.Adapters.SQL.query!(Shop.Repo, "
              CREATE TRIGGER refuse_#{table}
              BEFORE INSERT ON #{table}
              FOR EACH ROW EXECUTE FUNCTION refuse()
            ")
          end
        end

        defp empty(table), do: Shop.Repo.query("TRUNCATE #{table}")
      end
      """
    Then credo-finds-table-locks-in-shared-tests: the check without parameters reports these lines and no other:
      | Shop.Repo.query!("alter table orders rename to orders_away")  |
      | Ecto.Adapters.SQL.query!(Shop.Repo, "                         |
      | defp empty(table), do: Shop.Repo.query("TRUNCATE #{table}")   |

  Scenario: Only a statement that starts with locking words is reported
    Then credo-finds-table-locks-in-shared-tests: a module with "use Shop.DataCase, async: true" whose test runs the call gives this many findings:
      | call                                                                                        | findings |
      | Shop.Repo.query!("CREATE TRIGGER t BEFORE INSERT ON orders EXECUTE FUNCTION f()")            | 1        |
      | Shop.Repo.query!("CREATE OR REPLACE TRIGGER t AFTER INSERT ON orders EXECUTE FUNCTION f()")  | 1        |
      | Shop.Repo.query!("CREATE CONSTRAINT TRIGGER t AFTER INSERT ON orders EXECUTE FUNCTION f()")  | 1        |
      | Shop.Repo.query!("DROP TRIGGER t ON orders")                                                 | 1        |
      | Shop.Repo.query!("ALTER TABLE orders DROP CONSTRAINT total")                                 | 1        |
      | Shop.Repo.query!("DROP TABLE orders")                                                        | 1        |
      | Shop.Repo.query!("CREATE INDEX i ON orders (id)")                                            | 1        |
      | Shop.Repo.query!("CREATE UNIQUE INDEX i ON orders (id)")                                     | 1        |
      | Shop.Repo.query!("CREATE UNIQUE INDEX CONCURRENTLY i ON orders (id)")                        | 1        |
      | Shop.Repo.query!("DROP INDEX i")                                                             | 1        |
      | Shop.Repo.query!("TRUNCATE orders")                                                          | 1        |
      | Shop.Repo.query!("LOCK TABLE orders")                                                        | 1        |
      | Shop.Repo.query!("CREATE INDEX CONCURRENTLY i ON orders (id)")                               | 0        |
      | Shop.Repo.query!("CREATE FUNCTION f() RETURNS trigger AS 'x' LANGUAGE plpgsql")              | 0        |
      | Shop.Repo.query!("SELECT * FROM notes WHERE body = 'alter table orders'")                    | 0        |
      | Shop.Client.query!("ALTER TABLE orders RENAME TO orders_away")                               | 0        |

  Scenario: Only async modules of a listed case template are read
    Then credo-finds-table-locks-in-shared-tests: a module with the use line whose test runs 'Shop.Repo.query!("ALTER TABLE orders RENAME TO orders_away")' gives this many findings:
      | use line                          | parameters                    | findings |
      | use Shop.DataCase, async: true    |                               | 1        |
      | use Shop.ConnCase, async: true    |                               | 1        |
      | use Shop.LiveCase, async: true    |                               | 1        |
      | use Shop.FeatureCase, async: true |                               | 1        |
      | use Shop.DataCase, async: false   |                               | 0        |
      | use Shop.DataCase                 |                               | 0        |
      | use ExUnit.Case, async: true      |                               | 0        |
      | use Shop.StoreCase, async: true   |                               | 0        |
      | use Shop.StoreCase, async: true   | case_templates: ["StoreCase"] | 1        |
      | use Shop.DataCase, async: true    | case_templates: ["StoreCase"] | 0        |

  Scenario: A module with an isolated tag is not reported
    Given credo-finds-table-locks-in-shared-tests: the test file:
      """
      defmodule Shop.OrderTest do
        use Shop.DataCase, async: true

        @moduletag :own_schema

        test "orders are away" do
          Shop.Repo.query!("ALTER TABLE orders RENAME TO orders_away")
        end
      end
      """
    Then credo-finds-table-locks-in-shared-tests: the check without parameters reports these lines and no other:
      | Shop.Repo.query!("ALTER TABLE orders RENAME TO orders_away") |
    And credo-finds-table-locks-in-shared-tests: the check with "isolated_tags: [:own_schema]" reports nothing

  Scenario: An isolated tag covers its own test or describe block only
    Given credo-finds-table-locks-in-shared-tests: the test file:
      """
      defmodule Shop.OrderTest do
        use Shop.DataCase, async: true

        @tag own_schema: true
        test "tagged" do
          Shop.Repo.query!("ALTER TABLE orders RENAME TO tagged")
        end

        test "next" do
          Shop.Repo.query!("ALTER TABLE orders RENAME TO next")
        end

        describe "tagged block" do
          @describetag :own_schema

          test "inside" do
            Shop.Repo.query!("ALTER TABLE orders RENAME TO inside")
          end
        end

        describe "other block" do
          test "outside" do
            Shop.Repo.query!("ALTER TABLE orders RENAME TO outside")
          end
        end
      end
      """
    Then credo-finds-table-locks-in-shared-tests: the check with "isolated_tags: [:own_schema]" reports these lines and no other:
      | Shop.Repo.query!("ALTER TABLE orders RENAME TO next")    |
      | Shop.Repo.query!("ALTER TABLE orders RENAME TO outside") |

  Scenario: A statement inside a wrapper call is not reported
    Given credo-finds-table-locks-in-shared-tests: the test file:
      """
      defmodule Shop.OrderTest do
        use Shop.DataCase, async: true

        import Shop.DataCase

        test "orders are away" do
          Shop.DataCase.undo_after(fn ->
            Shop.Repo.query!("ALTER TABLE orders RENAME TO remote")
          end)

          undo_after(fn ->
            Shop.Repo.query!("ALTER TABLE orders RENAME TO local")
          end)

          Shop.Repo.query!("ALTER TABLE orders RENAME TO after_it")
        end
      end
      """
    Then credo-finds-table-locks-in-shared-tests: the check with "wrappers: [:undo_after]" reports these lines and no other:
      | Shop.Repo.query!("ALTER TABLE orders RENAME TO after_it") |
    And credo-finds-table-locks-in-shared-tests: the check without parameters reports these lines and no other:
      | Shop.Repo.query!("ALTER TABLE orders RENAME TO remote")   |
      | Shop.Repo.query!("ALTER TABLE orders RENAME TO local")    |
      | Shop.Repo.query!("ALTER TABLE orders RENAME TO after_it") |

  Scenario: A function passed to a probe call is not reported
    Given credo-finds-table-locks-in-shared-tests: the test file:
      """
      defmodule Shop.OrderTest do
        use Shop.DataCase, async: true

        test "orders are away" do
          assert Shop.Probe.run!(__MODULE__, :probed) == :ok
        end

        def probed, do: Shop.Repo.query!("ALTER TABLE orders RENAME TO orders_away")
        def other, do: Shop.Repo.query!("ALTER TABLE orders RENAME TO orders_away")
      end
      """
    Then credo-finds-table-locks-in-shared-tests: the check with 'probe_calls: ["Shop.Probe.run!"]' reports these lines and no other:
      | def other, do: Shop.Repo.query!("ALTER TABLE orders RENAME TO orders_away") |
    And credo-finds-table-locks-in-shared-tests: the check without parameters reports these lines and no other:
      | def probed, do: Shop.Repo.query!("ALTER TABLE orders RENAME TO orders_away") |
      | def other, do: Shop.Repo.query!("ALTER TABLE orders RENAME TO orders_away")  |

  Scenario: The documentation lists the check
    Then credo-finds-table-locks-in-shared-tests: the check has the category "warning" and its documentation contains each of:
      | case_templates |
      | isolated_tags  |
      | wrappers       |
      | probe_calls    |
      | variable       |
      | helper module  |
      | trusted        |
    And credo-finds-table-locks-in-shared-tests: "docs/checks.md" contains "These 36 checks are explicitly enabled"
    And credo-finds-table-locks-in-shared-tests: the row of the check in "docs/checks.md" contains each of:
      | DataCase          |
      | ConnCase          |
      | LiveCase          |
      | FeatureCase       |
      | isolated_tags: [] |
      | wrappers: []      |
      | probe_calls: []   |
    And credo-finds-table-locks-in-shared-tests: ".credo.example.exs" contains "{KogenCredo.Check.Warning.TableLockInAsync, []}"
    And credo-finds-table-locks-in-shared-tests: "docs/configuration.md" contains the whole text of ".credo.example.exs"
    And credo-finds-table-locks-in-shared-tests: "CHANGELOG.md" between "## Unreleased" and "## 0.1.0" contains "TableLockInAsync"
