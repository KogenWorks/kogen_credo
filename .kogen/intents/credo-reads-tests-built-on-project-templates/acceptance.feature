Feature: Test-state checks read tests built on project templates
  This feature runs the four checks that use KogenCredo.TestModuleInfo on source text through Credo's own check runner.
  In a table, each row is one test module: its use line, the statement in its test and the case_templates parameter, empty when the parameter is not given.

  Background:
    Given credo-reads-tests-built-on-project-templates: the checks are compiled

  Scenario: An undeclared template with a literal async option is read
    Then credo-reads-tests-built-on-project-templates: GlobalStateInAsync gives this many findings on a test module in "test/shop_test.exs":
      | use line                                     | statement                                | case_templates | findings |
      | use Shop.DataCase, async: true               | Application.put_env(:shop, :mode, :test) |                | 1        |
      | use Shop.DataCase, async: true, group: :mode | Application.put_env(:shop, :mode, :test) |                | 0        |
      | use Shop.DataCase, async: false              | Application.put_env(:shop, :mode, :test) |                | 0        |
      | use Shop.Fixtures, async: true               | Application.put_env(:shop, :mode, :test) |                | 0        |
      | use Shop.DataCase.Fixtures, async: true      | Application.put_env(:shop, :mode, :test) |                | 0        |
    And credo-reads-tests-built-on-project-templates: SerialReason gives this many findings on a test module in "test/shop_test.exs":
      | use line                        | statement   | case_templates | findings |
      | use Shop.DataCase, async: false | assert true |                | 1        |
      | use Shop.DataCase, async: true  | assert true |                | 0        |
      | use Shop.DataCase               | assert true |                | 0        |
      | use Shop.DataCase, async: @mode | assert true |                | 0        |
      | use Shop.Fixtures, async: false | assert true |                | 0        |
    And credo-reads-tests-built-on-project-templates: NoGlobalTeardown gives this many findings on a test module in "test/shop_test.exs":
      | use line                        | statement               | case_templates | findings |
      | use Shop.DataCase, async: false | Application.stop(:shop) |                | 1        |
      | use Shop.DataCase               | Application.stop(:shop) |                | 0        |
      | use Shop.Fixtures, async: false | Application.stop(:shop) |                | 0        |
    And credo-reads-tests-built-on-project-templates: SharedResourceGroup reports these modules when ShopTest and CartTest both have the use line and set the OS variable SHOP_HOME:
      | use line                                     | reported           |
      | use Shop.ConnCase, async: true               | CartTest, ShopTest |
      | use Shop.ConnCase, async: true, group: :home |                    |
      | use Shop.ConnCase                            |                    |

  Scenario: A declared template follows its declaration
    Then credo-reads-tests-built-on-project-templates: GlobalStateInAsync gives this many findings on a test module in "test/shop_test.exs":
      | use line                        | statement                                | case_templates              | findings |
      | use Shop.DataCase, async: true  | Application.put_env(:shop, :mode, :test) | "Shop.ConnCase" => :ignore  | 1        |
      | use Shop.DataCase, async: true  | Application.put_env(:shop, :mode, :test) | "Shop.DataCase" => :ignore  | 0        |
      | use Shop.DataCase, async: true  | Application.put_env(:shop, :mode, :test) | "Shop.DataCase" => :serial  | 0        |
      | use Shop.DataCase, async: false | Application.put_env(:shop, :mode, :test) | "Shop.DataCase" => :async   | 1        |
      | use Shop.DataCase, async: true  | Application.put_env(:shop, :mode, :test) | "Shop.DataCase" => :inherit | 1        |
    And credo-reads-tests-built-on-project-templates: SerialReason gives this many findings on a test module in "test/shop_test.exs":
      | use line                        | statement   | case_templates              | findings |
      | use Shop.DataCase, async: true  | assert true | "Shop.DataCase" => :serial  | 1        |
      | use Shop.DataCase, async: false | assert true | "Shop.DataCase" => :ignore  | 0        |
      | use Shop.DataCase, async: false | assert true | "Shop.DataCase" => :async   | 0        |
      | use Shop.DataCase               | assert true | "Shop.DataCase" => :inherit | 1        |

  Scenario: GlobalStateInAsync does not read a function passed to a probe call
    The function boot/0 is passed as :boot to Shop.Probe.run!, start/0 to a call that is no probe call, and reset/0 to no call.

    Given credo-reads-tests-built-on-project-templates: the file "test/shop_test.exs":
      """
      defmodule ShopTest do
        use ExUnit.Case, async: true

        test "the shop starts" do
          assert Shop.Probe.run!(__MODULE__, :boot) == :ok
          assert Shop.Runner.run!(__MODULE__, :start) == :ok
        end

        def boot, do: System.put_env("SHOP_HOME", "one")
        def start, do: System.put_env("SHOP_HOME", "two")
        def reset, do: System.put_env("SHOP_HOME", "three")
      end
      """
    Then credo-reads-tests-built-on-project-templates: GlobalStateInAsync with probe_calls: ["Shop.Probe.run!"] gives one finding in each of these functions and no other:
      | start |
      | reset |
    And credo-reads-tests-built-on-project-templates: GlobalStateInAsync without probe_calls gives one finding in each of these functions and no other:
      | boot  |
      | start |
      | reset |

  Scenario: SharedResourceGroup does not read a function passed to a probe call
    Given credo-reads-tests-built-on-project-templates: the file "test/shop_test.exs":
      """
      defmodule ShopTest do
        use ExUnit.Case, async: true

        test "the shop starts" do
          assert Shop.Probe.run!(:boot) == :ok
        end

        def boot, do: System.put_env("SHOP_HOME", "one")
      end
      """
    And credo-reads-tests-built-on-project-templates: the file "test/cart_test.exs":
      """
      defmodule CartTest do
        use ExUnit.Case, async: true

        test "the cart has a home" do
          System.put_env("SHOP_HOME", "two")
        end
      end
      """
    Then credo-reads-tests-built-on-project-templates: SharedResourceGroup without probe_calls reports the files "test/cart_test.exs, test/shop_test.exs"
    And credo-reads-tests-built-on-project-templates: SharedResourceGroup with probe_calls: ["Shop.Probe.run!"] reports no file

  Scenario: The documentation says the new rule
    Then credo-reads-tests-built-on-project-templates: the module documentation of each of these contains ":ignore":
      | KogenCredo.TestModuleInfo                    |
      | KogenCredo.Check.Warning.GlobalStateInAsync  |
      | KogenCredo.Check.Warning.SharedResourceGroup |
    And credo-reads-tests-built-on-project-templates: each of these files contains ":ignore":
      | README.md             |
      | docs/checks.md        |
      | .credo.example.exs    |
      | docs/configuration.md |
    And credo-reads-tests-built-on-project-templates: "docs/configuration.md" contains the whole text of ".credo.example.exs"
    And credo-reads-tests-built-on-project-templates: the row of each of these checks in "docs/checks.md" contains "probe_calls: []":
      | KogenCredo.Check.Warning.GlobalStateInAsync  |
      | KogenCredo.Check.Warning.SharedResourceGroup |
    And credo-reads-tests-built-on-project-templates: "CHANGELOG.md" above the heading "## 0.1.0 (2026-10-28)" contains each of:
      | case_templates |
      | :ignore        |
      | probe_calls    |
