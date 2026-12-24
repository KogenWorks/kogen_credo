const { Given, Then, setDefaultTimeout } = require('@cucumber/cucumber');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');

setDefaultTimeout(115000);

const root = process.cwd();
const slug = 'unlisted-start-helper';
const driver = `features/steps/${slug}__driver/check.exs`;
const check = 'KogenCredo.Check.Warning.UnlistedStartHelper';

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

function drive(runs, about = false) {
  const stdout = mix(['run', '--no-compile', driver], JSON.stringify({ runs, about }));
  const line = stdout.split('\n').find((text) => text.startsWith('RESULT '));
  assert.ok(line, `the driver printed no result:\n${stdout}`);
  return JSON.parse(line.slice('RESULT '.length));
}

function findingsOfAll(runs) {
  return drive(runs).results.map((result) => {
    assert.equal(result.error, undefined, `the check raised ${result.error}`);
    return result.findings;
  });
}

function findingsOf({ file, source, startCalls }) {
  return findingsOfAll([{ file, source, start_calls: startCalls }])[0];
}

const read = (path) => readFileSync(join(root, path), 'utf8');

const missingFrom = (text, parts) => parts.filter((part) => !text.includes(part));

// Each row names one finding: the trimmed source line it is on and the full name its message holds.
function assertFunctions(file, source, found, rows) {
  const lines = source.split('\n');
  const left = found.map((finding) => ({ ...finding, code: lines[finding.line - 1].trim() }));
  const shown = JSON.stringify(left, null, 2);
  for (const { code, name } of rows) {
    const named = new RegExp(`${name.replace(/[.?]/g, '\\$&')}(?![A-Za-z0-9_?!])`);
    const index = left.findIndex((f) => f.code === code && named.test(f.message));
    assert.ok(index >= 0, `no finding on "${code}" naming ${name}\nfindings: ${shown}`);
    assert.equal(left[index].file, file, `wrong file in: ${shown}`);
    left.splice(index, 1);
  }
  assert.deepEqual(left, [], `findings nothing asks for: ${JSON.stringify(left, null, 2)}`);
}

Given(`${slug}: the package is compiled`, () => {
  mix(['compile']);
});

Given(`${slug}: the file {string}:`, function (file, source) {
  this.file = file;
  this.source = `${source}\n`;
  this.startCalls = null;
});

Given(`${slug}: the setting start_calls names {string}`, function (name) {
  this.startCalls = [name];
});

Then(`${slug}: the check reports these functions and no other:`, function (table) {
  assertFunctions(this.file, this.source, findingsOf(this), table.hashes());
});

Then(`${slug}: the check reports nothing`, function () {
  assertFunctions(this.file, this.source, findingsOf(this), []);
});

Then(`${slug}: every finding message contains each of:`, function (table) {
  const found = findingsOf(this);
  assert.ok(found.length > 0, 'expected at least one finding');
  for (const finding of found) {
    assert.deepEqual(missingFrom(finding.message, table.raw().flat()), [], `missing from: ${finding.message}`);
  }
});

Then(
  `${slug}: with the same start_calls TestStartsOsProcess reports only the line {string} of {string}:`,
  function (code, file, source) {
    const script = `
      %{"file" => file, "source" => source, "start_calls" => start_calls} =
        :stdio |> IO.read(:eof) |> Jason.decode!()

      source_file = Credo.SourceFile.parse(source, file)
      check = KogenCredo.Check.Warning.TestStartsOsProcess
      issues = Credo.Test.CheckRunner.run_check([source_file], check, start_calls: start_calls)
      IO.puts("RESULT " <> Jason.encode!(Enum.map(issues, & &1.line_no)))
    `;
    const input = JSON.stringify({ file, source: `${source}\n`, start_calls: this.startCalls });
    const stdout = mix(['run', '--no-compile', '-e', script], input);
    const line = stdout.split('\n').find((text) => text.startsWith('RESULT '));
    assert.ok(line, `the script printed no result:\n${stdout}`);
    const lines = source.split('\n');
    const reported = JSON.parse(line.slice('RESULT '.length)).map((number) => lines[number - 1].trim());
    assert.deepEqual(reported, [code]);
  },
);

Then(`${slug}: the same source is reported or not by its file name:`, function (table) {
  const rows = table.hashes();
  const findings = findingsOfAll(rows.map(({ file }) => ({ file, source: this.source, start_calls: null })));
  assert.deepEqual(
    rows.map(({ file }, index) => ({ file, findings: String(findings[index].length) })),
    rows,
  );
});

Then(`${slug}: with the bare string {string} as start_calls the check raises {string}`, function (value, error) {
  const { file, source } = this;
  const [result] = drive([{ file, source, start_calls: value }]).results;
  assert.equal(result.error, error, `a bare string as start_calls gave: ${JSON.stringify(result)}`);
});

Then(
  `${slug}: the check has the category {string}, the priority of TestStartsOsProcess and documentation containing each of:`,
  (category, table) => {
    const { about } = drive([], true);
    assert.equal(about.category, category);
    assert.equal(about.priority, about.sibling_priority);
    const text = about.documentation.replace(/\s+/g, ' ').toLowerCase();
    const parts = table.raw().flat().map((part) => part.toLowerCase());
    assert.deepEqual(missingFrom(text, parts), [], `missing from: ${text}`);
  },
);

Then(`${slug}: {string} has a row of the check`, (path) => {
  assert.ok(
    read(path).split('\n').some((line) => line.startsWith(`| \`${check}\` |`)),
    `no row of the check in ${path}`,
  );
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
