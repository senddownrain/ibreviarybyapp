// Chrome acceptance of the V1 transport. LOCAL ONLY: serves the harness
// build and the G1 fixture from loopback; any other origin is blocked.
//
//   flutter build web --profile -t tool/content_release_v1/chrome/harness.dart \
//     --dart-define=CONTENT_DELIVERY_MODE=release-v1 \
//     --dart-define=CONTENT_RELEASE_V1_ROOT=http://127.0.0.1:8391/content-release/v1/ \
//     --no-web-resources-cdn -o <build>
//   PLAYWRIGHT_CORE=<dir of playwright-core> node tool/content_release_v1/chrome/run.mjs <build> <report.json>
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { cpSync, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';

const { chromium } = createRequire(import.meta.url)(path.resolve(process.env.PLAYWRIGHT_CORE ?? 'playwright-core'));
const [build, reportFile] = process.argv.slice(2);
const chain = path.resolve('test/fixtures/content_release_v1/g1/coverage-v1/profile-a');
const base = '/content-release/v1/';
const ORIGIN = 'http://127.0.0.1:8391';

const cdn = { seq: 1, offline: false, fault: null, log: [] };
const types = { '.js': 'text/javascript', '.json': 'application/json', '.html': 'text/html', '.wasm': 'application/wasm' };
const server = createServer((req, res) => {
  const url = new URL(req.url, ORIGIN);
  if (url.pathname.startsWith(base)) {
    const name = url.pathname.slice(base.length);
    cdn.log.push(name);
    if (cdn.offline) return req.socket.destroy();
    const file = name === 'current.json'
      ? `${chain}/states/${cdn.seq}${base}current.json`
      : `${chain}/hosting${base}${name}`;
    if (!existsSync(file)) return res.writeHead(404).end();
    let body = readFileSync(file);
    let type = 'application/json; charset=utf-8';
    if (cdn.fault && name.startsWith('objects/')) {
      if (cdn.fault === 'flip') { body = Buffer.from(body); body[body.length >> 1] ^= 1; }
      if (cdn.fault === 'truncate') body = body.subarray(0, body.length - 1);
      if (cdn.fault === 'html') { body = Buffer.from('<!doctype html>'); type = 'text/html'; }
      if (cdn.fault === '404') return res.writeHead(404).end();
      if (cdn.fault === 'redirect') return res.writeHead(302, { location: `${ORIGIN}/elsewhere.json` }).end();
    }
    return res.writeHead(200, { 'content-type': type, 'cache-control': 'no-store' }).end(body);
  }
  const file = path.join(build, url.pathname === '/' ? 'index.html' : decodeURIComponent(url.pathname));
  if (!file.startsWith(path.resolve(build)) || !existsSync(file)) return res.writeHead(404).end();
  res.writeHead(200, { 'content-type': types[path.extname(file)] ?? 'application/octet-stream' }).end(readFileSync(file));
});
await new Promise((resolve) => server.listen(8391, '127.0.0.1', resolve));

const profiles = [];
const blocked = new Set();
const profile = (from) => {
  const dir = mkdtempSync(path.join(tmpdir(), 'v1-chrome-'));
  profiles.push(dir);
  if (from) cpSync(from, dir, { recursive: true });
  return dir;
};
let version = '';
async function open(dir) {
  const context = await chromium.launchPersistentContext(dir, { channel: 'chrome', headless: true });
  version = context.browser()?.version() ?? version;
  await context.route((url) => url.origin !== ORIGIN, (route) => {
    blocked.add(new URL(route.request().url()).origin);
    return route.abort();
  });
  const page = context.pages()[0] ?? await context.newPage();
  const load = async (target) => {
    await target.goto(ORIGIN);
    await target.waitForFunction(() => typeof globalThis.v1 === 'function', null, { timeout: 60000 });
  };
  await load(page);
  const on = (target) => async (step) => JSON.parse(await target.evaluate((name) => globalThis.v1(name), step));
  return { context, page, load, on, run: on(page), reload: () => load(page) };
}

const steps = [];
const failures = [];
function record(name, evidence, checks) {
  const failed = Object.entries(checks).filter(([, ok]) => !ok).map(([key]) => key);
  steps.push({ name, status: failed.length ? 'FAIL' : 'PASS', failed, evidence });
  if (failed.length) failures.push(name);
  console.log(failed.length ? 'FAIL' : 'PASS', name, failed.join(', '));
}
/** The visible records are exactly one generation: `seq`. */
const expected = (seq) => JSON.parse(readFileSync(`${chain}/expected/${seq}.json`, 'utf8'));
const pure = (state, seq) => state.ok?.releaseSeq === seq
  && state.ok.contentVersion === expected(seq).contentVersion
  && state.ok.effectiveVersion === expected(seq).contentVersion;
const user = (state) => state.ok?.fontScale === 1.3 && state.ok.localPrayer === 'Мая малітва' && state.ok.bundleSongs > 0;

try {
  const main = profile();
  let app = await open(main);
  const bundle = await app.run('state');
  record('bundle before any release', bundle, { v1Mode: bundle.ok?.mode === 'releaseV1', noGeneration: bundle.ok?.releaseSeq == null, hasDays: bundle.ok?.days > 300 });
  await app.run('seed-user');
  let update = await app.run('update');
  let state = await app.run('state');
  record('cold install N over the real bundle', { update, state, requests: cdn.log.length }, { installed: update.ok?.status === 'installed', oneGeneration: pure(state, 1), userData: user(state) });

  cdn.log.length = 0;
  await app.reload();
  update = await app.run('update');
  state = await app.run('state');
  record('reload: current, pointer request only', { update, log: [...cdn.log] }, { current: update.ok?.status === 'current', pointerOnly: cdn.log.join() === 'current.json', oneGeneration: pure(state, 1) });

  cdn.offline = true;
  await app.context.close();
  app = await open(main);
  state = await app.run('state');
  update = await app.run('update');
  const offlineCatalog = await app.run('catalog');
  record('CDN offline, browser restarted: N from IndexedDB', { state, update, offlineCatalog }, { oneGeneration: pure(state, 1), updateFails: update.code === 'transport', catalogFailsClosed: offlineCatalog.code === 'transport', userData: user(state) });
  cdn.offline = false;

  cdn.seq = 2;
  for (const [fault, code] of [['flip', 'sha'], ['truncate', 'bytes'], ['html', 'transport'], ['404', 'transport'], ['redirect', 'transport']]) {
    cdn.fault = fault;
    update = await app.run('update');
    state = await app.run('state');
    await app.reload();
    const after = await app.run('state');
    record(`N+1 objects broken (${fault}): N stays, also after reload`, { update, state }, { rejected: update.code === code, oneGeneration: pure(state, 1), afterReload: pure(after, 1), userData: user(after) });
  }
  cdn.fault = null;

  let catalog = await app.run('catalog');
  record('prayer catalogue and tag revision of one generation (N+1)', catalog, { seq: catalog.ok?.releaseSeq === 2, tag: catalog.ok?.tagRevision === (JSON.parse(readFileSync(`${chain}/hosting${base}${expected(2).manifest.path ?? `releases/2-${expected(2).manifest.sha256}.json`}`, 'utf8')).catalogTagRevision ?? 0), prayers: catalog.ok?.prayers.length > 0, tagRefs: catalog.ok?.tagRefs.length > 0 });
  state = await app.run('state');
  record('N+1 active after the catalogue refresh', state, { oneGeneration: pure(state, 2), userData: user(state) });

  const access = await app.run('access');
  state = await app.run('state');
  // Nothing private may have reached any IndexedDB store of the origin.
  const leaked = await app.page.evaluate(async () => {
    const marker = 'S7 synthetic private text';
    let records = 0, found = false;
    for (const { name } of await indexedDB.databases()) {
      const db = await new Promise((resolve, reject) => { const r = indexedDB.open(name); r.onsuccess = () => resolve(r.result); r.onerror = () => reject(r.error); });
      for (const store of db.objectStoreNames) {
        const rows = await new Promise((resolve, reject) => { const r = db.transaction(store).objectStore(store).getAll(); r.onsuccess = () => resolve(r.result); r.onerror = () => reject(r.error); });
        for (const row of rows) {
          records++;
          const text = row instanceof ArrayBuffer || ArrayBuffer.isView(row) ? new TextDecoder().decode(row) : JSON.stringify(row);
          if (text?.includes(marker)) found = true;
        }
      }
      db.close();
    }
    return { records, found };
  });
  record('Access Sets: grant, revocation; public and generation untouched', { access, leaked }, {
    grantedPrivate: access.ok?.grantedPrivate === true, revoked: access.ok?.registeredAfter === false && access.ok.privateAfter === false && access.ok.readerAfter === false,
    publicStays: access.ok?.publicAfter.length > 0, noPrivateOnDisk: leaked.records > 0 && !leaked.found, oneGeneration: pure(state, 2) });

  const interrupted = await app.run('ready');
  await app.reload();
  const recovered = await app.run('state');
  record('READY before the overlays: invisible, finished at restart', { interrupted, recovered }, { invisible: pure(interrupted, 2), completed: recovered.ok?.releaseSeq === 90 && recovered.ok.days === 1, userData: user(recovered) });
  await app.context.close();

  // A profile with N installed; every trial starts from its exact copy.
  cdn.seq = 1;
  const seed = profile();
  app = await open(seed);
  await app.run('seed-user');
  await app.run('update');
  await app.run('close');
  await app.context.close();

  let dir = profile(seed);
  app = await open(dir);
  const staged = await app.run('staged');
  await app.reload();
  const dropped = await app.run('state');
  record('staged without READY: dropped at restart', { staged, dropped }, { invisible: pure(staged, 1), dropped: pure(dropped, 1), userData: user(dropped) });
  await app.context.close();

  cdn.seq = 2;
  // Measure a complete activation on the same host and seeded profile.
  // A fixed subsecond sweep can miss the commit on slower Windows machines.
  const calibration = profile(seed);
  app = await open(calibration);
  const started = performance.now();
  const calibrated = await app.run('update');
  const duration = Math.ceil(performance.now() - started);
  if (calibrated.ok?.status !== 'installed') throw new Error('Could not calibrate activation');
  await app.context.close();
  rmSync(calibration, { recursive: true, force: true });

  const outcomes = { 1: 0, 2: 0, mixed: 0 };
  const trials = [];
  const delays = [
    0, 14, 28, 56, 112, 224,
    ...[0.35, 0.5, 0.65, 0.8, 0.95, 1, 1.1, 1.3, 1.65].map(factor => Math.round(duration * factor)),
    duration + 2_000,
  ];
  for (const delay of delays) {
    dir = profile(seed);
    app = await open(dir);
    await app.run('start-update');
    await new Promise((resolve) => setTimeout(resolve, delay));
    await app.page.close({ runBeforeUnload: false });
    await app.context.close();
    app = await open(dir);
    const after = await app.run('state');
    const seq = pure(after, 1) ? 1 : pure(after, 2) ? 2 : 'mixed';
    outcomes[seq]++;
    const retry = await app.run('update');
    const final = await app.run('state');
    trials.push({ delay, seq, userData: user(after), retry: retry.ok?.status ?? retry.code, final: pure(final, 2) });
    if (seq === 'mixed') trials.at(-1).state = after;
    await app.context.close();
    rmSync(dir, { recursive: true, force: true });
  }
  record(`page killed during N → N+1, ${delays.length} moments: whole N or whole N+1`, { calibrationMs: duration, outcomes, trials }, { neverMixed: outcomes.mixed === 0, bothSidesSeen: outcomes[1] > 0 && outcomes[2] > 0, userData: trials.every((t) => t.userData), retryCompletes: trials.every((t) => t.final) });

  dir = profile(seed);
  app = await open(dir);
  await app.run('update');
  cdn.seq = 3;
  cdn.log.length = 0;
  update = await app.run('update');
  state = await app.run('state');
  record('compensation N+2 from cached objects', { update, log: [...cdn.log] }, { installed: update.ok?.status === 'installed', noDownloads: update.ok?.downloaded === 0, oneGeneration: pure(state, 3) });
  cdn.seq = 2;
  update = await app.run('update');
  state = await app.run('state');
  record('older pointer ignored', { update }, { stale: update.ok?.status === 'stale', oneGeneration: pure(state, 3), userData: user(state) });
  await app.context.close();
} catch (error) {
  failures.push(String(error));
  console.error(error);
} finally {
  server.close();
  server.closeAllConnections();
  for (const dir of profiles) rmSync(dir, { recursive: true, force: true });
}
writeFileSync(reportFile, `${JSON.stringify({ scope: 'LOCAL ONLY, SYNTHETIC G1 fixture mybrev@163fc9b470af1ca09628929c8559aaf4fc199351', browser: version, blockedOrigins: [...blocked], steps, failures }, null, 2)}\n`);
console.log(failures.length ? `FAILED ${failures.length}` : 'ALL PASS', version);
process.exitCode = failures.length ? 1 : 0;
