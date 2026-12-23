const { Given, Then, setDefaultTimeout } = require('@cucumber/cucumber');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');

setDefaultTimeout(115000);

const root = process.cwd();
const slug = 'credo-reports-only-rescues-that-lose-the-error';
const driver = `features/steps/${slug}__driver/check.exs`;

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

function runCheck(files, reportKeptErrors) {
  const input = JSON.stringify({ files, report_kept_errors: reportKeptErrors });
  const stdout = mix(['run', '--no-compile', driver], input);
  const line = stdout.split('\n').find((text) => text.startsWith('FINDINGS '));
  assert.ok(line, `the driver printed no findings:\n${stdout}`);
  return JSON.parse(line.slice('FINDINGS '.length));
}

// `rescue e -> {:error, e}` becomes the rescue section of a function; the clause starts on line 5.
const clauseLine = 5;

function fileWith(clause) {
  const [, kind, rest] = clause.match(/^(rescue|catch) ([^]*)$/);
  const lines = ['defmodule A do', '  def f do', '    work()', `  ${kind}`, `    ${rest}`, '  end', 'end'];
  return { filename: 'lib/app/a.ex', source: `${lines.join('\n')}\n` };
}

// Runs the check once on one file per clause.
function findingsOf(clauses, reportKeptErrors) {
  const { findings } = runCheck(clauses.map(fileWith), reportKeptErrors);
  return clauses.map((clause, index) => ({ clause, findings: findings[index] }));
}

// Every clause must give one finding on its line, and its message must satisfy `accepts`.
function assertOneFindingEach(results, accepts) {
  const wrong = results.filter(({ clause, findings }) => (
    findings.length !== 1 || findings[0].line !== clauseLine || !accepts(findings[0].message, clause)
  ));
  assert.deepEqual(wrong, [], 'clauses without exactly the expected finding');
}

const kindOf = (clause) => clause.split(' ')[0];

Given(`${slug}: the check is compiled`, () => {
  mix(['compile']);
});

Then(`${slug}: with default parameters none of these clauses gives a finding:`, (table) => {
  const wrong = findingsOf(table.raw().flat(), false).filter(({ findings }) => findings.length > 0);
  assert.deepEqual(wrong, [], 'clauses with a finding');
});

Then(`${slug}: with default parameters each of these clauses gives one finding, starting with Broad and the section name in backticks and saying {string}:`, (loss, table) => {
  assertOneFindingEach(findingsOf(table.raw().flat(), false), (message, clause) => (
    message.startsWith(`Broad \`${kindOf(clause)}\``) && message.includes(loss)
  ));
});

Then(`${slug}: with report_kept_errors: true each of these clauses gives one finding with today's message, {string} after Broad and the section name in backticks:`, (rest, table) => {
  assertOneFindingEach(findingsOf(table.raw().flat(), true), (message, clause) => (
    message === `Broad \`${kindOf(clause)}\` ${rest}`
  ));
});

Then(`${slug}: with report_kept_errors: true each of these clauses gives one finding saying {string}:`, (loss, table) => {
  assertOneFindingEach(findingsOf(table.raw().flat(), true), (message) => message.includes(loss));
});

Then(`${slug}: with report_kept_errors: true none of these clauses gives a finding:`, (table) => {
  const wrong = findingsOf(table.raw().flat(), true).filter(({ findings }) => findings.length > 0);
  assert.deepEqual(wrong, [], 'clauses with a finding');
});

function assertContains(text, table, place) {
  const missing = table.raw().flat().filter((part) => !text.includes(part));
  assert.deepEqual(missing, [], `missing from ${place}:\n${text}`);
}

Then(`${slug}: the module documentation contains each of:`, (table) => {
  assertContains(runCheck([], false).moduledoc, table, 'the module documentation');
});

Then(`${slug}: the {word} cell of {string} in {string} contains each of:`, (column, check, path, table) => {
  const rows = readFileSync(join(root, path), 'utf8')
    .split('\n')
    .filter((line) => line.startsWith(`| \`${check}\` |`));
  assert.equal(rows.length, 1, `rows for ${check} in ${path}`);
  // A pipe inside a Markdown table cell is written \|.
  const cells = rows[0].split(/(?<!\\)\|/).slice(1, -1).map((cell) => cell.trim());
  assert.equal(cells.length, 4, `cells in the row: ${rows[0]}`);
  assertContains(cells[{ behavior: 1, parameters: 3 }[column]], table, `the ${column} cell`);
});

Then(`${slug}: {string} above the heading {string} contains each of:`, (path, heading, table) => {
  const text = readFileSync(join(root, path), 'utf8');
  const end = text.indexOf(`\n${heading}`);
  assert.ok(end > 0, `no heading ${heading} in ${path}`);
  assertContains(text.slice(0, end), table, `${path} above ${heading}`);
});
