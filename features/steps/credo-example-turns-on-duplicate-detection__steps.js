const { After, Given, When, Then, setDefaultTimeout } = require('@cucumber/cucumber');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { join } = require('node:path');

setDefaultTimeout(115000);

const root = process.cwd();
const slug = 'credo-example-turns-on-duplicate-detection';

const EXISTING_KOGEN_ENTRIES = [
  'KogenCredo.Check.Readability.EmptySetupBlock\t[]',
  'KogenCredo.Check.Readability.ErrorReasonString\t[]',
  'KogenCredo.Check.Readability.JustifiedCoverageIgnore\t[]',
  'KogenCredo.Check.Readability.MapGetAtomKey\t[]',
  'KogenCredo.Check.Refactor.DomainSize\t[]',
  'KogenCredo.Check.Refactor.DuplicateHelper\t[]',
  'KogenCredo.Check.Refactor.SizeLimits\t[]',
  'KogenCredo.Check.Warning.BroadRescue\t[]',
  'KogenCredo.Check.Warning.CtxBag\t[]',
  'KogenCredo.Check.Warning.DiscardedResult\t[]',
  'KogenCredo.Check.Warning.DomainReach\t[]',
  'KogenCredo.Check.Warning.FailOpenWith\t[]',
  'KogenCredo.Check.Warning.ForbiddenCall\t[presets: [:async_safe_tests]]',
  'KogenCredo.Check.Warning.GlobalNameInventory\t[]',
  'KogenCredo.Check.Warning.GlobalStateInAsync\t[]',
  'KogenCredo.Check.Warning.LimitWithoutStableOrder\t[]',
  'KogenCredo.Check.Warning.NoCredoDisable\t[]',
  'KogenCredo.Check.Warning.NoGlobalTeardown\t[]',
  'KogenCredo.Check.Warning.PathExpandPriv\t[]',
  'KogenCredo.Check.Warning.RepoAllThenTrim\t[]',
  'KogenCredo.Check.Warning.RepoInLoop\t[]',
  'KogenCredo.Check.Warning.RuntimeEnvDevDefault\t[]',
  'KogenCredo.Check.Warning.SerialReason\t[]',
  'KogenCredo.Check.Warning.SharedResourceGroup\t[]',
  'KogenCredo.Check.Warning.SkippedTest\t[]',
  'KogenCredo.Check.Warning.StringKeyAccess\t[]',
  'KogenCredo.Check.Warning.StubBody\t[]',
  'KogenCredo.Check.Warning.TableLockInAsync\t[]',
  'KogenCredo.Check.Warning.TestFsHygiene\t[]',
  'KogenCredo.Check.Warning.TestHasNoAssertions\t[]',
  'KogenCredo.Check.Warning.TestModuleShape\t[]',
  'KogenCredo.Check.Warning.UnboundedWait\t[]',
  'KogenCredo.Check.Warning.UnescapedLikeInput\t[]',
  'KogenCredo.Check.Warning.VacuousTest\t[]',
  'KogenCredo.Check.Warning.VariableModuleCall\t[]',
  'KogenCredo.Check.Warning.WeakAssertion\t[]',
];

const DUPLICATED_FUNCTION = `  def summarize(items, opts) do
    weight = Keyword.get(opts, :weight, 1)
    bonus = Keyword.get(opts, :bonus, 10)
    limit = Keyword.get(opts, :limit, 20)

    items
    |> Enum.filter(fn %{active: active} -> active end)
    |> Enum.map(fn %{id: id, score: score, featured: featured, name: name} ->
      extra = if featured, do: bonus, else: 0
      total = score * weight + extra
      %{id: id, total: total, label: name <> ":" <> Integer.to_string(total)}
    end)
    |> Enum.sort_by(fn %{total: total, id: id} -> {-total, id} end)
    |> Enum.take(limit)
  end
`;

const read = (path) => readFileSync(join(root, path), 'utf8');

function writeProjectFile(baseDir, relPath, content) {
  const fullPath = join(baseDir, relPath);
  mkdirSync(join(fullPath, '..'), { recursive: true });
  writeFileSync(fullPath, content, 'utf8');
}

After(function () {
  if (this.tmpDir && existsSync(this.tmpDir)) {
    rmSync(this.tmpDir, { recursive: true, force: true });
  }
});

Then(
  `${slug}: the evaluated {string} keeps all 36 existing KogenCredo entries and adds {string} excluding {string} without {string}`,
  (configPath, targetCheck, excludedDir, forbiddenParam) => {
    const script = `
      [path, target_name, excluded_dir, forbidden_param] = System.argv()
      {cfg, _} = Code.eval_file(path)
      [default] = cfg.configs
      enabled = default.checks.enabled

      sample_test = Path.join(excluded_dir, "sample/first_test.exs")
      sample_lib = "lib/sample/first.ex"
      trimmed = String.trim_trailing(excluded_dir, "/")

      Enum.each(enabled, fn entry ->
        {mod, params} =
          case entry do
            {m, p} when is_list(p) -> {m, p}
            m when is_atom(m) -> {m, []}
          end

        name = inspect(mod)

        if name == target_name do
          has_forbidden = Enum.any?(params, fn {k, _} -> Atom.to_string(k) == forbidden_param end)

          excludes_dir =
            case Keyword.get(params, :files) do
              %{excluded: excluded} ->
                Enum.any?(List.wrap(excluded), fn
                  pat when is_binary(pat) ->
                    pat in [
                      excluded_dir,
                      trimmed,
                      Path.join(excluded_dir, "**"),
                      Path.join(excluded_dir, "**/*.{ex,exs}")
                    ]
                  %Regex{} = re ->
                    Regex.match?(re, sample_test) and not Regex.match?(re, sample_lib)
                  _ ->
                    false
                end)
              _ ->
                false
            end

          IO.puts("TARGET\\t\#{excludes_dir}\\t\#{has_forbidden}\\t\#{inspect(params)}")
        else
          IO.puts("OTHER\\t\#{name}\\t\#{inspect(params)}")
        end
      end)
    `;

    const result = spawnSync(
      'elixir',
      ['-e', script, '--', join(root, configPath), targetCheck, excludedDir, forbiddenParam],
      { cwd: root, encoding: 'utf8', maxBuffer: 4 * 1024 * 1024 },
    );
    assert.equal(
      result.status,
      0,
      `elixir failed to evaluate ${configPath}:\n${result.stdout}${result.stderr}`,
    );

    const lines = result.stdout.trim().split('\n').filter(Boolean);
    const others = lines
      .filter((line) => line.startsWith('OTHER\t'))
      .map((line) => line.slice('OTHER\t'.length));
    const targets = lines
      .filter((line) => line.startsWith('TARGET\t'))
      .map((line) => line.slice('TARGET\t'.length).split('\t'));

    assert.deepEqual(
      others,
      EXISTING_KOGEN_ENTRIES,
      `non-${targetCheck} entries in ${configPath} changed`,
    );
    assert.equal(
      targets.length,
      1,
      `expected exactly one ${targetCheck} entry in ${configPath}, found ${targets.length}`,
    );

    const [excludesDir, hasForbidden, rawParams] = targets[0];
    assert.equal(
      excludesDir,
      'true',
      `${targetCheck} must exclude ${excludedDir} via per-check files, got params: ${rawParams}`,
    );
    assert.equal(
      hasForbidden,
      'false',
      `${targetCheck} must not set ${forbiddenParam}, got params: ${rawParams}`,
    );
  },
);

Then(`${slug}: the elixir block in {string} equals {string}`, (docsPath, configPath) => {
  const docs = read(docsPath);
  const match = docs.match(/```elixir\n([\s\S]*?)\n```/);
  assert.ok(match, `${docsPath} has no elixir fenced code block`);
  assert.equal(
    match[1].trim(),
    read(configPath).trim(),
    `elixir block in ${docsPath} does not equal ${configPath}`,
  );
});

Given(
  `${slug}: a temporary project directory with the same long public function in Sample.First and Sample.Second under {string} and in two files under {string}`,
  function (libDir, testDir) {
    const dir = mkdtempSync(join(tmpdir(), 'kogen-credo-dup-'));
    this.tmpDir = dir;

    writeProjectFile(
      dir,
      'mix.exs',
      `defmodule Sample.MixProject do\n  use Mix.Project\n  def project, do: [app: :sample, version: "0.1.0"]\nend\n`,
    );
    writeProjectFile(dir, 'priv/repo/seeds.exs', '# seeds\n');
    writeProjectFile(dir, join(libDir, 'sample/first.ex'), `defmodule Sample.First do\n${DUPLICATED_FUNCTION}end\n`);
    writeProjectFile(dir, join(libDir, 'sample/second.ex'), `defmodule Sample.Second do\n${DUPLICATED_FUNCTION}end\n`);
    writeProjectFile(dir, join(testDir, 'sample/first_test.exs'), `defmodule Sample.FirstTest do\n${DUPLICATED_FUNCTION}end\n`);
    writeProjectFile(dir, join(testDir, 'sample/second_test.exs'), `defmodule Sample.SecondTest do\n${DUPLICATED_FUNCTION}end\n`);
  },
);

When(
  `${slug}: Credo runs from this repository with {string} on that directory and removes it`,
  function (configPath) {
    let result;
    try {
      result = spawnSync(
        'mix',
        [
          'credo',
          '--working-dir',
          this.tmpDir,
          '--config-file',
          join(root, configPath),
          '--format',
          'json',
          '--mute-exit-status',
        ],
        {
          cwd: root,
          encoding: 'utf8',
          env: { ...process.env, MIX_ENV: 'test' },
          maxBuffer: 16 * 1024 * 1024,
        },
      );
    } finally {
      rmSync(this.tmpDir, { recursive: true, force: true });
    }

    assert.equal(
      result.status,
      0,
      `mix credo failed:\n${result.stdout}${result.stderr}`,
    );

    const jsonStart = result.stdout.indexOf('{');
    assert.ok(jsonStart >= 0, `mix credo produced no JSON output:\n${result.stdout}${result.stderr}`);
    const parsed = JSON.parse(result.stdout.slice(jsonStart));
    assert.ok(Array.isArray(parsed.issues), `unexpected Credo JSON payload:\n${result.stdout}`);
    this.issues = parsed.issues;
  },
);

Then(
  `${slug}: Credo reports {string} for {string} and {string}`,
  function (checkName, fileA, fileB) {
    const filenames = this.issues
      .filter((issue) => issue.check === checkName)
      .map((issue) => issue.filename);

    assert.ok(
      filenames.some((f) => f === fileA || f.endsWith(`/${fileA}`)),
      `expected ${checkName} finding for ${fileA}, got: ${JSON.stringify(filenames)}`,
    );
    assert.ok(
      filenames.some((f) => f === fileB || f.endsWith(`/${fileB}`)),
      `expected ${checkName} finding for ${fileB}, got: ${JSON.stringify(filenames)}`,
    );
  },
);

Then(
  `${slug}: Credo reports no {string} finding under {string}`,
  function (checkName, dir) {
    const prefix = dir.endsWith('/') ? dir : `${dir}/`;
    const unwanted = this.issues.filter(
      (issue) =>
        issue.check === checkName &&
        (issue.filename.startsWith(prefix) || issue.filename.includes(`/${prefix}`)),
    );
    assert.deepEqual(
      unwanted,
      [],
      `expected no ${checkName} findings under ${dir}, got: ${JSON.stringify(unwanted)}`,
    );
  },
);

Then(`${slug}: the temporary project directory no longer exists`, function () {
  assert.equal(existsSync(this.tmpDir), false, `temporary directory still exists: ${this.tmpDir}`);
});

Then(`${slug}: {string} contains {string}`, (path, text) => {
  assert.ok(read(path).includes(text), `${path} does not contain: ${text}`);
});

Then(`${slug}: {string} between {string} and {string} contains {string}`, (path, from, to, text) => {
  const content = read(path);
  const start = content.indexOf(`\n${from}\n`);
  const end = content.indexOf(`\n${to}`);
  assert.ok(start >= 0 && end > start, `${path} lacks the headings ${from} and ${to} in this order`);
  assert.ok(
    content.slice(start, end).includes(text),
    `${path} between ${from} and ${to} does not contain: ${text}`,
  );
});
