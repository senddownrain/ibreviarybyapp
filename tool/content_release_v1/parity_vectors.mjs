// Generates JS reference vectors for the Dart Content Release V1 reader.
//
//   node tool/content_release_v1/parity_vectors.mjs <mybrev checkout at the pinned SHA> > \
//     test/fixtures/content_release_v1/parity_vectors.json
//
// The JS side is the C1/C3 code itself (canonical.mjs, codec.mjs, lookup.mjs
// and builder digests), never a re-implementation. Inputs are carried in an
// unambiguous form: IEEE-754 bits for numbers, UTF-16 code units for strings.
import { execFileSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
import path from 'node:path';

const root = path.resolve(process.argv[2] ?? '.');
const load = (file) => import(pathToFileURL(path.join(root, file)).href);
const { canonical, sha256, digest } = await load('scripts/content/publisher/canonical.mjs');
const { encodeShard, decodeShard } = await load('scripts/content/release-builder/codec.mjs');
const { makeLookup } = await load('scripts/content/release-builder/lookup.mjs');
const { collectionDigest, contentVersion } = await load('scripts/content/release-builder/builder.mjs');
const { partitionOf } = await load('scripts/content/release-builder/format.mjs');

let sourceSha = 'unknown';
try {
  sourceSha = execFileSync('git', ['-C', root, 'rev-parse', 'HEAD'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
} catch { /* exported tree without .git: pass MYBREV_SHA */ }
sourceSha = process.env.MYBREV_SHA ?? sourceSha;

const bits = (value) => {
  const view = new DataView(new ArrayBuffer(8));
  view.setFloat64(0, value);
  return view.getBigUint64(0).toString(16).padStart(16, '0');
};
const units = (text) => Array.from({ length: text.length }, (_, i) => text.charCodeAt(i));
const hex = (text) => Buffer.from(text, 'utf8').toString('hex');

const numbers = [
  0, -0, 1, -1, 2, 10, 100, 1e20, 1e21 - 65536, 2 ** 53 - 1, -(2 ** 53 - 1),
  0.1, 0.2, 0.30000000000000004, 1 / 3, 2 / 3, 1.5, -1.5, 4.35, 1234.5678, 0.000001, 1e-7, 1.2e-7,
  123e-20, 5e-324, 2.2250738585072014e-308, 1.7976931348623157e308, 9.999999999999999e22,
  1e22 + 0.5, 1e21 + 1e5, 1.2345678901234568e20, 1.2345678901234568e21, 0.5e-6, 9.5e-7,
  295147905179352830000, 4.94e-322, 1e300, 1e-300, 333333333.33333329,
].filter((n) => Number.isFinite(n) && (!Number.isInteger(n) || Number.isSafeInteger(n)));
const rejectedNumbers = [2 ** 53, -(2 ** 53), 1e21, 1e300 * 10, 1.7976931348623157e308].filter((n) =>
  !Number.isFinite(n) || (Number.isInteger(n) && !Number.isSafeInteger(n)));

const strings = [
  '', 'a', '"', '\\', '/', '\b\f\n\r\t', '\u0000\u0001\u001f', '\u007f', '\u0080', '  ',
  '﻿', 'ў Ў і І ё', 'Хвала Айцу і Сыну', 'é vs é', '😀', 'a😀b', '￿',
  '<script>&amp;</script>', '\u0001not-a-ref', 'x'.repeat(31), 'y'.repeat(32),
];
const loneSurrogates = ['\ud800', '\udc00', 'a\ud83d', '\ude00b'];

const keyOrder = ['b', 'a', 'é', '\u0080', '😀', 'דּ', '10', '9', '_', 'A', 'aa', 'ab', '', 'ÿ', 'Ā', '__proto__'];
const keyObject = Object.fromEntries(keyOrder.map((key, index) => [key, index]));

const long = (tag) => `${tag}: ${'Глорыя Айцу і Сыну і Духу Святому. '.repeat(2)}`;
const shardRecords = {
  'day-02': { id: 'day-02', title: long('A'), parts: [long('B'), 'short', { nested: long('A'), n: 1.5 }], week: 2 },
  'day-01': { id: 'day-01', title: long('B'), empty: [], obj: {}, flag: true, none: null, ant: long('C') },
  '10': { id: '10', title: long('C'), unicode: '😀 ў', number: -0.25 },
  '9': { id: '9', title: long('A') },
};
const shardPacket = encodeShard('days', '00', Object.entries(shardRecords));
const shardText = canonical(shardPacket);
decodeShard(JSON.parse(shardText), canonical);

const lookupRecords = {
  days: new Map(Object.entries({
    'd-date': { id: 'd-date', _date: '25.12', _feast: 'christmas' },
    'd-period-num': { id: 'd-period-num', _periodType: 'ordinary', _periodWeekNumber: 3, _dayOfWeek: 0 },
    'd-period-str': { id: 'd-period-str', _periodType: 'lent', _periodWeekNumber: '2', _dayOfWeek: '5' },
    'd-partial': { id: 'd-partial', _date: '01.01', _periodType: 'christmas', _dayOfWeek: '3' },
    'd-retired': { id: 'd-retired', _obsolete: true, _date: '25.12', _feast: 'christmas', _periodType: 'lent', _periodWeekNumber: 2, _dayOfWeek: '5' },
    'd-kept': { id: 'd-kept', _obsolete: false, _date: '26.12' },
    'office-for-dead': { id: 'office-for-dead' },
  })),
  liturgicalProperTexts: new Map(Object.entries({
    'p-1': { id: 'p-1', _date: '08.12', _feast: 'ignored-for-proper' },
    'p-retired': { id: 'p-retired', _obsolete: true, _date: '08.12' },
  })),
  readings: new Map(Object.entries({
    'r-1': { id: 'r-1', _date: '25.12', _dayId: 'd-date', _dayIds: ['d-date', 'd-partial'] },
    'r-2': { id: 'r-2', _periodType: 'ordinary', _periodWeekNumber: null, _dayOfWeek: 0 },
    'r-3': { id: 'r-3', _feast: 'christmas', _dayId: null },
    'r-4': { id: 'r-4', _periodType: 'easter', _periodWeekNumber: 2, _dayOfWeek: 6, _dayIds: [] },
    'r-no-week': { id: 'r-no-week', _dayId: 'd-date', _periodType: 'lent', _dayOfWeek: 5 },
  })),
};
const lookupText = canonical(makeLookup(lookupRecords, canonical));
// Shapes C3 refuses; the message is C3's own.
const lookupRejected = [
  ['readings', { id: 'x', _obsolete: true, _date: '08.12' }],
  ['readings', { id: 'x', _periodType: 'lent', _dayOfWeek: 5 }],
  ['readings', { id: 'x', _date: '08.12', _periodType: 'lent', _periodWeekNumber: 2, _dayOfWeek: '5' }],
  ['days', { id: 'x', _date: '01.01', _periodType: 'christmas', _periodWeekNumber: 1, _dayOfWeek: '3' }],
  ['days', { id: 'x', _feast: 'f', _periodType: 'advent', _periodWeekNumber: 2, _dayOfWeek: 5 }],
  ['days', { id: 'x', _periodType: 'advent', _dayOfWeek: 5 }],
  ['days', { id: 'x' }],
  ['liturgicalProperTexts', { id: 'x' }],
].map(([collection, row]) => {
  try {
    makeLookup({ [collection]: new Map([[row.id, row]]) }, canonical);
  } catch (error) {
    return { collection, row, message: error.message };
  }
  throw new Error(`C3 accepts ${JSON.stringify(row)}`);
});

const digestRows = new Map(Object.entries(shardRecords));
const digestValue = collectionDigest(digestRows, digest);
const collections = { days: { digest: digestValue }, prayers: { digest: sha256('x') } };

const partitionIds = ['day-01', '25.12', 'ў', '😀', 'office-for-dead', 'a/b'.replace('/', '-')];

const out = {
  source: { repository: 'senddownrain/mybrev', sha: sourceSha, modules: [
    'scripts/content/publisher/canonical.mjs', 'scripts/content/release-builder/codec.mjs',
    'scripts/content/release-builder/lookup.mjs', 'scripts/content/release-builder/builder.mjs',
    'scripts/content/release-builder/format.mjs'] },
  numbers: numbers.map((n) => ({ bits: bits(n), canonical: canonical(n) })),
  rejectedNumbers: rejectedNumbers.map(bits),
  strings: strings.map((s) => ({ units: units(s), canonicalHex: hex(canonical(s)) })),
  loneSurrogates: loneSurrogates.map(units),
  keyOrder: { keys: keyOrder.map(units), canonicalHex: hex(canonical(keyObject)) },
  shard: { recordsJson: canonical(shardRecords), packetHex: hex(shardText), sha256: sha256(shardText) },
  lookup: { recordsJson: canonical(Object.fromEntries(Object.entries(lookupRecords)
    .map(([name, rows]) => [name, Object.fromEntries(rows)]))), lookupHex: hex(lookupText), sha256: sha256(lookupText), rejected: lookupRejected },
  digest: { recordsJson: canonical(shardRecords), collectionDigest: digestValue,
    recordHashes: Object.fromEntries([...digestRows].map(([id, row]) => [id, digest(row)])),
    contentVersionWithTags: contentVersion(collections, 7, digest),
    contentVersionWithoutTags: contentVersion(collections, undefined, digest),
    collections: Object.fromEntries(Object.entries(collections).map(([k, v]) => [k, v.digest])) },
  partitions: partitionIds.flatMap((id) => [0, 3, 4, 5, 6].map((b) => ({ id: units(id), bits: b,
    partition: partitionOf(id, b, sha256) }))),
};
process.stdout.write(`${JSON.stringify(out, null, 1)}\n`);
