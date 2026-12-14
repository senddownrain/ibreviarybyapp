// Local acceptance input only. Use the #370 Web checkout and put the
// resulting loopback fixture beside the verified projection, outside Git.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, realpathSync, writeFileSync } from 'node:fs';
import { dirname, isAbsolute, join, relative, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const [web, input] = process.argv.slice(2);
assert(web && input, 'Supply the #370 Web tree and verified-public-projection.json');
const source = realpathSync(input);
const workspace = realpathSync(process.cwd());
const relativeSource = relative(workspace, source);
assert(isAbsolute(relativeSource) || relativeSource.startsWith('..'), 'Keep the corpus outside Git');

const bytes = readFileSync(source);
assert.equal(createHash('sha256').update(bytes).digest('hex'),
  '1b9267917bda36d5d02b2d3f8b27c5618cb6293db0a5375f95e5347b5c0105e3');
const projection = JSON.parse(bytes);
assert.equal(projection.policyVersion, 'c2.1-4');
const parent = dirname(source);
const alias = JSON.parse(readFileSync(join(parent, 'v1-public-prayers-v1.json')));
const load = (name) => import(pathToFileURL(resolve(web, name)).href);
const [
  { packProjection }, { budget, objectPath, PROFILES, V1_HOSTING_PREFIX }, canonical,
  { validatePeriodDayIdentities }, { generateLiturgicalYear, resolveLiturgicalDate },
  { setCalendarDefinitions }, { planReadings }, { orderReadingsByPlan, readingQueriesOfPlan },
  { hasReadingDocumentContent, selectCalendarDayVariants },
] = await Promise.all([
  load('scripts/content/release-builder/builder.mjs'),
  load('scripts/content/release-builder/format.mjs'),
  load('scripts/content/publisher/canonical.mjs'),
  load('scripts/content/release-builder/lookup.mjs'),
  load('src/utils/ordo/index.js'),
  load('src/utils/ordo/definitions.js'),
  load('src/utils/ordo/runtime.js'),
  load('src/utils/ordo/readingsPlan.js'),
  load('src/utils/parsedReadingsIdentity.js'),
]);
const rows = new Map(Object.entries(projection.collections).map(([name, records]) =>
  [name, new Map(Object.entries(records))]));
validatePeriodDayIdentities(rows.get('days'));
const release = { releaseSeq: 1, parent: null, publishedAt: projection.publishedAt,
  catalogTagRevision: alias.tagRevision };
const packet = packProjection(Object.fromEntries(rows), release, PROFILES.A, canonical, budget(120_000));
const manifest = JSON.parse(packet.manifest);
assert.equal(canonical.sha256(packet.manifest),
  'd014907c0af3e86a710a40d66c2fee9186acdcd92746d4858aac37dc7df4a989');
assert.equal(manifest.contentVersion,
  '11d53edc48759ca00a57d76652ececc670c68c7bf15f3ffaba4c4de9cc971ac8');
const dir = join(parent, 'g3-profile-a');
mkdirSync(dir, { recursive: true });
function save(path, data) {
  const file = join(dir, path);
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, data);
}
save('content-release/v1/current.json', packet.pointer);
const hosted = (path) => path.startsWith(V1_HOSTING_PREFIX) ? path : V1_HOSTING_PREFIX + path;
save(hosted(packet.manifestPath), packet.manifest);
for (const [path, data] of Object.entries(packet.objects)) save(hosted(path), data);

const values = (name) => [...rows.get(name).values()];
const calendar = setCalendarDefinitions({
  celebrations: values('liturgicalCelebrations'),
  dioceseOverrides: values('liturgicalDioceseOverrides'),
  yearOverrides: values('liturgicalYearOverrides'),
});
assert.equal(calendar.celebrations.length, rows.get('liturgicalCelebrations').size);
const lookup = JSON.parse(packet.objects[objectPath(manifest.lookup.sha256)]);
const bySelector = new Map(lookup.entries.map(([selector, ids]) => [JSON.stringify(selector), ids]));
const readings = rows.get('readings');
const option = ({ id, rank, rankKind }) => [id, rank, rankKind];
const dates = {};
for (const diocese of ['minsk-mohilev', 'grodno', 'pinsk', 'vitebsk']) {
  const context = { diocese };
  const days = [
    ...generateLiturgicalYear(2026, context),
    ...['2024-02-29', '2027-02-10', '2028-04-16', '2031-11-02', '2050-12-31']
      .map(date => resolveLiturgicalDate(date, context)),
  ];
  dates[diocese] = Object.fromEntries(days.map(day => {
    const plan = planReadings(day);
    const ids = new Set();
    for (const { field, value } of readingQueriesOfPlan(plan)) {
      const { _periodType, _periodWeekNumber, _dayOfWeek } = value;
      const selector = field === 'period'
        ? ['readings', 'period', _periodType, _periodWeekNumber, _dayOfWeek]
        : ['readings', field.slice(1), value];
      for (const id of bySelector.get(JSON.stringify(selector)) ?? []) ids.add(id);
    }
    const docs = [...ids].sort().map(id => readings.get(id)).filter(hasReadingDocumentContent);
    const ordered = orderReadingsByPlan(plan, docs, { includeAlternatives: true, selectCalendarDayVariants });
    return [day.date, {
      options: [day.primary, ...day.alternatives].map(option),
      office: day.officeOptions.map(option),
      readings: ordered.map(doc => doc.id),
    }];
  }));
}
save('web-date-expectations.json', JSON.stringify(dates));
console.log(`Packaged profile A for local acceptance (${Object.keys(packet.objects).length} objects)`);
