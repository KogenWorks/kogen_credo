const { After, Given, When, Then, setDefaultTimeout } = require('@cucumber/cucumber');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { dirname, join } = require('node:path');

setDefaultTimeout(115000);

const root = process.cwd();
const slug = 'credo-finds-groups-of-one-module';
const driver = `features/steps/${slug}__driver/check.exs`;
const check = 'KogenCredo.Check.Warning.SingletonTestGroup';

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
const oneLine = (text) => text.replace(/\s+/g, ' ').toLowerCase();

function missingFrom(text, table) {
  return table.raw().flat().filter((part) => !oneLine(text).includes(oneLine(part)));
}

// One [file, text of the reported line] pair per finding, in file and line order.
function reportedLines(files, findings) {
  return [...findings]
    .sort((a, b) => a.file.localeCompare(b.file) || a.line - b.line)
    .map(({ file, line }) => [file, files[file].split('\n')[line - 1].trim()]);
}

function expectedLines(table) {
  return table
    .hashes()
    .map(({ file, line }) => [file, line])
    .sort((a, b) => a[0].localeCompare(b[0]));
}

function assertReported(files, params, expected) {
  const { findings: [found] } = drive([{ files, params }]);
  assert.deepEqual(reportedLines(files, found), expected, `findings: ${JSON.stringify(found)}`);
}

function testModule(name, lines) {
  const body = (lines || 'use ExUnit.Case, async: true').split('\n').map((line) => `  ${line}`).join('\n');
  return `defmodule Shop.${name} do\n${body}\n\n  test "ok" do\n    assert true\n  end\nend\n`;
}

After(function () {
  if (this.projectDir) rmSync(this.projectDir, { recursive: true, force: true });
});

Given(`${slug}: the package is compiled`, () => {
  mix(['compile']);
});

Given(`${slug}: the file {string}:`, function (path, source) {
  this.files = { ...this.files, [path]: `${source}\n` };
});

Then(`${slug}: the check without parameters reports these lines and no other:`, function (table) {
  assertReported(this.files, '', expectedLines(table));
});

Then(`${slug}: the check with {string} reports these lines and no other:`, function (params, table) {
  assertReported(this.files, params, expectedLines(table));
});

Then(`${slug}: the message of the finding in {string} contains each of:`, function (path, table) {
  const { findings: [found] } = drive([{ files: this.files, params: '' }]);
  const inFile = found.filter(({ file }) => file === path);
  assert.equal(inFile.length, 1, `findings: ${JSON.stringify(found)}`);
  assert.deepEqual(missingFrom(inFile[0].message, table), [], `missing from: ${inFile[0].message}`);
});

// Each row is a run of its own over two files, one module each; "findings" says which of the
// two has a finding.
Then(`${slug}: a first and a second test module give findings on these modules:`, (table) => {
  const rows = table.hashes();
  const runs = rows.map((row) => ({
    files: {
      'test/shop/first_test.exs': testModule('FirstTest', row.first),
      'test/shop/second_test.exs': testModule('SecondTest', row.second),
    },
    params: '',
  }));
  const { findings } = drive(runs);
  const actual = rows.map((row, index) => ({
    ...row,
    findings: findings[index]
      .map(({ file }) => (file.endsWith('first_test.exs') ? 'first' : 'second'))
      .sort()
      .join(' ') || 'none',
  }));
  assert.deepEqual(actual, rows, `findings: ${JSON.stringify(findings)}`);
});

Then(`${slug}: the check runs on all files and has the category {string}`, (category) => {
  const { about } = drive([], true);
  assert.equal(about.run_on_all, true, 'run_on_all? is not true');
  assert.equal(about.category, category);
});

Then(`${slug}: the documentation of the check contains each of:`, (table) => {
  const { about } = drive([], true);
  assert.deepEqual(missingFrom(about.documentation, table), [], 'missing from the documentation of the check');
});

When(`${slug}: Credo runs on a project of these files with only the check enabled`, function () {
  const dir = mkdtempSync(join(tmpdir(), 'kogen-credo-group-'));
  this.projectDir = dir;
  const config = `%{configs: [%{name: "default", strict: true, files: %{included: ["test/"], excluded: []},
  checks: %{enabled: [{${check}, []}], disabled: []}}]}
`;
  for (const [path, source] of Object.entries({ ...this.files, '.credo.exs': config })) {
    mkdirSync(dirname(join(dir, path)), { recursive: true });
    writeFileSync(join(dir, path), source);
  }
  const stdout = mix([
    'credo', '--working-dir', dir, '--config-file', join(dir, '.credo.exs'),
    '--strict', '--format', 'json', '--mute-exit-status',
  ]);
  const start = stdout.indexOf('{');
  assert.ok(start >= 0, `mix credo printed no JSON:\n${stdout}`);
  this.issues = JSON.parse(stdout.slice(start)).issues;
});

Then(`${slug}: Credo reports these lines and no other:`, function (table) {
  const paths = Object.keys(this.files);
  const findings = this.issues.map((issue) => {
    assert.equal(issue.check, check, `another check reported: ${JSON.stringify(issue)}`);
    const file = paths.find((path) => issue.filename === path || issue.filename.endsWith(`/${path}`));
    assert.ok(file, `a finding in an unknown file: ${JSON.stringify(issue)}`);
    return { file, line: issue.line_no };
  });
  assert.deepEqual(reportedLines(this.files, findings), expectedLines(table), JSON.stringify(this.issues));
});

Then(`${slug}: {string} contains {string}`, (path, text) => {
  assert.ok(read(path).includes(text), `${path} does not contain: ${text}`);
});

Then(`${slug}: the row of the check in {string} contains each of:`, (path, table) => {
  const row = read(path).split('\n').find((line) => line.startsWith(`| \`${check}\` |`));
  assert.ok(row, `no row of the check in ${path}`);
  assert.deepEqual(missingFrom(row, table), [], `missing from the row in ${path}`);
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
