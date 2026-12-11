# C5 · Flutter Content Release V1 client — HANDOFF

Base `main` `619f5a03da6af84a9c7ed183d09eb5312f85f1ad` (includes B9 #184, B3 #189). Contract A1 #357 `bd1c04be`. Fixtures:
G1 final `senddownrain/mybrev@136eac8c9fd65589bdc7c0f7f315fe9243495a86` (same SHA as Web C4) and the A1 fixture of #362 `222a6663`.
Status: local candidate, **flag OFF by default** (legacy). No merge, deploy, store build or live read.

## What changed
- `lib/content/release_v1/`: strict UTF-8 + RFC 8785 round trip (ECMAScript numbers, UTF-16 key order, lone surrogates/duplicates/BOM rejected, depth 32), Codec 1 decode with the C3 round trip, lookup rebuilt and compared byte for byte, `recordHash`/digest/`contentVersion`, A1/C3 limits, profile A pinned.
- HTTPS source: one trusted root (`https://malitounik.by/content-release/v1/`, loopback HTTP only for tests), contract paths only, no redirects, HTTP 200 + `application/json` only, streamed limits, length + SHA-256 of decoded bytes before parse.
- Updater: `current.json` revalidated; older seq ignored, same seq with another SHA = conflict, higher seq installed without intermediate parents (compensation = new seq). `requires` checked before any object (newer reader → app release, nothing downloaded). Objects reused by SHA from a verified cache (Hive lazy box) or a SHA-pinned app seed (interface only; no seed ships). Protected prayers/categories reject the whole release.
- Activation through B9 `ContentStore.commit`: complete-collection overlay plan (`planReplaceAll`), generation marker staged with the entries and written by the same READY replay, switched in the same synchronous step. Interrupted READY → finished at restart; staged without READY → dropped. Fail-closed B9 paths unchanged (volatile box, journal, sanitizer guard via `ensureLoaded`).
- Both public routes in `CONTENT_DELIVERY_MODE=release-v1`: ContentUpdater V1 for the 13 collections, legacy patch path only for songs/compendium/compendiumMeta/novenaDefinitions; `FirebasePriestAccess.publicContent`/`publicPrayerTagRevision` from one V1 generation (no public Firestore list, no marker get). Access Sets V2, protected legacy paths, App Check for protected/non-V1 and the four B3 exceptions (legacy mode) unchanged.

## Tests (local, Flutter 3.41.4, macOS)
- `content_release_v1_codec_test` 22, `_updater_test` 11, `_routes_test` 5, `_g1_fixture_test` 37 + 3 skipped (alias-only: Flutter does not read the alias).
- JS/Dart byte parity: `tool/content_release_v1/parity_vectors.mjs` runs the unmodified #362 C1/C3 modules; vectors committed.
- G1: both chains (C1.2a synthetic, coverage-v1 profile A) N→N+1→N+2 equal expected records/manifest/contentVersion; N+2 downloads 0 objects; 35 negatives give reject / keep-previous / ignore / accept as G1 specifies.
- Regression: targeted B9/B3/priest/content suites 143/143; full suite — see PR.

## NOT TESTED
Android/iOS devices, emulators, simulators, APK/AAB/IPA (native = NOT TESTED); real network/CDN/Hosting headers and gzip from Hosting; Chrome run of the V1 path; profile B in the client; memory/time of a full real corpus install on a device; real beta smoke (no live requests made, LIVE_READS unchanged).

## Decisions for the owner
1. Unknown top-level manifest fields are ignored (A1 text), `requires` compared by bounds (reader ≤ 1, codecs ⊆ {1}, liturgyData ∈ {1}); C3 verifier is stricter (exact). Align with Web C4.
2. Client has no C2 per-field projection allowlist (C3 `projectRecord`/`validateDependencies`); it relies on hash/digest integrity, the trusted origin and the protected-prayer guard.
3. For V1 commits the calendar revision order is replaced by releaseSeq (a compensation may restore an older revision); `calendarUsesBaseline` uses the V1 calendar while a generation is active.
4. Overlay `v` = max(publishedAt, bundle version + 1): the published generation wins over an older bundle; a new bundle triggers a re-plan from cached objects.
5. Storage: verified objects are kept (current + previous generation) in addition to overlays. First install over the legacy bundle writes overlays for every document whose V1 projection differs from the bundle; a V1 seed bundle would avoid that (needs an approved release).
6. Rollback: build with the default flag; overlays carry legacy document hashes, so the legacy path continues from them.
