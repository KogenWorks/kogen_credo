# Full configuration example

Copy or merge these entries into your default `.credo.exs` configuration, then run `mix credo --strict`. This illustrates all available policies; review parameters and framework requirements before using it in CI.

The editable source is `.credo.example.exs` at the package root. This page is generated from that file.

```elixir
# Copy or merge these entries into your default configuration before running mix credo --strict.
# The async_safe_tests preset applies only to literal async: true modules.
# Test-state checks read a case template whose name ends in Case when the use line has a
# literal async: option. Declare other templates in case_templates as :inherit, :async or
# :serial, or as :ignore to leave their modules unread; see README.md.
# Explicit opt-in configuration. Review each detector and its parameters in docs/checks.md.
%{
  configs: [
    %{
      name: "default",
      strict: true,
      files: %{
        included: [
          "mix.exs",
          "lib/",
          "test/",
          "config/",
          "priv/repo/migrations/",
          "priv/repo/seeds.exs",
          "priv/repo/seeds/"
        ]
      },
      checks: %{
        enabled: [
          # Credo's duplicate check catches larger copied functions. test/ is excluded because
          # repeated test data produces noisy findings.
          {Credo.Check.Design.DuplicatedCode, [files: %{excluded: ["test/"]}]},
          {KogenCredo.Check.Readability.EmptySetupBlock, []},
          {KogenCredo.Check.Readability.ErrorReasonString, []},
          {KogenCredo.Check.Readability.JustifiedCoverageIgnore, []},
          {KogenCredo.Check.Readability.MapGetAtomKey, []},
          {KogenCredo.Check.Refactor.DomainSize, []},
          {KogenCredo.Check.Refactor.DuplicateHelper, []},
          {KogenCredo.Check.Refactor.SizeLimits, []},
          {KogenCredo.Check.Warning.BroadRescue, []},
          {KogenCredo.Check.Warning.CtxBag, []},
          {KogenCredo.Check.Warning.DiscardedResult, []},
          {KogenCredo.Check.Warning.DomainReach, []},
          {KogenCredo.Check.Warning.FailOpenWith, []},
          {KogenCredo.Check.Warning.ForbiddenCall, [presets: [:async_safe_tests]]},
          {KogenCredo.Check.Warning.GlobalNameInventory, []},
          {KogenCredo.Check.Warning.GlobalStateInAsync, []},
          {KogenCredo.Check.Warning.LimitWithoutStableOrder, []},
          {KogenCredo.Check.Warning.NoCredoDisable, []},
          {KogenCredo.Check.Warning.NoGlobalTeardown, []},
          {KogenCredo.Check.Warning.PathExpandPriv, []},
          {KogenCredo.Check.Warning.RepoAllThenTrim, []},
          {KogenCredo.Check.Warning.RepoInLoop, []},
          {KogenCredo.Check.Warning.RuntimeEnvDevDefault, []},
          {KogenCredo.Check.Warning.SelfWrittenExpectation, []},
          {KogenCredo.Check.Warning.SerialReason, []},
          {KogenCredo.Check.Warning.SharedResourceGroup, []},
          {KogenCredo.Check.Warning.SingletonTestGroup, []},
          {KogenCredo.Check.Warning.SkippedTest, []},
          {KogenCredo.Check.Warning.StringKeyAccess, []},
          {KogenCredo.Check.Warning.StubBody, []},
          {KogenCredo.Check.Warning.TableLockInAsync, []},
          {KogenCredo.Check.Warning.TestCapturesStderr, []},
          {KogenCredo.Check.Warning.TestFsHygiene, []},
          {KogenCredo.Check.Warning.TestHasNoAssertions, []},
          {KogenCredo.Check.Warning.TestModuleShape, []},
          {KogenCredo.Check.Warning.TestReadsSource, []},
          # Name the helpers that start a VM or a program, such as
          # start_calls: ["MyApp.ProbeSupport.run!"].
          {KogenCredo.Check.Warning.TestStartsOsProcess, [start_calls: []]},
          {KogenCredo.Check.Warning.UnboundedWait, []},
          {KogenCredo.Check.Warning.UndeclaredTestInput, []},
          {KogenCredo.Check.Warning.UnescapedLikeInput, []},
          # Name the support functions that start a second VM, the same ones as for
          # TestStartsOsProcess.
          {KogenCredo.Check.Warning.UnlistedStartHelper, [start_calls: []]},
          {KogenCredo.Check.Warning.VacuousTest, []},
          {KogenCredo.Check.Warning.VariableModuleCall, []},
          {KogenCredo.Check.Warning.WeakAssertion, []}
        ],
        disabled: []
      }
    }
  ]
}
```
