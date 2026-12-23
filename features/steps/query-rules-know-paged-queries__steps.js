const { Given, Then, setDefaultTimeout } = require('@cucumber/cucumber');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');

setDefaultTimeout(115000);

const root = process.cwd();
const slug = 'query-rules-know-paged-queries';
const driver = `features/steps/${slug}__driver/check.exs`;

let compiled = false;

function mix(args, input) {
  const result = spawnSync('mix', args, {
    cwd: root,
    encoding: 'utf8',
    env: { ...process.env, MIX_ENV: 'test' },
    input: input ?? '',
    maxBuffer: 16 * 1024 * 1024,
  });
  const output = `${result.stdout}${result.stderr}`;
  assert.equal(result.status, 0, `mix ${args.join(' ')} failed:\n${output}`);
  return result.stdout;
}

function runDriver(payload) {
  const stdout = mix(['run', '--no-compile', driver], JSON.stringify(payload));
  const line = stdout.split('\n').find((text) => text.startsWith('FINDINGS '));
  assert.ok(line, `the driver printed no findings:\n${stdout}`);
  return JSON.parse(line.slice('FINDINGS '.length));
}

function wrapBody(rawBody) {
  const body = rawBody.replace(/\\n/g, '\n');
  const indented = body.split('\n').map((l) => `    ${l}`).join('\n');
  return [
    'defmodule Demo.Paged do',
    '  alias Demo.Repo',
    '  import Ecto.Query',
    '',
    '  def run(q, n, limit, id, v, x, f) do',
    indented,
    '  end',
    'end',
    '',
  ].join('\n');
}

function runBodies(check, table, params) {
  const bodies = table.raw().flat();
  const runs = bodies.map((body, idx) => ({
    check,
    filename: `lib/demo/paged_${idx}.ex`,
    source: wrapBody(body),
    params,
  }));
  const { findings } = runDriver({ runs, docs: [] });
  return bodies.map((body, idx) => ({ body, findings: findings[idx] }));
}

Given(`${slug}: the checks are compiled`, () => {
  if (!compiled) {
    mix(['compile']);
    compiled = true;
  }
});

Then(`${slug}: {string} gives no finding for each body:`, (check, table) => {
  const wrong = runBodies(check, table, {}).filter(({ findings }) => findings.length !== 0);
  assert.deepEqual(wrong, [], `${check} unexpectedly reported bodies`);
});

Then(`${slug}: {string} gives one finding for each body:`, (check, table) => {
  const wrong = runBodies(check, table, {}).filter(({ findings }) => findings.length !== 1);
  assert.deepEqual(wrong, [], `${check} did not report exactly one finding per body`);
});

Then(`${slug}: {string} with default parameters gives one finding for each body:`, (check, table) => {
  const wrong = runBodies(check, table, {}).filter(({ findings }) => findings.length !== 1);
  assert.deepEqual(wrong, [], `${check} did not report exactly one finding per body`);
});

Then(`${slug}: {string} with unique_groups of post_id and version as atoms gives no finding for each body:`, (check, table) => {
  const params = { unique_groups_atoms: [['post_id', 'version']] };
  const wrong = runBodies(check, table, params).filter(({ findings }) => findings.length !== 0);
  assert.deepEqual(wrong, [], `${check} unexpectedly reported bodies with atom unique_groups`);
});

Then(`${slug}: {string} with unique_groups of post_id and version as strings gives no finding for each body:`, (check, table) => {
  const params = { unique_groups: [['post_id', 'version']] };
  const wrong = runBodies(check, table, params).filter(({ findings }) => findings.length !== 0);
  assert.deepEqual(wrong, [], `${check} unexpectedly reported bodies with string unique_groups`);
});

Then(`${slug}: {string} with unique_groups of post_id and version as atoms gives one finding for each body:`, (check, table) => {
  const params = { unique_groups_atoms: [['post_id', 'version']] };
  const wrong = runBodies(check, table, params).filter(({ findings }) => findings.length !== 1);
  assert.deepEqual(wrong, [], `${check} did not report exactly one finding per body with unique_groups`);
});

Then(`${slug}: on a module whose Enum.each calls a recursive paged helper, {string} gives one finding and {string} gives none`, (loopCheck, trimCheck) => {
  const source = [
    'defmodule Demo.Sync do',
    '  alias Demo.Repo',
    '  import Ecto.Query',
    '',
    '  def sync(accounts, limit) do',
    '    Enum.each(accounts, fn account ->',
    '      fetch_page(account.id, 0, limit)',
    '    end)',
    '  end',
    '',
    '  defp fetch_page(account_id, offset, limit) do',
    '    rows = Repo.all(from(p in Post, where: p.account_id == ^account_id, order_by: p.id, limit: ^(limit + 1), offset: ^offset))',
    '    page = Enum.take(rows, limit)',
    '    if length(rows) > limit, do: fetch_page(account_id, offset + limit, limit), else: page',
    '  end',
    'end',
    '',
  ].join('\n');

  const { findings } = runDriver({
    runs: [
      { check: loopCheck, filename: 'lib/demo/sync.ex', source, params: {} },
      { check: trimCheck, filename: 'lib/demo/sync.ex', source, params: {} },
    ],
    docs: [],
  });

  assert.equal(findings[0].length, 1, `${loopCheck} findings: ${JSON.stringify(findings[0])}`);
  assert.equal(findings[1].length, 0, `${trimCheck} findings: ${JSON.stringify(findings[1])}`);
});

function assertContains(text, table, place) {
  const missing = table.raw().flat().filter((part) => !text.includes(part));
  assert.deepEqual(missing, [], `missing from ${place}:\n${text}`);
}

Then(`${slug}: the module documentation of {string} contains each of:`, (check, table) => {
  const { docs } = runDriver({ runs: [], docs: [check] });
  assertContains(docs[check], table, `the module documentation of ${check}`);
});

Then(`${slug}: the {word} cell of {string} in {string} contains each of:`, (column, check, path, table) => {
  const rows = readFileSync(join(root, path), 'utf8')
    .split('\n')
    .filter((line) => line.startsWith(`| \`${check}\` |`));
  assert.equal(rows.length, 1, `rows for ${check} in ${path}`);
  const cells = rows[0].split(/(?<!\\)\|/).slice(1, -1).map((cell) => cell.trim());
  assert.equal(cells.length, 4, `cells in the row: ${rows[0]}`);
  assertContains(cells[{ behavior: 1, parameters: 3 }[column]], table, `the ${column} cell of ${check}`);
});

Then(`${slug}: {string} above the heading {string} contains each of:`, (path, heading, table) => {
  const text = readFileSync(join(root, path), 'utf8');
  const end = text.indexOf(`\n${heading}`);
  assert.ok(end > 0, `no heading ${heading} in ${path}`);
  assertContains(text.slice(0, end), table, `${path} above ${heading}`);
});
