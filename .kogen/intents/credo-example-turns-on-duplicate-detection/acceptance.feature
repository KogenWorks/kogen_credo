Feature: Example configuration enables Credo DuplicatedCode outside tests
  This feature verifies that .credo.example.exs enables Credo.Check.Design.DuplicatedCode
  with its default size and test/ excluded, that Credo behaves accordingly on a temporary
  project, and that docs/configuration.md, README.md and CHANGELOG.md are updated.

  Scenario: Example configuration enables DuplicatedCode without tests and matches the docs copy
    Then credo-example-turns-on-duplicate-detection: the evaluated ".credo.example.exs" keeps all 36 existing KogenCredo entries and adds "Credo.Check.Design.DuplicatedCode" excluding "test/" without "mass_threshold"
    And credo-example-turns-on-duplicate-detection: the elixir block in "docs/configuration.md" equals ".credo.example.exs"

  Scenario: Credo with the example configuration reports duplicated functions under lib and skips tests
    Given credo-example-turns-on-duplicate-detection: a temporary project directory with the same long public function in Sample.First and Sample.Second under "lib/" and in two files under "test/"
    When credo-example-turns-on-duplicate-detection: Credo runs from this repository with ".credo.example.exs" on that directory and removes it
    Then credo-example-turns-on-duplicate-detection: Credo reports "Credo.Check.Design.DuplicatedCode" for "lib/sample/first.ex" and "lib/sample/second.ex"
    And credo-example-turns-on-duplicate-detection: Credo reports no "Credo.Check.Design.DuplicatedCode" finding under "test/"
    And credo-example-turns-on-duplicate-detection: the temporary project directory no longer exists

  Scenario: README and changelog document the duplicate checks
    Then credo-example-turns-on-duplicate-detection: "README.md" contains "DuplicateHelper"
    And credo-example-turns-on-duplicate-detection: "README.md" contains "DuplicatedCode"
    And credo-example-turns-on-duplicate-detection: "CHANGELOG.md" between "## Unreleased" and "## 0.1.0" contains "DuplicatedCode"
