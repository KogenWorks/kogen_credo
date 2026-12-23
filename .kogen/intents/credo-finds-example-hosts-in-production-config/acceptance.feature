Feature: RuntimeEnvDevDefault reports example hosts in production configuration
  This feature runs KogenCredo.Check.Warning.RuntimeEnvDevDefault on configuration source text through Credo's own check runner.

  Background:
    Given credo-finds-example-hosts-in-production-config: the check is compiled

  Scenario: The generated Phoenix host line is reported in production
    Given credo-finds-example-hosts-in-production-config: the file "config/runtime.exs" contains:
      """
      import Config

      if config_env() == :prod do
        host = System.get_env("PHX_HOST") || "example.com"

        config :shop, ShopWeb.Endpoint, url: [host: host, port: 443, scheme: "https"]
      end
      """
    When credo-finds-example-hosts-in-production-config: the check reads the file
    Then credo-finds-example-hosts-in-production-config: there is exactly one finding and it is on line 4
    And credo-finds-example-hosts-in-production-config: its message contains each of:
      | PHX_HOST            |
      | example.com         |
      | links               |
      | mails               |
      | System.fetch_env!/1 |
    And credo-finds-example-hosts-in-production-config: it comes from "KogenCredo.Check.Warning.RuntimeEnvDevDefault" with severity 1 and base priority "high"

  Scenario: An example host counts only inside a production block of config/runtime.exs
    Given credo-finds-example-hosts-in-production-config: the lines:
      """
      host = System.get_env("PHX_HOST") || "example.com"
      System.get_env("PHX_HOST", "shop.example.com")
      """
    Then credo-finds-example-hosts-in-production-config: the check gives this many findings for each line, on that line:
      | file               | place                                          | findings |
      | config/runtime.exs | in the do block of if config_env() == :prod    | 1        |
      | config/runtime.exs | in the :prod -> clause of case config_env()    | 1        |
      | config/runtime.exs | outside any production block                   | 0        |
      | config/runtime.exs | in the else branch of if config_env() == :prod | 0        |
      | config/runtime.exs | in the other clause of case config_env()       | 0        |
      | config/dev.exs     | in the do block of if config_env() == :prod    | 0        |

  Scenario: Only example hosts are reported among production defaults
    Then credo-finds-example-hosts-in-production-config: "config/runtime.exs" in the do block of if config_env() == :prod gives this many findings for each default, as second argument and after ||:
      | default                   | findings |
      | example.com               | 1        |
      | example.org               | 1        |
      | example.net               | 1        |
      | shop.example.com          | 1        |
      | shop.example              | 1        |
      | https://example.com/start | 1        |
      | 4000                      | 0        |
      | localhost                 | 0        |
      | 127.0.0.1                 | 0        |
      | /run/secrets              | 0        |
      | counterexample.com        | 0        |

  Scenario: A developer-machine path after || is reported anywhere in config/runtime.exs
    Given credo-finds-example-hosts-in-production-config: the lines:
      """
      System.get_env("DATA_DIR") || "/home/shop/data"
      System.get_env("CODEGEN_DIR") || "/Users/me/fallback"
      System.get_env("CONFIG_PATH") || "~/config/app.exs"
      """
    Then credo-finds-example-hosts-in-production-config: the check gives this many findings for each line, on that line:
      | file               | place                                          | findings |
      | config/runtime.exs | outside any production block                   | 1        |
      | config/runtime.exs | in the do block of if config_env() == :prod    | 1        |
      | config/runtime.exs | in the else branch of if config_env() == :prod | 1        |
      | config/dev.exs     | outside any production block                   | 0        |

  Scenario: The documentation says the new behavior
    Then credo-finds-example-hosts-in-production-config: the module documentation contains each of:
      | \|\|                  |
      | example.com           |
      | config_env() == :prod |
    And credo-finds-example-hosts-in-production-config: the behavior cell of "KogenCredo.Check.Warning.RuntimeEnvDevDefault" in "docs/checks.md" contains each of:
      | \|\|        |
      | example.com |
    And credo-finds-example-hosts-in-production-config: "CHANGELOG.md" above the heading "## 0.1.0 (2026-10-28)" contains each of:
      | RuntimeEnvDevDefault |
      | \|\|                 |
      | example.com          |
