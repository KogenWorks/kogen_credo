Feature: Test reads of undeclared repository files are reported
  This feature runs KogenCredo.Check.Warning.UndeclaredTestInput on source text through Credo's own check runner; the files named in that text are not opened.

  Background:
    Given credo-finds-undeclared-test-inputs: the package is compiled

  Scenario: A read of an undeclared repository file is reported
    Given credo-finds-undeclared-test-inputs: the file "test/shop_test.exs":
      """
      defmodule Shop.ToolsTest do
        use ExUnit.Case, async: true

        test "lists tools" do
          assert File.read!("priv/tools.json") =~ "add"
        end
      end
      """
    Then credo-finds-undeclared-test-inputs: the check without parameters reports these lines and no other:
      | assert File.read!("priv/tools.json") =~ "add" |
    And credo-finds-undeclared-test-inputs: the message of the only finding with "" contains each of:
      | @external_resource "priv/tools.json" |

  Scenario: A path built on __DIR__ is reported when its folder is an input path
    Given credo-finds-undeclared-test-inputs: the file "test/shop_test.exs":
      """
      defmodule Shop.PluginTest do
        use ExUnit.Case, async: true

        @plugin Path.expand("../plugins/shop/plugin.json", __DIR__)
        setup do: %{plugin: File.read!(@plugin)}
      end
      """
    Then credo-finds-undeclared-test-inputs: the check with 'input_paths: ["plugins"]' reports these lines and no other:
      | setup do: %{plugin: File.read!(@plugin)} |
    And credo-finds-undeclared-test-inputs: the message of the only finding with 'input_paths: ["plugins"]' contains each of:
      | @external_resource "plugins/shop/plugin.json" |
    And credo-finds-undeclared-test-inputs: the check without parameters reports nothing

  Scenario: A declared file and a path with an unknown part are not reported
    Given credo-finds-undeclared-test-inputs: the file "test/shop_test.exs":
      """
      defmodule Shop.ToolsTest do
        use ExUnit.Case, async: true

        @external_resource "priv/tools.json"
        @tools Path.expand("../priv/tools.json", __DIR__)
        setup do: %{tools: File.read!(@tools)}

        test "writes", %{dir: dir} do
          assert File.read!(Path.join(dir, "priv/tools.json")) == "x"
        end
      end
      """
    Then credo-finds-undeclared-test-inputs: the check without parameters reports nothing

  Scenario: Only a declaration of the same file counts, however it is written
    Then credo-finds-undeclared-test-inputs: a module with the declaration whose test reads "priv/tools.json" gives this many findings:
      | declaration                                                     | findings |
      | @external_resource "priv/tools.json"                            | 0        |
      | @external_resource "./priv/tools.json"                          | 0        |
      | @external_resource Path.expand("../priv/tools.json", __DIR__)   | 0        |
      | @external_resource Path.join(__DIR__, "../priv/tools.json")     | 0        |
      | @external_resource "priv/other.json"                            | 1        |
      | @external_resource "priv"                                       | 1        |

  Scenario: A declaration does not cover a second module of the same file
    Given credo-finds-undeclared-test-inputs: the file "test/shop_test.exs":
      """
      defmodule Shop.ToolsTest do
        use ExUnit.Case, async: true

        @external_resource "priv/tools.json"

        test "first" do
          assert File.read!("priv/tools.json") == "first"
        end
      end

      defmodule Shop.MoreToolsTest do
        use ExUnit.Case, async: true

        test "second" do
          assert File.read!("priv/tools.json") == "second"
        end
      end
      """
    Then credo-finds-undeclared-test-inputs: the check without parameters reports these lines and no other:
      | assert File.read!("priv/tools.json") == "second" |

  Scenario: Every reading call is reported and a write is not
    Then credo-finds-undeclared-test-inputs: a test that runs the code gives this many findings:
      | code                                                   | findings |
      | File.read("priv/tools.json")                           | 1        |
      | File.read!("priv/tools.json")                          | 1        |
      | File.stream!("priv/tools.json")                        | 1        |
      | File.open("priv/tools.json")                           | 1        |
      | File.open!("priv/tools.json", [:read])                 | 1        |
      | File.cp("priv/tools.json", dir)                        | 1        |
      | File.cp!("priv/tools.json", dir)                       | 1        |
      | File.cp_r("priv/fixtures", dir)                        | 1        |
      | File.cp_r!("priv/fixtures", dir)                       | 1        |
      | Code.require_file("config/tool.exs")                   | 1        |
      | Code.eval_file("config/tool.exs")                      | 1        |
      | Code.compile_file("config/tool.exs")                   | 1        |
      | "priv/tools.json" \|> File.read!()                     | 1        |
      | path = "priv/tools.json"; File.read!(path)             | 1        |
      | File.write!("priv/tools.json", "x")                    | 0        |
      | File.open!("priv/tools.json", [:write])                | 0        |
      | File.open("priv/tools.json", [:append])                | 0        |
      | File.stream!("priv/tools.json", [:write])              | 0        |
      | File.stream!("priv/tools.json", [:append])             | 0        |
      | File.cp!(dir, "priv/tools.json")                       | 0        |
      | File.ls!("priv")                                       | 0        |
      | Path.wildcard("priv/*.json")                           | 0        |

  Scenario: Only a known path under an input path is reported
    Then credo-finds-undeclared-test-inputs: a test that runs the code gives this many findings:
      | code                                                               | findings |
      | File.read!("lib/shop.ex")                                          | 1        |
      | File.read!("docs/tools.md")                                        | 1        |
      | File.read!("scripts/build.sh")                                     | 1        |
      | File.read!("config/tool.exs")                                      | 1        |
      | File.read!("README.md")                                            | 1        |
      | File.read!(Path.join("priv", "tools.json"))                        | 1        |
      | File.read!(Path.join(["priv", "shop", "tools.json"]))              | 1        |
      | File.read!(Path.expand("tools.json", "priv"))                      | 1        |
      | File.read!(Path.join(__DIR__, "../priv/tools.json"))               | 1        |
      | File.read!("mix.exs")                                              | 0        |
      | File.read!("tmp/x.json")                                           | 0        |
      | File.read!("privacy/tools.json")                                   | 0        |
      | File.read!("test/fixtures/priv/tools.json")                        | 0        |
      | File.read!(Path.join(__DIR__, "priv/tools.json"))                  | 0        |
      | File.read!("/priv/tools.json")                                     | 0        |
      | File.read!("priv/#{name}")                                         | 0        |
      | File.read!(name)                                                   | 0        |
      | File.read!(String.trim("priv/tools.json"))                         | 0        |
      | path = "priv/a"; path = String.trim(path); File.read!(path)        | 0        |

  Scenario: An entry of input_paths can be one file
    Given credo-finds-undeclared-test-inputs: the file "test/shop_test.exs":
      """
      defmodule Shop.PackageTest do
        use ExUnit.Case, async: true

        test "reads" do
          File.read!("package.json")
          File.read!("priv/tools.json")
        end
      end
      """
    Then credo-finds-undeclared-test-inputs: the check with 'input_paths: ["package.json"]' reports these lines and no other:
      | File.read!("package.json") |

  Scenario: The second argument of a Code call is the folder the path counts from
    Given credo-finds-undeclared-test-inputs: the file "test/shop_test.exs":
      """
      defmodule Shop.ToolTest do
        use ExUnit.Case, async: true

        Code.require_file("../config/tool.exs", __DIR__)
      end
      """
    Then credo-finds-undeclared-test-inputs: the check without parameters reports these lines and no other:
      | Code.require_file("../config/tool.exs", __DIR__) |
    And credo-finds-undeclared-test-inputs: the message of the only finding with "" contains each of:
      | @external_resource "config/tool.exs" |

  Scenario: __DIR__ is the folder of the test file
    Given credo-finds-undeclared-test-inputs: the file "test/shop/tools_test.exs":
      """
      defmodule Shop.ToolsTest do
        use ExUnit.Case, async: true

        test "reads" do
          File.read!(Path.expand("../../priv/tools.json", __DIR__))
          File.read!(Path.expand("../priv/tools.json", __DIR__))
          Code.compile_file("../../config/tool.exs", __DIR__)
          Code.eval_file("config/tool.exs", __DIR__)
        end
      end
      """
    Then credo-finds-undeclared-test-inputs: the check without parameters reports these lines and no other:
      | File.read!(Path.expand("../../priv/tools.json", __DIR__)) |
      | Code.compile_file("../../config/tool.exs", __DIR__)       |

  Scenario: Only files ending in _test.exs are read
    Given credo-finds-undeclared-test-inputs: the file "test/support/tools.ex":
      """
      defmodule Shop.Tools do
        def read, do: File.read!("priv/tools.json")
      end
      """
    Then credo-finds-undeclared-test-inputs: the check without parameters reports nothing

  Scenario: The documentation lists the check
    Then credo-finds-undeclared-test-inputs: the check has the category "warning" and its documentation contains each of:
      | input_paths         |
      | external_resource   |
      | Application.app_dir |
      | File.ls             |
      | Path.wildcard       |
      | support modules     |
    And credo-finds-undeclared-test-inputs: "docs/checks.md" contains "These 38 checks are explicitly enabled"
    And credo-finds-undeclared-test-inputs: the row of the check in "docs/checks.md" contains each of:
      | input_paths |
      | "lib"       |
      | "priv"      |
      | "docs"      |
      | "scripts"   |
      | "config"    |
      | "README.md" |
    And credo-finds-undeclared-test-inputs: ".credo.example.exs" contains "{KogenCredo.Check.Warning.UndeclaredTestInput, []}"
    And credo-finds-undeclared-test-inputs: "docs/configuration.md" contains the whole text of ".credo.example.exs"
    And credo-finds-undeclared-test-inputs: "CHANGELOG.md" between "## Unreleased" and "## 0.1.0" contains "UndeclaredTestInput"
