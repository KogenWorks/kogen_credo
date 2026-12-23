Feature: A test group that only one module names is reported
  This feature runs KogenCredo.Check.Warning.SingletonTestGroup on source files through Credo's own check runner.

  Background:
    Given credo-finds-groups-of-one-module: the package is compiled

  Scenario: A group that one module names is reported on its use line
    Given credo-finds-groups-of-one-module: the file "test/shop/billing_test.exs":
      """
      defmodule Shop.BillingTest do
        use ExUnit.Case, async: true, group: :billing
      end
      """
    And credo-finds-groups-of-one-module: the file "test/shop/mailer_test.exs":
      """
      defmodule Shop.MailerTest do
        @group :mailer
        use Shop.DataCase,
          async: true,
          group: @group
      end
      """
    And credo-finds-groups-of-one-module: the file "test/shop/self_test.exs":
      """
      defmodule Shop.SelfTest do
        use ExUnit.Case, async: true, group: __MODULE__
      end
      """
    And credo-finds-groups-of-one-module: the file "test/shop/plain_test.exs":
      """
      defmodule Shop.PlainTest do
        use ExUnit.Case, async: true
      end
      """
    Then credo-finds-groups-of-one-module: the check without parameters reports these lines and no other:
      | file                       | line                                            |
      | test/shop/billing_test.exs | use ExUnit.Case, async: true, group: :billing   |
      | test/shop/mailer_test.exs  | use Shop.DataCase,                              |
      | test/shop/self_test.exs    | use ExUnit.Case, async: true, group: __MODULE__ |
    And credo-finds-groups-of-one-module: the message of the finding in "test/shop/billing_test.exs" contains each of:
      | :billing        |
      | no other        |
      | orders nothing  |
      | delete          |
      | group:          |
      | another check   |
      | shared state    |
      | first           |
    And credo-finds-groups-of-one-module: the message of the finding in "test/shop/mailer_test.exs" contains each of:
      | :mailer |
    And credo-finds-groups-of-one-module: the message of the finding in "test/shop/self_test.exs" contains each of:
      | Shop.SelfTest |
    And credo-finds-groups-of-one-module: the check runs on all files and has the category "warning"

  Scenario: A group that a second module names is not reported
    Then credo-finds-groups-of-one-module: a first and a second test module give findings on these modules:
      | first                                                                    | second                                                     | findings     |
      | use ExUnit.Case, async: true, group: :ledger                             | use ExUnit.Case, async: true, group: :ledger               | none         |
      | @group :ledger\nuse ExUnit.Case, async: true, group: @group              | use ExUnit.Case, async: true, group: :ledger               | none         |
      | use ExUnit.Case, async: true, group: :ledger                             | use Shop.DataCase, async: true, group: :ledger             | none         |
      | use ExUnit.Case, async: true, group: __MODULE__                          | use ExUnit.Case, async: true, group: Shop.FirstTest        | none         |
      | alias Shop.Locks.Ledger\nuse ExUnit.Case, async: true, group: Ledger     | use ExUnit.Case, async: true, group: Shop.Locks.Ledger     | none         |
      | use ExUnit.Case, async: true, group: :billing                            | use ExUnit.Case, async: true, group: :mailer               | first second |

  Scenario: The async and parameterize options decide which lines are read and reported
    Then credo-finds-groups-of-one-module: a first and a second test module give findings on these modules:
      | first                                                                                 | second                                                             | findings |
      | use ExUnit.Case, async: true, group: :billing                                         | use ExUnit.Case, group: :billing                                   | first    |
      | use ExUnit.Case, async: true, group: :billing                                         | use ExUnit.Case, async: false, group: :billing                     | first    |
      | use ExUnit.Case, group: :billing                                                      |                                                                    | none     |
      | use ExUnit.Case, async: false, group: :billing                                        |                                                                    | none     |
      | @async true\nuse ExUnit.Case, async: @async, group: :billing                          |                                                                    | none     |
      | use ExUnit.Case, async: true, group: :billing                                         | use ExUnit.Case, async: System.schedulers() > 1, group: :billing   | none     |
      | use ExUnit.Case, async: true, group: nil                                              |                                                                    | none     |
      | use ExUnit.Case, async: true, group: :rates, parameterize: [%{n: 1}, %{n: 2}]         |                                                                    | none     |
      | use ExUnit.Case, async: true, group: :rates, parameterize: [%{n: 1}, %{n: 2}]         | use ExUnit.Case, async: true, group: :rates                        | none     |

  Scenario: A group that is no literal atom is reported and stops the one-module findings
    Given credo-finds-groups-of-one-module: the file "test/shop/billing_test.exs":
      """
      defmodule Shop.BillingTest do
        use ExUnit.Case, async: true, group: :billing
      end
      """
    And credo-finds-groups-of-one-module: the file "test/shop/dynamic_test.exs":
      """
      defmodule Shop.DynamicTest do
        use ExUnit.Case, async: true, group: String.to_atom("x")
      end
      """
    Then credo-finds-groups-of-one-module: the check without parameters reports these lines and no other:
      | file                       | line                                                     |
      | test/shop/dynamic_test.exs | use ExUnit.Case, async: true, group: String.to_atom("x") |
    And credo-finds-groups-of-one-module: the message of the finding in "test/shop/dynamic_test.exs" contains each of:
      | literal atom |
    And credo-finds-groups-of-one-module: a first and a second test module give findings on these modules:
      | first                                                        | second                                                                                  | findings     |
      | use ExUnit.Case, async: true, group: :billing                | name = :billing\nuse ExUnit.Case, async: true, group: name                              | second       |
      | use ExUnit.Case, async: true, group: :billing                | use ExUnit.Case, async: true, group: :"billing_#{System.schedulers()}"                  | second       |
      | use ExUnit.Case, async: true, group: :billing                | use ExUnit.Case, async: true, group: "billing"                                          | second       |
      | use ExUnit.Case, async: true, group: :billing                | @group System.get_env("GROUP")\nuse ExUnit.Case, async: true, group: @group             | second       |
      | use ExUnit.Case, async: true, group: :billing                | @async true\nuse ExUnit.Case, async: @async, group: String.to_atom("x")                 | second       |
      | use ExUnit.Case, async: true, group: :billing                | use ExUnit.Case, async: true, group: String.to_atom("x"), parameterize: [%{n: 1}]       | second       |
      | use ExUnit.Case, async: true, group: :billing                | use ExUnit.Case, async: false, group: String.to_atom("x")                               | first        |
      | use ExUnit.Case, async: true, group: String.to_atom("a")     | use ExUnit.Case, async: true, group: String.to_atom("b")                                | first second |

  Scenario: Modules are counted, not files or generated names
    Given credo-finds-groups-of-one-module: the file "test/shop/many_test.exs":
      """
      defmodule Shop.FirstLedgerTest do
        use ExUnit.Case, async: true, group: :ledger
      end

      defmodule Shop.SecondLedgerTest do
        use ExUnit.Case, async: true, group: :ledger
      end

      for name <- [:north, :south] do
        defmodule Module.concat(Shop, name) do
          use ExUnit.Case, async: true, group: :regions
        end
      end
      """
    Then credo-finds-groups-of-one-module: the check without parameters reports these lines and no other:
      | file                    | line                                          |
      | test/shop/many_test.exs | use ExUnit.Case, async: true, group: :regions |

  Scenario: A file outside included_files neither reports nor counts
    Given credo-finds-groups-of-one-module: the file "test/shop/billing_test.exs":
      """
      defmodule Shop.BillingTest do
        use ExUnit.Case, async: true, group: :billing
      end
      """
    And credo-finds-groups-of-one-module: the file "test/support/billing_case.ex":
      """
      defmodule Shop.BillingSupport do
        use Shop.DataCase, async: true, group: :billing
      end
      """
    And credo-finds-groups-of-one-module: the file "test/support/rates_case.ex":
      """
      defmodule Shop.RatesSupport do
        use Shop.DataCase, async: true, group: :rates
      end
      """
    And credo-finds-groups-of-one-module: the file "test/other/dynamic.ex":
      """
      defmodule Shop.Dynamic do
        use Shop.DataCase, async: true, group: String.to_atom("x")
      end
      """
    Then credo-finds-groups-of-one-module: the check without parameters reports these lines and no other:
      | file                       | line                                          |
      | test/shop/billing_test.exs | use ExUnit.Case, async: true, group: :billing |
    And credo-finds-groups-of-one-module: the check with 'included_files: ["test/support/**/*.ex"]' reports these lines and no other:
      | file                         | line                                            |
      | test/support/billing_case.ex | use Shop.DataCase, async: true, group: :billing |
      | test/support/rates_case.ex   | use Shop.DataCase, async: true, group: :rates   |

  Scenario: A Credo run of a project that enables the check reports the group
    Given credo-finds-groups-of-one-module: the file "test/shop/billing_test.exs":
      """
      defmodule Shop.BillingTest do
        use ExUnit.Case, async: true, group: :billing
      end
      """
    And credo-finds-groups-of-one-module: the file "test/shop/ledger_test.exs":
      """
      defmodule Shop.LedgerTest do
        use ExUnit.Case, async: true, group: :ledger
      end
      """
    And credo-finds-groups-of-one-module: the file "test/shop/journal_test.exs":
      """
      defmodule Shop.JournalTest do
        use ExUnit.Case, async: true, group: :ledger
      end
      """
    When credo-finds-groups-of-one-module: Credo runs on a project of these files with only the check enabled
    Then credo-finds-groups-of-one-module: Credo reports these lines and no other:
      | file                       | line                                          |
      | test/shop/billing_test.exs | use ExUnit.Case, async: true, group: :billing |

  Scenario: The documentation lists the check
    Then credo-finds-groups-of-one-module: the documentation of the check contains each of:
      | included_files                  |
      | GlobalStateInAsync              |
      | group of its own                |
      | unique to the test              |
      | every module that touches       |
      | probe_calls                     |
      | VM of its own                   |
      | part of the test folder         |
      | loop                            |
    And credo-finds-groups-of-one-module: "docs/checks.md" contains "These 37 checks are explicitly enabled"
    And credo-finds-groups-of-one-module: the row of the check in "docs/checks.md" contains each of:
      | group:                                  |
      | included_files: ["test/**/*_test.exs"]  |
    And credo-finds-groups-of-one-module: ".credo.example.exs" contains "{KogenCredo.Check.Warning.SingletonTestGroup, []}"
    And credo-finds-groups-of-one-module: "docs/configuration.md" contains the whole text of ".credo.example.exs"
    And credo-finds-groups-of-one-module: "CHANGELOG.md" between "## Unreleased" and "## 0.1.0" contains "SingletonTestGroup"
