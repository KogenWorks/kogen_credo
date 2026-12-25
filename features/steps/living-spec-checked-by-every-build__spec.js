const { Given, Then } = require('@cucumber/cucumber');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

function listFilesRecursive(dir, base = dir) {
  const entries = fs.readdirSync(dir, { withFileTypes: true });
  const files = [];
  for (const entry of entries) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      files.push(...listFilesRecursive(full, base));
    } else {
      files.push(path.relative(base, full));
    }
  }
  return files.sort();
}

function escapeRegExp(str) {
  return str.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function assertExUnitPassed(output) {
  const lines = output.split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
  const modernResult = [...lines].reverse().find((l) => /^Result:\s+/.test(l));
  const classicResult = [...lines].reverse().find((l) => /\b\d+\s+tests?,\s+\d+\s+failures?\b/.test(l));

  if (modernResult) {
    assert.match(
      modernResult,
      /^Result:\s+[1-9]\d*\s+passed$/,
      `Expected ExUnit to report at least one passed test with no failures or exclusions, got: ${modernResult}`
    );
  } else if (classicResult) {
    assert.match(
      classicResult,
      /\b[1-9]\d*\s+tests?,\s+0\s+failures?\b/,
      `Expected ExUnit to report at least one test and 0 failures, got: ${classicResult}`
    );
    assert.doesNotMatch(
      classicResult,
      /\b[1-9]\d*\s+(?:skipped|excluded|invalid)\b/,
      `Expected ExUnit not to skip or exclude tests, got: ${classicResult}`
    );
  } else {
    assert.fail(`Expected ExUnit summary line in output, got:\n${output}`);
  }
}

Given('living-spec-checked-by-every-build: the repository checkout is ready', function () {
  assert.ok(fs.existsSync('.kogen/project.yaml'), 'Expected .kogen/project.yaml to exist');
});

Then(
  'living-spec-checked-by-every-build: the living spec README maps the layout, documents the runner command, and explains why no Quint model is used',
  function () {
    assert.ok(fs.existsSync('spec/README.md'), 'Expected spec/README.md to exist');
    const readme = fs.readFileSync('spec/README.md', 'utf8');
    assert.match(readme, /no Quint model/i, 'Expected spec/README.md to explain why no Quint model is used');
    assert.ok(readme.includes('sh spec/check.sh'), 'Expected spec/README.md to document sh spec/check.sh');
    assert.ok(readme.includes('spec/prose/'), 'Expected spec/README.md to map spec/prose/');
    assert.ok(readme.includes('spec/features/'), 'Expected spec/README.md to map spec/features/');
    assert.ok(readme.includes('spec/spec_test.exs'), 'Expected spec/README.md to map spec/spec_test.exs');
  }
);

Then(
  'living-spec-checked-by-every-build: the living spec chapters declare every requirement ID and cover every required contract area:',
  function (dataTable) {
    for (const row of dataTable.hashes()) {
      assert.ok(fs.existsSync(row.prose), `Expected prose file ${row.prose} to exist`);
      assert.ok(fs.existsSync(row.feature), `Expected feature file ${row.feature} to exist`);

      const prose = fs.readFileSync(row.prose, 'utf8');
      const feature = fs.readFileSync(row.feature, 'utf8');
      const combined = `${prose}\n${feature}`;

      assert.match(feature, /^\s*Feature:/m, `Expected ${row.feature} to declare a Feature`);
      assert.match(feature, /^\s*Scenario(?: Outline)?:/m, `Expected ${row.feature} to declare at least one Scenario`);

      const ids = row.ids.split(',').map((s) => s.trim()).filter(Boolean);
      for (const id of ids) {
        const idPattern = new RegExp(`\\b${escapeRegExp(id)}\\b`);
        const tagPattern = new RegExp(`@${escapeRegExp(id)}\\b`, 'i');
        assert.match(prose, idPattern, `Expected ${row.prose} to declare ${id}`);
        assert.match(feature, tagPattern, `Expected ${row.feature} to tag ${id}`);
      }

      const symbols = row.symbols.split(',').map((s) => s.trim()).filter(Boolean);
      for (const symbol of symbols) {
        assert.ok(
          combined.includes(symbol),
          `Expected ${row.prose} and ${row.feature} to cover ${symbol}`
        );
      }
    }
  }
);

Then(
  'living-spec-checked-by-every-build: the spec runner code contains no comments, docstrings, or TODOs and adds no dependencies',
  { timeout: 30000 },
  function () {
    assert.ok(
      fs.existsSync('spec/spec_test.exs'),
      'Expected spec/spec_test.exs to exist with no comments, docstrings, or TODOs'
    );

    const astCheck = `
      source = File.read!("spec/spec_test.exs")
      {:ok, ast, comments} = Code.string_to_quoted_with_comments(source, columns: true, emit_warnings: false)
      if comments != [] do
        IO.puts(:stderr, "Found comments in spec/spec_test.exs: " <> inspect(comments))
        System.halt(1)
      end
      {_, doc_attrs} = Macro.prewalk(ast, [], fn
        {:@, meta, [{attr, _, _}]} = node, acc when attr in [:doc, :moduledoc, :typedoc] ->
          {node, [{attr, meta[:line]} | acc]}
        node, acc ->
          {node, acc}
      end)
      if doc_attrs != [] do
        IO.puts(:stderr, "Found docstrings in spec/spec_test.exs: " <> inspect(doc_attrs))
        System.halt(1)
      end
      mix_source = File.read!("mix.exs")
      {:ok, mix_ast} = Code.string_to_quoted(mix_source)
      {_, dep_names} = Macro.prewalk(mix_ast, [], fn
        {:defp, _, [{:deps, _, _}, [do: list]]} = node, _acc when is_list(list) ->
          names = Enum.map(list, fn {:{}, _, [name | _]} -> name; {name, _} -> name end)
          {node, names}
        node, acc ->
          {node, acc}
      end)
      if Enum.sort(dep_names) != [:credo, :ex_doc] do
        IO.puts(:stderr, "Unexpected dependencies in mix.exs: " <> inspect(dep_names))
        System.halt(1)
      end
    `;
    execFileSync('elixir', ['-e', astCheck], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  }
);

Then(
  'living-spec-checked-by-every-build: the ExUnit spec runner passes on the living spec and rejects duplicate prose IDs, uncovered prose IDs, and unbound Gherkin steps',
  { timeout: 115000 },
  function () {
    assert.ok(fs.existsSync('spec/spec_test.exs'), 'Expected spec/spec_test.exs to exist');
    assert.ok(fs.existsSync('spec/prose/01-checks.md'), 'Expected spec/prose/01-checks.md to exist');
    assert.ok(fs.existsSync('spec/features/01-checks.feature'), 'Expected spec/features/01-checks.feature to exist');

    const cwd = process.cwd();
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'kogen-living-spec-'));

    try {
      for (const name of fs.readdirSync(cwd)) {
        if (name === 'spec' || name === '.git') continue;
        fs.symlinkSync(path.join(cwd, name), path.join(tmp, name));
      }
      fs.cpSync(path.join(cwd, 'spec'), path.join(tmp, 'spec'), { recursive: true });

      const runSpec = () =>
        execFileSync('mix', ['test', '--no-compile', 'spec/spec_test.exs'], {
          cwd: tmp,
          env: { ...process.env, MIX_ENV: 'test' },
          encoding: 'utf8',
          stdio: ['ignore', 'pipe', 'pipe'],
          timeout: 60000
        });

      const baseOutput = runSpec();
      assertExUnitPassed(baseOutput);

      const prosePath = path.join(tmp, 'spec', 'prose', '01-checks.md');
      const origProse = fs.readFileSync(prosePath, 'utf8');
      const crd1Line = origProse.split(/\r?\n/).find((l) => /\bCRD-1\b/.test(l));
      assert.ok(crd1Line, 'Expected a line declaring CRD-1 in spec/prose/01-checks.md');

      fs.writeFileSync(prosePath, `${origProse}\n${crd1Line}\n`);
      assert.throws(
        () => runSpec(),
        'Expected spec/spec_test.exs to fail when a prose ID is duplicated'
      );

      fs.writeFileSync(prosePath, `${origProse}\n${crd1Line.replace('CRD-1', 'CRD-99')}\n`);
      assert.throws(
        () => runSpec(),
        'Expected spec/spec_test.exs to fail when a prose ID has no covering feature tag'
      );
      fs.writeFileSync(prosePath, origProse);

      const featurePath = path.join(tmp, 'spec', 'features', '01-checks.feature');
      const origFeature = fs.readFileSync(featurePath, 'utf8');
      fs.writeFileSync(
        featurePath,
        `${origFeature}\n    Then an unbound living spec step that has no binding\n`
      );
      assert.throws(
        () => runSpec(),
        'Expected spec/spec_test.exs to fail when a Gherkin step has no binding'
      );
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  }
);

Then(
  'living-spec-checked-by-every-build: the spec check script is executable, runs the ExUnit spec suite cleanly, and leaves the spec directory clean',
  { timeout: 115000 },
  function () {
    assert.ok(fs.existsSync('spec/check.sh'), 'Expected spec/check.sh to exist');
    const stat = fs.statSync('spec/check.sh');
    assert.notEqual(stat.mode & 0o111, 0, 'Expected spec/check.sh to be executable');

    const checkScript = fs.readFileSync('spec/check.sh', 'utf8');
    assert.ok(
      checkScript.includes('MIX_ENV=test mix test spec/spec_test.exs'),
      'Expected spec/check.sh to run MIX_ENV=test mix test spec/spec_test.exs'
    );

    const beforeFiles = listFilesRecursive('spec');
    const output = execFileSync('sh', ['spec/check.sh'], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'pipe'],
      timeout: 110000
    });
    const afterFiles = listFilesRecursive('spec');

    assert.deepEqual(afterFiles, beforeFiles, 'Expected sh spec/check.sh to leave spec/ clean');
    assertExUnitPassed(output);
  }
);

Then(
  'living-spec-checked-by-every-build: the project configuration registers the spec check directly after docs',
  function () {
    const yaml = fs.readFileSync('.kogen/project.yaml', 'utf8');
    const expectedBlock = [
      '    - name: docs',
      "      run: 'mix docs --warnings-as-errors'",
      '    - name: spec',
      "      run: 'sh spec/check.sh'"
    ].join('\n');
    assert.ok(
      yaml.includes(expectedBlock),
      'Expected .kogen/project.yaml to register the spec check running sh spec/check.sh directly after docs'
    );
  }
);
