const { Given, Then, setDefaultTimeout } = require('@cucumber/cucumber');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');

setDefaultTimeout(115000);

const root = process.cwd();
const slug = 'tests-that-start-programs';
const driver = `features/steps/${slug}__driver/check.exs`;
const check = 'KogenCredo.Check.Warning.TestStartsOsProcess';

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

const missingFrom = (text, parts) => parts.filter((part) => !text.includes(part));

function findingsOf({ file, source, startCalls }) {
  const { findings: [found] } = drive([{ file, source, start_calls: startCalls }]);
  return found;
}

// Each row names one finding: the trimmed source line it is on and a text its message holds.
function assertStarts(file, source, found, rows) {
  const lines = source.split('\n');
  const left = found.map((finding) => ({ ...finding, code: lines[finding.line - 1].trim() }));
  const shown = JSON.stringify(left, null, 2);
  for (const { code, started } of rows) {
    const index = left.findIndex((f) => f.code === code && f.message.includes(started));
    assert.ok(index >= 0, `no finding on "${code}" naming ${started}\nfindings: ${shown}`);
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

Then(`${slug}: the check reports these starts and no other:`, function (table) {
  assertStarts(this.file, this.source, findingsOf(this), table.hashes());
});

Then(`${slug}: the check reports nothing`, function () {
  assertStarts(this.file, this.source, findingsOf(this), []);
});

Then(`${slug}: without the setting start_calls the check reports nothing`, function () {
  const { file, source } = this;
  assertStarts(file, source, findingsOf({ file, source, startCalls: null }), []);
});

Then(`${slug}: every finding is on the line {string} and one names {string}`, function (code, name) {
  const found = findingsOf(this);
  const lines = this.source.split('\n');
  const shown = JSON.stringify(found, null, 2);
  assert.ok(found.length > 0, 'expected at least one finding');
  assert.deepEqual(
    found.filter((finding) => lines[finding.line - 1].trim() !== code),
    [],
    `findings on other lines: ${shown}`,
  );
  assert.ok(found.some((finding) => finding.message.includes(name)), `no finding names ${name}: ${shown}`);
});

Then(`${slug}: every finding message contains each of:`, function (table) {
  const found = findingsOf(this);
  assert.ok(found.length > 0, 'expected at least one finding');
  for (const finding of found) {
    assert.deepEqual(missingFrom(finding.message, table.raw().flat()), [], `missing from: ${finding.message}`);
  }
});

Then(`${slug}: the same source is reported or not by its file name:`, function (table) {
  const rows = table.hashes();
  const { findings } = drive(rows.map(({ file }) => ({ file, source: this.source, start_calls: null })));
  assert.deepEqual(
    rows.map(({ file }, index) => ({ file, findings: String(findings[index].length) })),
    rows,
  );
});

Then(
  `${slug}: with each of these reasons in place of REASON the check reports only the start on {string}:`,
  function (code, table) {
    const reasons = table.raw().flat();
    const sources = reasons.map((reason) => this.source.replaceAll('REASON', reason));
    const { findings } = drive(sources.map((source) => ({ file: this.file, source, start_calls: null })));
    const reported = sources.map((source, index) => ({
      reason: reasons[index],
      lines: findings[index].map(({ line }) => source.split('\n')[line - 1].trim()),
    }));
    assert.deepEqual(reported, reasons.map((reason) => ({ reason, lines: [code] })));
  },
);

Then(`${slug}: the check has the category {string} and its documentation contains each of:`, (category, table) => {
  const { about } = drive([], true);
  assert.equal(about.category, category);
  const text = about.documentation.replace(/\s+/g, ' ');
  assert.deepEqual(missingFrom(text, table.raw().flat()), [], `missing from: ${text}`);
});

Then(`${slug}: {string} has a row of the check`, (path) => {
  assert.ok(
    read(path).split('\n').some((line) => line.startsWith(`| \`${check}\` |`)),
    `no row of the check in ${path}`,
  );
});

Then(`${slug}: {string} contains {string}`, (path, text) => {
  assert.ok(read(path).includes(text), `${path} does not contain: ${text}`);
});

Then(`${slug}: {string} or {string} contains {string}`, (first, second, text) => {
  assert.ok(read(first).includes(text) || read(second).includes(text), `neither file contains: ${text}`);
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
