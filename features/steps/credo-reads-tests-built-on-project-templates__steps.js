const { Given, Then, setDefaultTimeout } = require('@cucumber/cucumber');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');

setDefaultTimeout(115000);

const root = process.cwd();
const slug = 'credo-reads-tests-built-on-project-templates';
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

function drive(runs, docs) {
  const stdout = mix(['run', '--no-compile', driver], JSON.stringify({ runs, docs }));
  const line = stdout.split('\n').find((text) => text.startsWith('RESULT '));
  assert.ok(line, `the driver printed no result:\n${stdout}`);
  return JSON.parse(line.slice('RESULT '.length));
}

const read = (path) => readFileSync(join(root, path), 'utf8');

function testModule(name, useLine, statement) {
  return `defmodule ${name} do\n  ${useLine}\n\n  test "a" do\n    ${statement}\n  end\nend\n`;
}

// `"Shop.DataCase" => :ignore` becomes {"Shop.DataCase": "ignore"}; an empty cell declares nothing.
function templatesOf(cell) {
  if (cell === '') return {};
  const [, name, kind] = cell.match(/^"([\w.]+)" => :(\w+)$/);
  return { [name]: kind };
}

Given(`${slug}: the checks are compiled`, () => {
  mix(['compile']);
});

Given(`${slug}: the file {string}:`, function (filename, source) {
  this.files = [...(this.files ?? []), { filename, source: `${source}\n` }];
});

Then(`${slug}: {word} gives this many findings on a test module in {string}:`, (check, filename, table) => {
  const rows = table.hashes();
  const { findings } = drive(rows.map((row) => ({
    check,
    files: [{ filename, source: testModule('ShopTest', row['use line'], row.statement) }],
    case_templates: templatesOf(row.case_templates),
  })), []);
  assert.deepEqual(
    rows.map((row, index) => ({ ...row, findings: String(findings[index].length) })),
    rows,
    `${check} findings: ${JSON.stringify(findings)}`,
  );
});

Then(`${slug}: SharedResourceGroup reports these modules when ShopTest and CartTest both have the use line and set the OS variable SHOP_HOME:`, (table) => {
  const rows = table.hashes();
  const names = { 'test/cart_test.exs': 'CartTest', 'test/shop_test.exs': 'ShopTest' };
  const { findings } = drive(rows.map((row) => ({
    check: 'SharedResourceGroup',
    files: Object.entries(names).map(([filename, name]) => (
      { filename, source: testModule(name, row['use line'], 'System.put_env("SHOP_HOME", "home")') }
    )),
    case_templates: {},
  })), []);
  assert.deepEqual(
    rows.map((row, index) => (
      { ...row, reported: findings[index].map(({ filename }) => names[filename]).sort().join(', ') }
    )),
    rows,
    `SharedResourceGroup findings: ${JSON.stringify(findings)}`,
  );
});

// Every function is on one line, so the line of a finding names its function.
function assertFindingsInFunctions(files, probeCalls, table) {
  const { findings: [found] } = drive([
    { check: 'GlobalStateInAsync', files, case_templates: {}, probe_calls: probeCalls },
  ], []);
  const lines = files[0].source.split('\n');
  assert.deepEqual(
    found.map(({ line }) => lines[line - 1].match(/^ *def (\w+)/)?.[1] ?? lines[line - 1]).sort(),
    table.raw().flat().sort(),
    `GlobalStateInAsync findings: ${JSON.stringify(found)}`,
  );
}

Then(`${slug}: GlobalStateInAsync with probe_calls: [{string}] gives one finding in each of these functions and no other:`, function (call, table) {
  assertFindingsInFunctions(this.files, [call], table);
});

Then(`${slug}: GlobalStateInAsync without probe_calls gives one finding in each of these functions and no other:`, function (table) {
  assertFindingsInFunctions(this.files, null, table);
});

function reportedFiles(files, probeCalls) {
  const { findings: [found] } = drive([
    { check: 'SharedResourceGroup', files, case_templates: {}, probe_calls: probeCalls },
  ], []);
  return found.map(({ filename }) => filename).sort();
}

Then(`${slug}: SharedResourceGroup without probe_calls reports the files {string}`, function (filenames) {
  assert.deepEqual(reportedFiles(this.files, null), filenames.split(', '));
});

Then(`${slug}: SharedResourceGroup with probe_calls: [{string}] reports no file`, function (call) {
  assert.deepEqual(reportedFiles(this.files, [call]), []);
});

Then(`${slug}: the module documentation of each of these contains {string}:`, (text, table) => {
  const modules = table.raw().flat();
  const { docs } = drive([], modules);
  assert.deepEqual(modules.filter((_, index) => !docs[index].includes(text)), [], `modules whose documentation lacks ${text}`);
});

Then(`${slug}: each of these files contains {string}:`, (text, table) => {
  assert.deepEqual(table.raw().flat().filter((path) => !read(path).includes(text)), [], `files that lack ${text}`);
});

Then(`${slug}: {string} contains the whole text of {string}`, (copy, original) => {
  assert.ok(read(copy).includes(read(original)), `${copy} does not contain the text of ${original}`);
});

Then(`${slug}: the row of each of these checks in {string} contains {string}:`, (path, text, table) => {
  const lines = read(path).split('\n');
  const missing = table.raw().flat().filter((check) => (
    !lines.some((line) => line.startsWith(`| \`${check}\` |`) && line.includes(text))
  ));
  assert.deepEqual(missing, [], `checks whose row in ${path} lacks ${text}`);
});

Then(`${slug}: {string} above the heading {string} contains each of:`, (path, heading, table) => {
  const text = read(path);
  const end = text.indexOf(`\n${heading}`);
  assert.ok(end > 0, `no heading ${heading} in ${path}`);
  assert.deepEqual(table.raw().flat().filter((part) => !text.slice(0, end).includes(part)), [], `missing from ${path} above ${heading}`);
});
