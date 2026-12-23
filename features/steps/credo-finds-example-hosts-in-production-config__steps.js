const { Given, When, Then, setDefaultTimeout } = require('@cucumber/cucumber');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');

setDefaultTimeout(115000);

const root = process.cwd();
const slug = 'credo-finds-example-hosts-in-production-config';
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

function runCheck(files) {
  const stdout = mix(['run', '--no-compile', driver], JSON.stringify({ files }));
  const line = stdout.split('\n').find((text) => text.startsWith('FINDINGS '));
  assert.ok(line, `the driver printed no findings:\n${stdout}`);
  return JSON.parse(line.slice('FINDINGS '.length));
}

// Where a line stands in the configuration file.
const places = {
  'outside any production block': (line) => ['import Config', '', line],
  'in the do block of if config_env() == :prod': (line) => [
    'import Config', '', 'if config_env() == :prod do', `  ${line}`, 'else', '  :ok', 'end',
  ],
  'in the else branch of if config_env() == :prod': (line) => [
    'import Config', '', 'if config_env() == :prod do', '  :ok', 'else', `  ${line}`, 'end',
  ],
  'in the :prod -> clause of case config_env()': (line) => [
    'import Config', '', 'case config_env() do', '  :prod ->', `    ${line}`, '', '  _ ->', '    :ok', 'end',
  ],
  'in the other clause of case config_env()': (line) => [
    'import Config', '', 'case config_env() do', '  :prod ->', '    :ok', '', '  _ ->', `    ${line}`, 'end',
  ],
};

// Runs the check on one file per case and compares every case at once: `expected` findings,
// each on the line that holds the default.
function assertFindings(cases) {
  const files = cases.map(({ filename, place, line }) => {
    assert.ok(places[place], `unknown place: ${place}`);
    return { filename, source: `${places[place](line).join('\n')}\n` };
  });
  const { findings } = runCheck(files);
  const describe = ({ filename, place, line }, lines) =>
    `${filename}, ${place}: ${line} => findings on lines [${lines.join(', ')}]`;
  const actual = cases.map((item, index) => describe(item, findings[index].map((issue) => issue.line)));
  const wanted = cases.map((item, index) => {
    const at = files[index].source.split('\n').findIndex((text) => text.trim() === item.line) + 1;
    return describe(item, Array(item.expected).fill(at));
  });
  assert.deepEqual(actual, wanted);
}

Given(`${slug}: the check is compiled`, () => {
  mix(['compile']);
});

Given(`${slug}: the file {string} contains:`, function (filename, source) {
  this.file = { filename, source: `${source}\n` };
});

When(`${slug}: the check reads the file`, function () {
  this.findings = runCheck([this.file]).findings[0];
});

Then(`${slug}: there is exactly one finding and it is on line {int}`, function (line) {
  assert.deepEqual(this.findings.map((issue) => issue.line), [line]);
});

Then(`${slug}: its message contains each of:`, function (table) {
  const { message } = this.findings[0];
  const missing = table.raw().flat().filter((text) => !message.includes(text));
  assert.deepEqual(missing, [], `missing from the message: ${message}`);
});

Then(`${slug}: it comes from {string} with severity {int} and base priority {string}`, function (check, severity, priority) {
  const issue = this.findings[0];
  assert.deepEqual(
    { check: issue.check, severity: issue.severity, priority: issue.base_priority },
    { check, severity, priority },
  );
});

Given(`${slug}: the lines:`, function (lines) {
  this.lines = lines.split('\n');
});

Then(`${slug}: the check gives this many findings for each line, on that line:`, function (table) {
  assertFindings(this.lines.flatMap((line) => table.hashes().map(({ file, place, findings }) => (
    { filename: file, place, line, expected: Number(findings) }
  ))));
});

Then(`${slug}: {string} in the do block of if config_env\\() == :prod gives this many findings for each default, as second argument and after ||:`, (filename, table) => {
  const place = 'in the do block of if config_env() == :prod';
  assertFindings(table.hashes().flatMap(({ default: value, findings }) => [
    `host = System.get_env("PHX_HOST", "${value}")`,
    `host = System.get_env("PHX_HOST") || "${value}"`,
  ].map((line) => ({ filename, place, line, expected: Number(findings) }))));
});

Then(`${slug}: the module documentation contains each of:`, function (table) {
  const { moduledoc } = runCheck([]);
  const missing = table.raw().flat().filter((text) => !moduledoc.includes(text));
  assert.deepEqual(missing, [], `missing from the module documentation:\n${moduledoc}`);
});

Then(`${slug}: the behavior cell of {string} in {string} contains each of:`, (check, path, table) => {
  const rows = readFileSync(join(root, path), 'utf8')
    .split('\n')
    .filter((line) => line.startsWith(`| \`${check}\` |`));
  assert.equal(rows.length, 1, `rows for ${check} in ${path}`);
  // A pipe inside a Markdown table cell is written \|.
  const cells = rows[0].split(/(?<!\\)\|/).slice(1, -1).map((cell) => cell.replaceAll('\\|', '|').trim());
  assert.equal(cells.length, 4, `cells in the row: ${rows[0]}`);
  const missing = table.raw().flat().filter((text) => !cells[1].includes(text));
  assert.deepEqual(missing, [], `missing from the behavior cell: ${cells[1]}`);
});

Then(`${slug}: {string} above the heading {string} contains each of:`, (path, heading, table) => {
  const text = readFileSync(join(root, path), 'utf8');
  const end = text.indexOf(`\n${heading}`);
  assert.ok(end > 0, `no heading ${heading} in ${path}`);
  const newer = text.slice(0, end);
  const missing = table.raw().flat().filter((part) => !newer.includes(part));
  assert.deepEqual(missing, [], `missing above ${heading}: ${newer}`);
});
