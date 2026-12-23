const { Given, Then, setDefaultTimeout } = require('@cucumber/cucumber');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');

setDefaultTimeout(115000);

const root = process.cwd();
const slug = 'credo-finds-self-written-expectations';
const driver = `features/steps/${slug}__driver/check.exs`;
const check = 'KogenCredo.Check.Warning.SelfWrittenExpectation';

function mix(args, input) {
  const result = spawnSync('mix', args, {
    cwd: root,
    encoding: 'utf8',
    env: { ...process.env, MIX_ENV: 'test' },
    input: input ?? '',
    maxBuffer: 16 * 1024 * 1024,
  });
  assert.equal(result.status, 0, `mix ${args.join(' ')} failed:\n${result.stdout}${result.stderr}`);
  return result.stdout;
}

function drive(runs, docs = false) {
  const stdout = mix(['run', '--no-compile', driver], JSON.stringify({ runs, docs }));
  const line = stdout.split('\n').find((text) => text.startsWith('RESULT '));
  assert.ok(line, `the driver printed no result:\n${stdout}`);
  return JSON.parse(line.slice('RESULT '.length));
}

const read = (path) => readFileSync(join(root, path), 'utf8');

const missingFrom = (text, table) => table.raw().flat().filter((part) => !text.includes(part));

function findingsOf({ file, source }) {
  const { findings: [found] } = drive([{ file, source }]);
  return found;
}

function assertReportedLines(test, expected) {
  const found = findingsOf(test);
  const lines = test.source.split('\n');
  assert.deepEqual(
    found.map(({ line }) => line).sort((a, b) => a - b).map((line) => lines[line - 1].trim()),
    expected,
    `findings: ${JSON.stringify(found)}`,
  );
}

function assertCounts(rows, sources) {
  const { findings } = drive(sources.map((source) => ({ file: 'test/shop_test.exs', source })));
  assert.deepEqual(
    rows.map((row, index) => ({ ...row, findings: String(findings[index].length) })),
    rows,
    `findings: ${JSON.stringify(findings)}`,
  );
}

function testModule(code) {
  return [
    'defmodule Shop.ExpectationTest do',
    '  use ExUnit.Case, async: true',
    '',
    '  @wanted ~S\'{"flows":2,"asks_again":true}\'',
    '',
    '  test "checks", %{resp: resp} do',
    `    ${code}`,
    '  end',
    'end',
    '',
  ].join('\n');
}

Given(`${slug}: the package is compiled`, () => {
  mix(['compile']);
});

Given(`${slug}: the file {string}:`, function (file, source) {
  this.test = { file, source: `${source}\n` };
});

Then(`${slug}: the check reports these lines and no other:`, function (table) {
  assertReportedLines(this.test, table.raw().flat());
});

Then(`${slug}: the check reports nothing`, function () {
  assertReportedLines(this.test, []);
});

Then(`${slug}: every finding message contains each of:`, function (table) {
  const found = findingsOf(this.test);
  assert.ok(found.length > 0, 'expected at least one finding');
  for (const finding of found) {
    assert.deepEqual(
      missingFrom(finding.message, table),
      [],
      `missing from: ${finding.message}`,
    );
  }
});

Then(`${slug}: a test that runs the code gives this many findings:`, (table) => {
  const rows = table.hashes();
  assertCounts(rows, rows.map((row) => testModule(row.code)));
});

Then(`${slug}: the check has the category {string} and non-empty documentation`, (category) => {
  const { about } = drive([], true);
  assert.equal(about.category, category);
  assert.ok(typeof about.documentation === 'string' && about.documentation.trim().length > 0);
});

Then(`${slug}: the row of the check in {string} contains each of:`, (path, table) => {
  const row = read(path).split('\n').find((line) => line.startsWith(`| \`${check}\` |`));
  assert.ok(row, `no row of the check in ${path}`);
  assert.deepEqual(missingFrom(row, table), [], `missing from the row in ${path}`);
});

Then(`${slug}: {string} contains {string}`, (path, text) => {
  assert.ok(read(path).includes(text), `${path} does not contain: ${text}`);
});

Then(`${slug}: {string} contains the whole text of {string}`, (copy, original) => {
  assert.ok(read(copy).includes(read(original)), `${copy} does not contain the text of ${original}`);
});

Then(`${slug}: {string} between {string} and {string} contains {string}`, (path, from, to, text) => {
  const content = read(path);
  const start = content.indexOf(`\n${from}\n`);
  const end = content.indexOf(`\n${to}`);
  assert.ok(start >= 0 && end > start, `${path} lacks the headings ${from} and ${to} in this order`);
  assert.ok(content.slice(start, end).includes(text), `${path} between ${from} and ${to} does not contain: ${text}`);
});
