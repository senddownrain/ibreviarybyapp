#!/usr/bin/env node
/**
 * One command for the Web ↔ Flutter liturgical parity contract
 * (docs/liturgical-parity.md). Offline: the Web engine runs on the documents of
 * this app's bundle — no Firestore, no network.
 *
 *   node scripts/parity/run.mjs --web ../mybrev                 # regenerate + test
 *   node scripts/parity/run.mjs --web ../mybrev --no-test       # regenerate only
 *   …  --allow-unmerged-web   # Web branch not in origin/main yet (a Web PR)
 *   …  --flutter <path>       # flutter executable (default: `flutter`)
 *
 * It rewrites test/fixtures/{ordo_parity,lectionary_parity}.json.gz and
 * reading_choices_parity.json. Commit them only together with the change that
 * explains the difference.
 */
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import process from 'node:process';

export const PARITY_TESTS = Object.freeze([
  'test/golden_cases_test.dart',
  'test/ordo_parity_test.dart',
  'test/hours_parity_test.dart',
  'test/approved_office_parity_test.dart',
  'test/reading_references_parity_test.dart',
  'test/reading_choices_test.dart',
  'test/lectionary_parity_test.dart',
]);

const args = process.argv.slice(2);
const value = (key, fallback) => (args.includes(key) ? args[args.indexOf(key) + 1] : fallback);
if (!value('--web')) {
  console.error('Usage: node scripts/parity/run.mjs --web <mybrev checkout> [--no-test] [--allow-unmerged-web] [--flutter <exe>]');
  process.exit(2);
}
const root = path.resolve(import.meta.dirname, '../..');
const web = path.resolve(value('--web'));
const unmerged = args.includes('--allow-unmerged-web') ? ['--allow-unmerged-web'] : [];
const snapshot = fs.mkdtempSync(path.join(os.tmpdir(), 'parity-snapshot-'));
const run = (command, commandArgs, cwd = root) => execFileSync(command, commandArgs, { cwd, stdio: 'inherit' });
const fixture = (name) => path.join(root, 'test/fixtures', name);

try {
  run('node', ['scripts/bundle_to_snapshot.mjs', '--web', web, '--out', snapshot]);
  run('node', ['scripts/ordo/build-flutter-parity-fixture.mjs', '--snapshot', snapshot,
    '--from', '2025', '--to', '2035', '--out', fixture('ordo_parity.json.gz')], web);
  run('node', ['scripts/lectionary/build_parity_fixture.mjs', '--web', web, '--snapshot', snapshot,
    '--out', fixture('lectionary_parity.json.gz'), ...unmerged]);
  run('node', ['scripts/build_reading_choices_parity.mjs', '--web', web, ...unmerged]);
  if (!args.includes('--no-test')) run(value('--flutter', 'flutter'), ['test', ...PARITY_TESTS]);
} catch (error) {
  console.error(`\nParity failed: ${error.message.split('\n')[0]}`);
  console.error('Each mismatch above names the date, diocese, Web value and Flutter value. See docs/liturgical-parity.md.');
  process.exitCode = 1;
} finally {
  fs.rmSync(snapshot, { recursive: true, force: true });
}
