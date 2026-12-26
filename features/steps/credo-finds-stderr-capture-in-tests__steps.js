const { Given, Then, setDefaultTimeout } = require('@cucumber/cucumber');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');

setDefaultTimeout(115000);

const root = process.cwd();
const slug = 'credo-finds-stderr-capture-in-tests';
const driver = `features/steps/${slug}__driver/check.exs`;
const check = 'KogenCredo.Check.Warning.TestCapturesStderr';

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

function drive(payload) {
  const stdout = mix(['run', '--no-compile', driver], JSON.stringify(payload));
  const line = stdout.split('\n').find((text) => text.startsWith('RESULT '));
  assert.ok(line, `the driver printed no result:\n${stdout}`);
  return JSON.parse(line.slice('RESULT '.length));
}

function findingsOfAll(runs) {
  return drive({ runs, about: false, check_no_atom: false }).results.map((result) => result.findings);
}

function findingsOf({ file, source }) {
  return findingsOfAll([{ file, source }])[0];
}

const read = (path) => readFileSync(join(root, path), 'utf8');

const missingFrom = (text, parts) => parts.filter((part) => !text.includes(part));

function assertCaptures(file, source, found, rows) {
  const lines = source.split('\n');
  const left = found.map((finding) => ({ ...finding, code: lines[finding.line - 1].trim() }));
  const shown = JSON.stringify(left, null, 2);
  for (const { code, call, device } of rows) {
    const index = left.findIndex(
      (f) => f.code === code && f.message.includes(call) && f.message.includes(device),
    );
    assert.ok(index >= 0, `no finding on "${code}" naming ${call} and ${device}\nfindings: ${shown}`);
    assert.equal(left[index].file, file, `wrong file in: ${shown}`);
    left.splice(index, 1);
  }
  assert.deepEqual(left, [], `unexpected findings: ${JSON.stringify(left, null, 2)}`);
}

Given(`${slug}: the package is compiled`, () => {
  mix(['compile']);
});

Given(`${slug}: the file {string}:`, function (file, source) {
  this.file = file;
  this.source = `${source}\n`;
});

Then(`${slug}: the check reports these captures and no other:`, function (table) {
  assertCaptures(this.file, this.source, findingsOf(this), table.hashes());
});

Then(`${slug}: the check reports nothing`, function () {
  assertCaptures(this.file, this.source, findingsOf(this), []);
});

Then(`${slug}: every finding message contains each of:`, function (table) {
  const found = findingsOf(this);
  assert.ok(found.length > 0, 'expected at least one finding');
  const parts = table.raw().flat();
  for (const finding of found) {
    assert.deepEqual(missingFrom(finding.message, parts), [], `missing from: ${finding.message}`);
  }
});

Then(`${slug}: the same source is reported or not by its file name:`, function (table) {
  const rows = table.hashes();
  const findings = findingsOfAll(rows.map(({ file }) => ({ file, source: this.source })));
  assert.deepEqual(
    rows.map(({ file }, index) => ({ file, findings: String(findings[index].length) })),
    rows,
  );
});

Then(`${slug}: analyzing uncompiled module names creates no atoms`, () => {
  const { no_atom_ok } = drive({ runs: [], about: false, check_no_atom: true });
  assert.equal(no_atom_ok, true, 'analyzing uncompiled module names created atoms');
});

Then(
  `${slug}: the check has category {string}, base priority {string}, no parameters and non-empty documentation`,
  (category, priority) => {
    const { about } = drive({ runs: [], about: true, check_no_atom: false });
    assert.equal(about.category, category);
    assert.equal(about.priority, priority);
    assert.deepEqual(about.param_defaults, []);
    assert.ok(about.documentation.trim().length > 0, 'expected non-empty documentation');
  },
);

Then(`${slug}: {string} contains {string}`, (path, text) => {
  assert.ok(read(path).includes(text), `${path} does not contain: ${text}`);
});

Then(
  `${slug}: {string} lists the check in alphabetical order with {string} and {string}`,
  (path, priority, params) => {
    const rows = read(path)
      .split('\n')
      .filter((line) => line.startsWith('| `KogenCredo.Check.'));
    const names = rows.map((line) => line.split('`')[1]);
    const index = names.indexOf(check);
    assert.ok(index >= 0, `no catalog row for ${check} in ${path}`);
    assert.deepEqual(names, [...names].sort(), `catalog rows in ${path} are not alphabetical`);
    assert.ok(rows[index].includes(`\`${priority}\``), `row missing priority ${priority}: ${rows[index]}`);
    assert.ok(rows[index].includes(`\`${params}\``), `row missing params ${params}: ${rows[index]}`);
  },
);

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
