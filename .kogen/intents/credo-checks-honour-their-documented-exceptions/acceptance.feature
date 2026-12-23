Feature: Credo checks honour their documented exceptions and tests catch regressions
  This feature exercises the five check fixes through Credo's own check runner, verifies the three repaired tests against broken checks in a temporary copy of the repository, and checks the updated documentation.

  Background:
    Given credo-checks-honour-their-documented-exceptions: the checks are compiled

  Scenario: Nested test modules named with __MODULE__ or unquote(name)
    Then credo-checks-honour-their-documented-exceptions: SerialReason reports these modules for each test file:
      | nested head                    | nested body                   | reported                  |
      | defmodule __MODULE__.Helper    |                               | ShopTest                  |
      | defmodule unquote(name).Helper |                               | ShopTest                  |
      | defmodule __MODULE__.Helper    | use ExUnit.Case, async: false | ShopTest, ShopTest.Helper |

  Scenario: SerialReason allowed_modules accepts modules and strings
    Then credo-checks-honour-their-documented-exceptions: SerialReason on "test/shop_cart_test.exs" gives this many findings for allowed_modules:
      | kind   | entry         | findings |
      | module | Shop.CartTest | 0        |
      | string | Shop.CartTest | 0        |

  Scenario: UnescapedLikeInput checks only the pattern of String.replace
    Then credo-checks-honour-their-documented-exceptions: UnescapedLikeInput gives this many findings for each String.replace call in ilike:
      | pattern     | replacement | findings |
      | ~r/([%_])/  | "\\\\1"     | 0        |
      | ["%", "_"]  | ""          | 0        |
      | ~r/[a-z]/   | "x"         | 1        |
      | ~r/[^a-z%]/ | ""          | 1        |
      | "*"         | "%"         | 1        |

  Scenario: GlobalNameInventory reports via terms made only of literals
    Then credo-checks-honour-their-documented-exceptions: GlobalNameInventory gives this result for each GenServer.start_link registration:
      | name option                                   | findings | must contain             | must not contain      |
      | {:via, Registry, {Shop.Registry, "worker"}}   | 1        | Shop.Registry, "worker"  | process name Registry |
      | {:via, Registry, {Shop.Registry, id}}         | 0        |                          |                       |
      | :worker                                       | 1        | :worker                  |                       |

  Scenario: DomainReach reports grouped alias members without their prefix
    Then credo-checks-honour-their-documented-exceptions: DomainReach on "lib/shop/accounts/user.ex" reports these modules for "alias Shop.Billing.{Invoice, Payment}":
      | shared                                      | reported                                   |
      |                                             | Shop.Billing.Invoice, Shop.Billing.Payment |
      | Shop.Billing.Invoice, Shop.Billing.Payment  |                                            |

  Scenario: The three repaired tests pass and fail when their checks are broken
    Then credo-checks-honour-their-documented-exceptions: in a temporary copy of the repository each repaired test passes and fails when its check is broken:
      | file                                                         | test                                                                        | break                       |
      | test/kogen_credo/check/core_review/structure_review_test.exs | same-named helpers of different modules in one file are not merged          | duplicate_helper_joins      |
      | test/kogen_credo/check/core_review/structure_review_test.exs | multi-alias members and struct references are reported at their lines       | domain_reach_line_one       |
      | test/kogen_credo/check/warning/forbidden_call_test.exs       | Process.sleep(:infinity) with other arity shapes is not special-cased away  | preset_skips_sleep_infinity |

  Scenario: The documentation describes the updated rules
    Then credo-checks-honour-their-documented-exceptions: the module documentation of these checks describes the updated rules:
      | module                                            | must match           |
      | KogenCredo.Check.Warning.SerialReason             | string               |
      | KogenCredo.Check.Warning.UnescapedLikeInput       | negated\|\[\^        |
      | KogenCredo.Check.Warning.GlobalNameInventory      | registry             |
      | KogenCredo.Check.Warning.DomainReach              | prefix               |
    And credo-checks-honour-their-documented-exceptions: the "Module names" section of "README.md" contains "allowed_modules"
