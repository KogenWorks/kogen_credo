Feature: Living specification checked by every build
  This feature verifies that kogen_credo ships a zero-dependency living
  specification under spec/ executed by ExUnit through spec/check.sh and
  registered as the spec check in .kogen/project.yaml.

  Scenario: Living spec documentation and feature layout are complete
    Given living-spec-checked-by-every-build: the repository checkout is ready
    Then living-spec-checked-by-every-build: the living spec README maps the layout, documents the runner command, and explains why no Quint model is used
    And living-spec-checked-by-every-build: the living spec chapters declare every requirement ID and cover every required contract area:
      | prose                             | feature                                   | ids                                      | symbols                                                                                                                                                                                                                                                         |
      | spec/prose/01-checks.md           | spec/features/01-checks.feature           | CRD-1, CRD-2, CRD-3, CRD-4, CRD-5, CRD-6 | BroadRescue, FailOpenWith, TestReadsSource, SelfWrittenExpectation, TestStartsOsProcess, UnlistedStartHelper, UndeclaredTestInput, SerialReason, SingletonTestGroup, TableLockInAsync, GlobalNameInventory, RepoAllThenTrim, LimitWithoutStableOrder, unique_groups, where, and, or_where, UnescapedLikeInput, RuntimeEnvDevDefault, DomainReach, .credo.example.exs, KogenCredo.Integrity.parse_config/1, lib/kogen_credo/check/, docs/checks.md, KogenCredo.Check.Refactor.DuplicateHelper, Credo.Check.Design.DuplicatedCode, test/, docs/configuration.md |
      | spec/prose/02-integrity.md        | spec/features/02-integrity.feature        | INT-1, INT-2, INT-3                      | KogenCredo.Integrity, ModuleRef                                                                                                                                                                                                                                 |
      | spec/prose/03-cli-and-analysis.md | spec/features/03-cli-and-analysis.feature | DIF-1, DIF-2, DIF-3, UNU-1               | KogenCredo.Diff.CLI, text, json, github, --fail-on, --error-rules, --fail-on none, KogenCredo.UnusedPublic, :no_callers, :only_local                                                                                                                            |

  Scenario: Spec runner code has no comments, docstrings, or TODOs
    Given living-spec-checked-by-every-build: the repository checkout is ready
    Then living-spec-checked-by-every-build: the spec runner code contains no comments, docstrings, or TODOs and adds no dependencies

  Scenario: Spec runner enforces prose IDs, requirement-tag coverage, and step bindings
    Given living-spec-checked-by-every-build: the repository checkout is ready
    Then living-spec-checked-by-every-build: the ExUnit spec runner passes on the living spec and rejects duplicate prose IDs, uncovered prose IDs, and unbound Gherkin steps

  Scenario: Executable spec check script runs cleanly and leaves spec clean
    Given living-spec-checked-by-every-build: the repository checkout is ready
    Then living-spec-checked-by-every-build: the spec check script is executable, runs the ExUnit spec suite cleanly, and leaves the spec directory clean

  Scenario: Project configuration registers the spec check directly after docs
    Given living-spec-checked-by-every-build: the repository checkout is ready
    Then living-spec-checked-by-every-build: the project configuration registers the spec check directly after docs
