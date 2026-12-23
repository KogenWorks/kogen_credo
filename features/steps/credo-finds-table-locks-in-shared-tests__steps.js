const { Given, Then, setDefaultTimeout } = require('@cucumber/cucumber');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');

setDefaultTimeout(115000);

const root = process.cwd();
const slug = 'credo-finds-table-locks-in-shared-tests';
const driver = `features/steps/${slug}__driver/check.exs`;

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

function testModule(useLine, call) {
  return `defmodule Shop.OrderTest do\n  ${useLine}\n\n  test "orders" do\n    ${call}\n  end\nend\n`;
}

function assertCounts(rows, runs) {
  const { findings } = drive(runs);
  assert.deepEqual(
    rows.map((row, index) => ({ ...row, findings: String(findings[index].length) })),
    rows,
    `findings: ${JSON.stringify(findings)}`,
  );
}

// Compares the text of the reported lines, in order, one entry per finding.
function assertReportedLines(source, params, expected) {
  const { findings: [found] } = drive([{ source, params }]);
  const lines = source.split('\n');
  assert.deepEqual(
    found.map(({ line }) => line).sort((a, b) => a - b).map((line) => lines[line - 1].trim()),
    expected,
    `findings: ${JSON.stringify(found)}`,
  );
}

Given(`${slug}: the package is compiled`, () => {
  mix(['compile']);
});

Given(`${slug}: the test file:`, function (source) {
  this.source = `${source}\n`;
});

Then(`${slug}: the check without parameters reports these lines and no other:`, function (table) {
  assertReportedLines(this.source, '', table.raw().flat());
});

Then(`${slug}: the check with {string} reports these lines and no other:`, function (params, table) {
  assertReportedLines(this.source, params, table.raw().flat());
});

Then(`${slug}: the check with {string} reports nothing`, function (params) {
  assertReportedLines(this.source, params, []);
});

Then(`${slug}: the message of the only finding contains each of:`, function (table) {
  const { findings: [found] } = drive([{ source: this.source, params: '' }]);
  assert.equal(found.length, 1, `findings: ${JSON.stringify(found)}`);
  assert.deepEqual(missingFrom(found[0].message, table), [], `missing from: ${found[0].message}`);
});

Then(`${slug}: a module with {string} whose test runs the call gives this many findings:`, (useLine, table) => {
  const rows = table.hashes();
  assertCounts(rows, rows.map((row) => ({ source: testModule(useLine, row.call), params: '' })));
});

Then(`${slug}: a module with the use line whose test runs {string} gives this many findings:`, (call, table) => {
  const rows = table.hashes();
  assertCounts(rows, rows.map((row) => (
    { source: testModule(row['use line'], call), params: row.parameters }
  )));
});

Then(`${slug}: the check has the category {string} and its documentation contains each of:`, (category, table) => {
  const { about } = drive([], true);
  assert.equal(about.category, category);
  assert.deepEqual(missingFrom(about.documentation, table), [], 'missing from the documentation of the check');
});

Then(`${slug}: the row of the check in {string} contains each of:`, (path, table) => {
  const row = read(path).split('\n').find((line) => line.startsWith('| `KogenCredo.Check.Warning.TableLockInAsync` |'));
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
