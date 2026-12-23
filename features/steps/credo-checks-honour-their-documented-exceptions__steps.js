const { Given, Then, setDefaultTimeout } = require('@cucumber/cucumber');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const {
  cpSync,
  existsSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} = require('node:fs');
const { tmpdir } = require('node:os');
const { join } = require('node:path');

setDefaultTimeout(115000);

const root = process.cwd();
const slug = 'credo-checks-honour-their-documented-exceptions';
const driver = `features/steps/${slug}__driver/check.exs`;

function mix(args, opts = {}) {
  const result = spawnSync('mix', args, {
    cwd: opts.cwd ?? root,
    encoding: 'utf8',
    env: { ...process.env, MIX_ENV: 'test' },
    input: opts.input ?? '',
    maxBuffer: 16 * 1024 * 1024,
  });
  if (!opts.allowFailure) {
    assert.equal(
      result.status,
      0,
      `mix ${args.join(' ')} failed (status ${result.status}):\n${result.stdout}${result.stderr}`,
    );
  }
  return result;
}

function drive(runs, docs = []) {
  const { stdout } = mix(['run', '--no-compile', driver], {
    input: JSON.stringify({ runs, docs }),
  });
  const line = stdout.split('\n').find((text) => text.startsWith('RESULT '));
  assert.ok(line, `the driver printed no result:\n${stdout}`);
  return JSON.parse(line.slice('RESULT '.length));
}

function listCell(cell) {
  return cell
    .split(',')
    .map((item) => item.trim())
    .filter(Boolean);
}

Given(`${slug}: the checks are compiled`, () => {
  mix(['compile']);
});

Then(`${slug}: SerialReason reports these modules for each test file:`, (table) => {
  const rows = table.hashes();
  const runs = rows.map((row) => {
    const inner = row['nested body'] ? `    ${row['nested body']}\n` : '';
    const source = [
      'defmodule ShopTest do',
      '  use ExUnit.Case, async: false',
      `  ${row['nested head']} do`,
      `${inner}  end`,
      'end',
      '',
    ].join('\n');
    return {
      check: 'SerialReason',
      files: [{ filename: 'test/shop_test.exs', source }],
      params: {},
    };
  });

  const { results } = drive(runs);
  const actual = rows.map((row, index) => {
    const res = results[index];
    assert.equal(res.error, null, `SerialReason raised on "${row['nested head']}":\n${res.error}`);
    const reported = res.findings
      .map((item) => item.message.split(' ')[0])
      .sort()
      .join(', ');
    return { ...row, reported };
  });
  assert.deepEqual(actual, rows);
});

Then(`${slug}: SerialReason on {string} gives this many findings for allowed_modules:`, (filename, table) => {
  const rows = table.hashes();
  const source = 'defmodule Shop.CartTest do\n  use ExUnit.Case, async: false\nend\n';
  const runs = rows.map((row) => ({
    check: 'SerialReason',
    files: [{ filename, source }],
    params:
      row.kind === 'module'
        ? { allowed_modules_atoms: [row.entry] }
        : { allowed_modules_strings: [row.entry] },
  }));

  const { results } = drive(runs);
  const actual = rows.map((row, index) => {
    const res = results[index];
    assert.equal(res.error, null, `SerialReason raised:\n${res.error}`);
    return { ...row, findings: String(res.findings.length) };
  });
  assert.deepEqual(actual, rows);
});

Then(`${slug}: UnescapedLikeInput gives this many findings for each String.replace call in ilike:`, (table) => {
  const rows = table.hashes();
  const runs = rows.map((row) => {
    const source = [
      'defmodule Shop.Search do',
      '  import Ecto.Query',
      '  def search(q, term) do',
      `    escaped = String.replace(term, ${row.pattern}, ${row.replacement})`,
      '    where(q, [u], ilike(u.name, ^"%#{escaped}%"))',
      '  end',
      'end',
      '',
    ].join('\n');
    return {
      check: 'UnescapedLikeInput',
      files: [{ filename: 'lib/shop/search.ex', source }],
      params: {},
    };
  });

  const { results } = drive(runs);
  const actual = rows.map((row, index) => {
    const res = results[index];
    assert.equal(res.error, null, `UnescapedLikeInput raised:\n${res.error}`);
    return { ...row, findings: String(res.findings.length) };
  });
  assert.deepEqual(actual, rows);
});

Then(`${slug}: GlobalNameInventory gives this result for each GenServer.start_link registration:`, (table) => {
  const rows = table.hashes();
  const runs = rows.map((row) => {
    const source = [
      'defmodule Shop.Worker do',
      `  def start(id), do: GenServer.start_link(__MODULE__, id, name: ${row['name option']})`,
      'end',
      '',
    ].join('\n');
    return {
      check: 'GlobalNameInventory',
      files: [{ filename: 'lib/shop/worker.ex', source }],
      params: {},
    };
  });

  const { results } = drive(runs);
  rows.forEach((row, index) => {
    const res = results[index];
    assert.equal(res.error, null, `GlobalNameInventory raised:\n${res.error}`);
    assert.equal(
      res.findings.length,
      Number(row.findings),
      `for name: ${row['name option']}, findings: ${JSON.stringify(res.findings)}`,
    );
    const messages = res.findings.map((item) => item.message).join('\n');
    for (const part of listCell(row['must contain'])) {
      assert.ok(messages.includes(part), `expected ${JSON.stringify(messages)} to contain ${part}`);
    }
    for (const part of listCell(row['must not contain'])) {
      assert.ok(!messages.includes(part), `expected ${JSON.stringify(messages)} not to contain ${part}`);
    }
  });
});

Then(`${slug}: DomainReach on {string} reports these modules for {string}:`, (filename, aliasLine, table) => {
  const rows = table.hashes();
  const source = [
    'defmodule Shop.Accounts.User do',
    `  ${aliasLine}`,
    'end',
    '',
  ].join('\n');
  const domains = [
    { name: 'billing', namespace: 'Shop.Billing', paths: ['lib/shop/billing'] },
    { name: 'accounts', namespace: 'Shop.Accounts', paths: ['lib/shop/accounts'] },
  ];

  const runs = rows.map((row) => ({
    check: 'DomainReach',
    files: [{ filename, source }],
    params: { domains, shared: listCell(row.shared) },
  }));

  const { results } = drive(runs);
  const actual = rows.map((row, index) => {
    const res = results[index];
    assert.equal(res.error, null, `DomainReach raised:\n${res.error}`);
    const reported = res.findings
      .map((item) => item.trigger)
      .sort()
      .join(', ');
    return { ...row, reported };
  });
  assert.deepEqual(actual, rows);
});

const BREAKS = {
  duplicate_helper_joins: {
    file: 'lib/kogen_credo/check/refactor/duplicate_helper.ex',
    beam: 'Elixir.KogenCredo.Check.Refactor.DuplicateHelper.beam',
    mutate(source) {
      const target = [
        '    |> Ast.modules()',
        '    |> Enum.flat_map(fn {_, _, body} ->',
        '      body',
        '      |> Ast.strip_modules()',
        '      |> strip_quotes()',
        '      |> module_defps(sf, min_nodes, ignored)',
        '    end)',
      ].join('\n');
      assert.ok(source.includes(target), 'DuplicateHelper defps block not found for mutation');
      return source.replace(
        target,
        '    |> strip_quotes()\n    |> module_defps(sf, min_nodes, ignored)',
      );
    },
  },
  domain_reach_line_one: {
    file: 'lib/kogen_credo/check/warning/domain_reach.ex',
    beam: 'Elixir.KogenCredo.Check.Warning.DomainReach.beam',
    mutate(source) {
      const re = /(defp multi_alias_references[\s\S]*?\{Ast\.join_name\(\[base_mod \| rest\]\),\s*)([^}]+)(\})/;
      assert.ok(re.test(source), 'DomainReach multi_alias_references not found for mutation');
      return source.replace(re, '$11$3');
    },
  },
  preset_skips_sleep_infinity: {
    file: 'lib/kogen_credo/check/warning/forbidden_call.ex',
    beam: 'Elixir.KogenCredo.Check.Warning.ForbiddenCall.beam',
    mutate(source) {
      const anchor = '  defp visit({{:., meta, [mod_ast, fun]}, _, args}, env, acc, index, issue_meta)';
      assert.ok(source.includes(anchor), 'ForbiddenCall remote visit clause not found for mutation');
      const skip =
        '  defp visit({{:., _, [{:__aliases__, _, [:Process]}, :sleep]}, _, [:infinity]}, _env, acc, _index, _issue_meta), do: acc\n\n';
      return source.replace(anchor, `${skip}${anchor}`);
    },
  },
};

function findTestLine(filePath, testName) {
  const lines = readFileSync(filePath, 'utf8').split('\n');
  const needle = `test "${testName}" do`;
  const index = lines.findIndex((line) => line.includes(needle));
  assert.ok(index >= 0, `test "${testName}" not found in ${filePath}`);
  return index + 1;
}

function copyRepoToTemp() {
  const dir = mkdtempSync(join(tmpdir(), 'kogen-credo-acc6-'));
  for (const entry of ['mix.exs', 'mix.lock', '.formatter.exs', '.credo.exs', 'lib', 'test', '_build']) {
    const src = join(root, entry);
    if (existsSync(src)) {
      cpSync(src, join(dir, entry), { recursive: true });
    }
  }
  symlinkSync(join(root, 'deps'), join(dir, 'deps'));
  return dir;
}

function clearBeam(tmpDir, beamName) {
  const beamPath = join(tmpDir, '_build', 'test', 'lib', 'kogen_credo', 'ebin', beamName);
  if (existsSync(beamPath)) rmSync(beamPath);
}

Then(`${slug}: in a temporary copy of the repository each repaired test passes and fails when its check is broken:`, (table) => {
  const rows = table.hashes();
  const tmpDir = copyRepoToTemp();

  try {
    for (const row of rows) {
      const spec = BREAKS[row.break];
      assert.ok(spec, `unknown break "${row.break}"`);

      const testLine = findTestLine(join(tmpDir, row.file), row.test);
      const target = `${row.file}:${testLine}`;

      const passRun = mix(['test', target], { cwd: tmpDir, allowFailure: true });
      const passOut = `${passRun.stdout}${passRun.stderr}`;
      assert.equal(
        passRun.status,
        0,
        `expected "${row.test}" (${target}) to pass on unmodified tree:\n${passOut}`,
      );
      assert.match(
        passOut,
        /\b1 passed\b|\b1 test, 0 failures\b/,
        `expected "${row.test}" (${target}) to run 1 passing test:\n${passOut}`,
      );

      const checkPath = join(tmpDir, spec.file);
      const original = readFileSync(checkPath, 'utf8');
      try {
        writeFileSync(checkPath, spec.mutate(original), 'utf8');
        clearBeam(tmpDir, spec.beam);

        const failRun = mix(['test', target], { cwd: tmpDir, allowFailure: true });
        const failOut = `${failRun.stdout}${failRun.stderr}`;
        assert.notEqual(
          failRun.status,
          0,
          `expected "${row.test}" (${target}) to fail when ${row.break} is applied:\n${failOut}`,
        );
        assert.match(
          failOut,
          /\bFailed: 1 test\b|\b1 failed\b|\b1 failure\b/,
          `expected "${row.test}" (${target}) to report 1 test failure when ${row.break} is applied:\n${failOut}`,
        );
      } finally {
        writeFileSync(checkPath, original, 'utf8');
        clearBeam(tmpDir, spec.beam);
      }
    }
  } finally {
    rmSync(tmpDir, { recursive: true, force: true });
  }
});

Then(`${slug}: the module documentation of these checks describes the updated rules:`, (table) => {
  const rows = table.hashes();
  const modules = rows.map((row) => row.module);
  const { docs } = drive([], modules);

  rows.forEach((row, index) => {
    const doc = docs[index];
    assert.match(
      doc,
      new RegExp(row['must match'], 'i'),
      `${row.module} module documentation did not match /${row['must match']}/i:\n${doc}`,
    );
  });
});

Then(`${slug}: the {string} section of {string} contains {string}`, (heading, path, expected) => {
  const text = readFileSync(join(root, path), 'utf8');
  const start = text.indexOf(`## ${heading}`);
  assert.ok(start >= 0, `heading "## ${heading}" not found in ${path}`);
  const next = text.indexOf('\n## ', start + 3);
  const section = next >= 0 ? text.slice(start, next) : text.slice(start);
  assert.ok(
    section.includes(expected),
    `section "## ${heading}" of ${path} does not contain ${JSON.stringify(expected)}`,
  );
});
