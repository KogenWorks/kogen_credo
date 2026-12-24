Feature: Assertions on self-written expectations are reported
  This feature runs KogenCredo.Check.Warning.SelfWrittenExpectation on source text through Credo's own check runner.

  Background:
    Given credo-finds-self-written-expectations: the package is compiled

  Scenario: First reported example gives two findings on its assert lines
    Given credo-finds-self-written-expectations: the file "test/shop_test.exs":
      """
      defmodule Shop.AsksTest do
        use ExUnit.Case, async: true

        @wanted ~S'{"flows":2,"asks_again":true}'

        test "asks" do
          exp = Jason.decode!(@wanted)
          assert exp["asks_again"]
          assert exp["flows"] == 2
        end
      end
      """
    Then credo-finds-self-written-expectations: the check reports these lines and no other:
      | assert exp["asks_again"] |
      | assert exp["flows"] == 2 |
    And credo-finds-self-written-expectations: every finding message contains each of:
      | what the test wrote |
      | code under test     |
      | delete              |

  Scenario: Second reported example, System.get_env helper branch and assert in def
    Given credo-finds-self-written-expectations: the file "test/shop_test.exs":
      """
      defmodule Shop.KeptTest do
        use ExUnit.Case, async: true

        @all %{"kept" => ~S'{"kept":true}'}

        defp wanted(id), do: Jason.decode!(Map.fetch!(@all, id))

        test "kept" do
          exp = wanted("kept")
          assert Shop.status() == 200 and exp["kept"]
        end
      end
      """
    Then credo-finds-self-written-expectations: the check reports these lines and no other:
      | assert Shop.status() == 200 and exp["kept"] |
    Given credo-finds-self-written-expectations: the file "test/shop_test.exs":
      """
      defmodule Shop.EnvAndDefTest do
        use ExUnit.Case, async: true

        @all %{"kept" => ~S'{"kept":true}'}

        defp wanted(id) do
          override = System.get_env("WANTED_JSON")
          text = if override, do: override, else: Map.fetch!(@all, id)
          Jason.decode!(text)
        end

        def assert_kept do
          exp = wanted("kept")
          assert Shop.status() == 200 and exp["kept"]
        end

        test "kept" do
          assert_kept()
        end
      end
      """
    Then credo-finds-self-written-expectations: the check reports these lines and no other:
      | assert Shop.status() == 200 and exp["kept"] |

  Scenario: Both not-reported examples give no finding
    Given credo-finds-self-written-expectations: the file "test/shop_test.exs":
      """
      defmodule Shop.NotReportedTest do
        use ExUnit.Case, async: true

        @wanted ~S'{"flows":2,"asks_again":true}'

        test "counts" do
          exp = Jason.decode!(@wanted)
          assert Shop.flows() == exp["flows"]
        end

        test "answers" do
          body = Jason.decode!(Shop.get("/flows").body)
          assert body["flows"] == 2
        end
      end
      """
    Then credo-finds-self-written-expectations: the check reports nothing

  Scenario: Helper decoding a received response or choosing between response and attribute gives no finding
    Given credo-finds-self-written-expectations: the file "test/shop_test.exs":
      """
      defmodule Shop.ResponseHelperTest do
        use ExUnit.Case, async: true

        @wanted ~S'{"flows":2}'

        defp decode_response(resp), do: Jason.decode!(resp)

        defp decode_or_default(resp) do
          text = if resp, do: resp, else: @wanted
          Jason.decode!(text)
        end

        test "received response" do
          body = decode_response(Shop.get("/flows").body)
          assert body["flows"] == 2
        end

        test "response or attribute" do
          body = decode_or_default(Shop.get("/flows").body)
          assert body["flows"] == 2
        end
      end
      """
    Then credo-finds-self-written-expectations: the check reports nothing

  Scenario: Literal assertions, rebound variables, matches and other self-written forms
    Then credo-finds-self-written-expectations: a test that runs the code gives this many findings:
      | code                                                                                                                     | findings |
      | assert 1 == 1                                                                                                            | 0        |
      | exp = Jason.decode!(@wanted); exp = Shop.get("/flows"); assert exp["flows"] == 2                                         | 0        |
      | exp = JSON.decode!(@wanted); assert exp["flows"] == 2                                                                    | 1        |
      | exp = Jason.decode!(@wanted); refute exp["asks_again"]                                                                   | 1        |
      | exp = Jason.decode!(@wanted); assert Shop.status() == 200 && Map.get(exp, "asks_again")                                  | 1        |
      | exp = Map.merge(Jason.decode!(@wanted), %{"extra" => 1}); assert exp["extra"] == 1                                       | 1        |
      | text = case System.get_env("WANTED") do nil -> @wanted; v -> v end; exp = Jason.decode!(text); assert exp["flows"] == 2  | 1        |
      | text = cond do System.get_env("WANTED") -> System.get_env("WANTED"); true -> @wanted end; exp = Jason.decode!(text); assert exp["flows"] == 2 | 1 |
      | exp = Jason.decode!(@wanted); assert %{"flows" => 2} = exp                                                               | 0        |
      | exp = Jason.decode!(@wanted); assert length(Map.keys(exp)) == 2                                                          | 0        |
      | exp = Jason.decode!(@wanted); assert resp.flows == exp["flows"]                                                          | 0        |

  Scenario: Only files ending in _test.exs are read
    Given credo-finds-self-written-expectations: the file "test/support/helper.ex":
      """
      defmodule Shop.Helper do
        @wanted ~S'{"flows":2}'

        def check do
          exp = Jason.decode!(@wanted)
          assert exp["flows"] == 2
        end
      end
      """
    Then credo-finds-self-written-expectations: the check reports nothing

  Scenario: The documentation lists the check
    Then credo-finds-self-written-expectations: the check has the category "warning" and non-empty documentation
    And credo-finds-self-written-expectations: "docs/checks.md" contains "These 41 checks are explicitly enabled"
    And credo-finds-self-written-expectations: the row of the check in "docs/checks.md" contains each of:
      | low |
      | []  |
    And credo-finds-self-written-expectations: ".credo.example.exs" contains "{KogenCredo.Check.Warning.SelfWrittenExpectation, []}"
    And credo-finds-self-written-expectations: "docs/configuration.md" contains the whole text of ".credo.example.exs"
    And credo-finds-self-written-expectations: "CHANGELOG.md" between "## Unreleased" and "## 0.1.0" contains "SelfWrittenExpectation"
