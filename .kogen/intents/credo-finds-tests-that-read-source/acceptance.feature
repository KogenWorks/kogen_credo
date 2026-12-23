Feature: Test reads of source and prose files are reported
  This feature runs KogenCredo.Check.Warning.TestReadsSource on source text through Credo's own check runner; the files named in that text are not opened.

  Background:
    Given credo-finds-tests-that-read-source: the package is compiled

  Scenario: A test that asserts on words of a docs file is reported
    Given credo-finds-tests-that-read-source: the file "test/shop_test.exs":
      """
      defmodule Shop.ProtocolTest do
        use ExUnit.Case, async: true

        test "documents the error" do
          assert File.read!("docs/protocol.md") =~ "invalid_input"
        end
      end
      """
    Then credo-finds-tests-that-read-source: the check without parameters reports these lines and no other:
      | assert File.read!("docs/protocol.md") =~ "invalid_input" |
    And credo-finds-tests-that-read-source: the message of the only finding with "" contains each of:
      | product  |
      | one-time |

  Scenario: Migration reads through an attribute or wildcard and literal comparisons are reported
    Given credo-finds-tests-that-read-source: the file "test/shop_test.exs":
      """
      defmodule Shop.MigrationAndGuideTest do
        use ExUnit.Case, async: true

        @file_path Path.expand("../priv/repo/migrations/1_add_note.exs", __DIR__)
        setup do: %{text: File.read!(@file_path)}

        test "keeps the title" do
          assert File.read!("docs/guide.md") == "# Guide\n"
        end

        test "reads migration wildcard" do
          assert File.read!(Path.wildcard("priv/repo/migrations/*_note.exs") |> hd()) =~ "note"
        end
      end
      """
    Then credo-finds-tests-that-read-source: the check without parameters reports these lines and no other:
      | setup do: %{text: File.read!(@file_path)}                                              |
      | assert File.read!("docs/guide.md") == "# Guide\\n"                                     |
      | assert File.read!(Path.wildcard("priv/repo/migrations/*_note.exs") \|> hd()) =~ "note" |

  Scenario: Allowed whole-text comparisons, temporary paths and test fixtures are not reported
    Given credo-finds-tests-that-read-source: the file "test/shop_test.exs":
      """
      defmodule Shop.GuideTest do
        use ExUnit.Case, async: true

        test "serves the guide", %{conn: conn} do
          expected = File.read!("docs/guide.md")
          assert get(conn, "/guide").resp_body == expected
        end

        test "serves the guide directly", %{conn: conn} do
          assert get(conn, "/guide").resp_body == File.read!("docs/guide.md")
        end

        test "writes the report", %{dir: dir} do
          assert File.read!(Path.join(dir, "report.md")) =~ "total"
        end

        test "renders" do
          assert Shop.render(File.read!("test/fixtures/page.md")) == "<h1>A</h1>"
        end
      end
      """
    Then credo-finds-tests-that-read-source: the check without parameters reports nothing

  Scenario: Comparing a read against a module attribute holding text is reported
    Given credo-finds-tests-that-read-source: the file "test/shop_test.exs":
      """
      defmodule Shop.GuideTextTest do
        use ExUnit.Case, async: true

        @expected "# Guide\n"

        test "keeps the guide" do
          assert File.read!("docs/guide.md") == @expected
        end
      end
      """
    Then credo-finds-tests-that-read-source: the check without parameters reports these lines and no other:
      | assert File.read!("docs/guide.md") == @expected |

  Scenario: Read calls, known paths, exclusions and comparison rules
    Then credo-finds-tests-that-read-source: a test that runs the code gives this many findings:
      | code                                                                                                      | findings |
      | File.read("lib/shop/cart.ex")                                                                             | 1        |
      | File.read!("lib/shop/cart.ex")                                                                            | 1        |
      | File.stream!("lib/shop/cart.ex")                                                                          | 1        |
      | "lib/shop/cart.ex" \|> File.read!()                                                                       | 1        |
      | path = "lib/shop/cart.ex"; File.read!(path)                                                               | 1        |
      | File.read!(Path.join("lib", "shop/cart.ex"))                                                              | 1        |
      | File.read!(List.first(Path.wildcard("priv/repo/migrations/*_note.exs")))                                  | 1        |
      | File.read!("README.md")                                                                                   | 1        |
      | File.read!("docs/cases.json")                                                                             | 0        |
      | File.read!("priv/templates/a.md")                                                                         | 0        |
      | File.read!("test/fixtures/page.md")                                                                       | 0        |
      | File.read!("docs/#{name}")                                                                                | 0        |
      | File.read!(name)                                                                                          | 0        |
      | path = "lib/shop/cart.ex"; path = String.trim(path); File.read!(path)                                     | 0        |
      | assert File.read!("docs/guide.md") === get(conn, "/guide").resp_body                                      | 0        |
      | assert File.read!("docs/guide.md") != get(conn, "/other").resp_body                                       | 0        |
      | assert File.read!("docs/guide.md") !== get(conn, "/other").resp_body                                      | 0        |
      | expected = File.read!("docs/guide.md"); assert expected == "# Guide\\n"                                   | 1        |
      | expected = File.read!("docs/guide.md"); assert get(conn, "/guide").resp_body == expected; assert expected =~ "Guide" | 1        |

  Scenario: Custom source_paths replaces the default folders
    Given credo-finds-tests-that-read-source: the file "test/shop_test.exs":
      """
      defmodule Shop.CartTest do
        use ExUnit.Case, async: true

        test "reads" do
          assert File.read!("app/cart.py") =~ "total"
          assert File.read!("lib/shop/cart.ex") =~ "total"
        end
      end
      """
    Then credo-finds-tests-that-read-source: the check with 'source_paths: ["app"]' reports these lines and no other:
      | assert File.read!("app/cart.py") =~ "total" |
    And credo-finds-tests-that-read-source: the check without parameters reports these lines and no other:
      | assert File.read!("lib/shop/cart.ex") =~ "total" |

  Scenario: Only files ending in _test.exs are read
    Given credo-finds-tests-that-read-source: the file "test/support/reader.ex":
      """
      defmodule Shop.Reader do
        def read, do: File.read!("lib/shop/cart.ex")
      end
      """
    Then credo-finds-tests-that-read-source: the check without parameters reports nothing

  Scenario: The documentation lists the check
    Then credo-finds-tests-that-read-source: the check has the category "warning" and its documentation contains each of:
      | source_paths    |
      | support modules |
    And credo-finds-tests-that-read-source: "docs/checks.md" contains "These 39 checks are explicitly enabled"
    And credo-finds-tests-that-read-source: the row of the check in "docs/checks.md" contains each of:
      | source_paths           |
      | "lib"                  |
      | "docs"                 |
      | "priv/repo/migrations" |
    And credo-finds-tests-that-read-source: ".credo.example.exs" contains "{KogenCredo.Check.Warning.TestReadsSource, []}"
    And credo-finds-tests-that-read-source: "docs/configuration.md" contains the whole text of ".credo.example.exs"
    And credo-finds-tests-that-read-source: "CHANGELOG.md" between "## Unreleased" and "## 0.1.0" contains "TestReadsSource"
