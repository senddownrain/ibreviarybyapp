// Opt-in local acceptance. The verified input and rebuilt wire artifacts
// are kept outside the workspace and served only on a temporary loopback port.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';
import 'package:mybrev_flutter/content/release_v1/lookup.dart';
import 'package:mybrev_flutter/content/release_v1/release_v1_updater.dart';
import 'package:mybrev_flutter/content/release_v1/verifier.dart';
import 'package:mybrev_flutter/ordo/engine.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/services/liturgical_content_service.dart';
import 'package:mybrev_flutter/services/parsed_readings_service.dart';

import 'support/release_v1_fixture_server.dart';

const _projectionSha =
    '1b9267917bda36d5d02b2d3f8b27c5618cb6293db0a5375f95e5347b5c0105e3';
const _contentVersion =
    '11d53edc48759ca00a57d76652ececc670c68c7bf15f3ffaba4c4de9cc971ac8';
const _manifestSha =
    'd014907c0af3e86a710a40d66c2fee9186acdcd92746d4858aac37dc7df4a989';
const _lookupSha =
    'eca63e7943de0826569fcc8e5e2671121d18394378f4d4aaad35462273ddbb92';

const _deferredPropers = {
  '01-09-bl-bronislawa-grodno',
  '02-08-our-lady-of-angels-grodno',
  '04-05-sv-florian-pinsk',
  '04-12-sv-barbara-grodno',
  '04-12-sv-barbara-pinsk',
  '05-07-our-lady-trakai-sanctuary',
  '08-06-sv-jadwiga-queen-grodno',
  '12-12-our-lady-guadalupe',
  '13-10-bl-honorat-kozminski-grodno',
  '13-10-bl-honorat-kozminski-pinsk',
  '13-11-five-martyred-brothers-grodno',
  '17-06-sv-albert-chmielowski-grodno',
  '17-08-sv-hyacinth-pinsk',
  '18-08-bl-sancja-szymkowiak-grodno',
  '18-11-bl-karolina-kozka-grodno',
  '19-11-bl-salomea-grodno',
  '20-07-bl-czeslaw-pinsk',
  '22-08-our-lady-lahishyn-pinsk',
  '23-01-bl-vincent-lewoniuk-companions-grodno',
  '24-05-our-lady-help-of-christians-grodno',
  '25-09-bl-ladislaus-gielniow-grodno',
  '25-11-bl-maria-jesus-good-shepherd-grodno',
  '26-03-sv-dismas-pinsk',
  '27-06-our-lady-perpetual-help-pinsk',
};

Map<String, dynamic> _readJson(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final path = Platform.environment['G3_VERIFIED_PROJECTION'];
  test(
    'verified profile A: full HTTP install and date/diocese parity',
    skip: path == null
        ? 'Set G3_VERIFIED_PROJECTION for local acceptance'
        : null,
    timeout: const Timeout(Duration(minutes: 8)),
    () async {
      final file = File(path!);
      expect(sha256Hex(file.readAsBytesSync()), _projectionSha);
      final source = file.parent.path;
      final packed = '$source/g3-profile-a';
      final receipt = _readJson('$source/corpus-comparison.json');
      final projection = (_readJson(path)['collections'] as Map)
          .cast<String, Map>()
          .map(
            (name, rows) => MapEntry(
              name,
              rows.cast<String, Map>().map(
                (id, row) => MapEntry(id, row.cast<String, dynamic>()),
              ),
            ),
          );
      final web = _readJson('$packed/web-date-expectations.json');
      final sandbox = await Directory.systemTemp.createTemp('g3-corpus-');
      addTearDown(() => sandbox.delete(recursive: true));
      final store = ContentStore.instance;
      final hours = LiturgicalContentService();
      final readings = ParsedReadingsService();

      Map<String, String> officeFingerprints() {
        return {
          for (final MapEntry(key: diocese, value: dates) in web.entries)
            for (final iso in (dates as Map).keys.cast<String>())
              '$diocese/$iso': jcsDigest([
                for (final item
                    in hours
                        .contentForDate(DateTime.parse(iso), diocese: diocese)
                        .options)
                  {
                    'option': item.optionId,
                    'rank': item.ordo?.rank,
                    'source': item.properSource,
                    'day': item.day?.toMap(),
                    'common': [
                      for (final template in item.templates)
                        [template.choice, template.day.toMap()],
                    ],
                  },
              ]),
        };
      }

      // Independent input path for Hours: install the projection directly
      // through the local legacy collection API before using any wire bytes.
      final legacy = await Directory('${sandbox.path}/direct').create();
      await HiveService.init(path: legacy.path);
      store.releaseV1Mode = false;
      try {
        await store.ensureLoaded(kReleaseV1Collections);
        const version = 1900000000000;
        await store.commit({
          for (final name in kReleaseV1Collections)
            name: store
                .collection(name)
                .planReplaceAll(projection[name]!, version),
        }, version);
        final direct = officeFingerprints();
        await store.idle();
        await Hive.close();

        final installed = await Directory('${sandbox.path}/release').create();
        await HiveService.init(path: installed.path);
        store.releaseV1Mode = true;
        final server = FixtureServer(
          await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
          [packed],
          '$packed/content-release/v1/current.json',
        );
        final transport = server.transport();
        addTearDown(transport.close);
        addTearDown(() => server.server.close(force: true));
        final updater = ContentReleaseV1Updater(transport: transport);
        final update = await updater.update();
        expect(update.status, ReleaseV1Status.installed);
        expect(update.downloaded, 151);
        expect(store.activeGeneration!['manifestSha'], _manifestSha);
        expect(store.activeGeneration!['contentVersion'], _contentVersion);
        expect(server.badRequests, isEmpty);

        final effective = <String, Map<String, Map<String, dynamic>>>{};
        for (final name in kReleaseV1Collections) {
          final collection = store.collection(name);
          final verified = (receipt['projection'] as Map)[name] as Map;
          final rows = effective[name] = {
            for (final id in collection.keys)
              id: (collection.get(id) as Map).cast<String, dynamic>(),
          };
          expect(rows.length, verified['documents'], reason: name);
          expect(collectionDigest(rows), verified['sha256'], reason: name);
        }
        final lookup = makeLookup(effective);
        final entries = (lookup['entries'] as List).cast<List>();
        expect(jcsDigest(lookup), _lookupSha);
        expect(entries, hasLength(1824));
        expect(
          entries.fold(0, (n, entry) => n + (entry[1] as List).length),
          2663,
        );
        expect(
          entries.where((entry) {
            final selector = entry.first as List;
            return selector[0] == 'days' && selector[1] == 'period';
          }),
          hasLength(360),
        );

        expect(officeFingerprints(), direct);
        List<String> option(OrdoOption option) => [
          option.id,
          option.rank,
          option.rankKind,
        ];
        var dates = 0;
        for (final MapEntry(key: diocese, value: expectedDates)
            in web.entries) {
          for (final MapEntry(:key, :value) in (expectedDates as Map).entries) {
            final date = DateTime.parse(key as String);
            final content = hours.contentForDate(date, diocese: diocese);
            final available = readings.cachedForDate(
              date,
              null,
              null,
              null,
              diocese: diocese,
              includeAlternatives: true,
            );
            final reason = '$diocese $key';
            expect(
              content.ordo.options.map(option).toList(),
              value['options'],
              reason: reason,
            );
            expect(
              content.ordo.officeOptions.map(option).toList(),
              value['office'],
              reason: reason,
            );
            expect(
              [for (final row in available ?? const []) row.id],
              value['readings'],
              reason: reason,
            );
            dates++;
          }
        }
        expect(dates, 4 * (365 + 5));

        final properIds = effective['liturgicalProperTexts']!.keys.toSet();
        expect(properIds.intersection(_deferredPropers), isEmpty);
        final readingRows = effective['readings']!.values;
        Set<Object?> refs(Map row) => {
          if (row.containsKey('_dayId')) row['_dayId'],
          ...(row['_dayIds'] as List? ?? const []),
        };
        expect(
          readingRows.where(
            (row) => refs(row).contains('22-08-our-lady-lahishyn-pinsk'),
          ),
          isEmpty,
        );
        const linkedBobola = '16-05-sv-andrei-bobola-minsk-mohilev';
        const vitebskBobola = '$linkedBobola--vitebsk';
        expect(properIds, contains(vitebskBobola));
        expect(
          readingRows.where(
            (row) => refs(row).containsAll([linkedBobola, vitebskBobola]),
          ),
          hasLength(1),
        );
        expect(
          readingRows.where(
            (row) => refs(row).contains('16-05-sv-andrei-bobola-vitebsk'),
          ),
          isEmpty,
        );

        final catalog = await updater.prayerCatalog();
        Set<String> aliasIds(String name, String kind) => {
          for (final row
              in _readJson('$source/$name-public-prayers-v1.json')[kind]
                  as List)
            row['id'] as String,
        };
        expect(catalog.prayers.keys.toSet(), aliasIds('v1', 'prayers'));
        expect(catalog.categories.keys.toSet(), aliasIds('v1', 'categories'));
        expect(
          catalog.categories.keys.toSet(),
          aliasIds('legacy', 'categories'),
        );
        expect(
          aliasIds(
            'legacy',
            'prayers',
          ).difference(catalog.prayers.keys.toSet()),
          {
            'catholicby-yearcycle-100107',
            'catholicby-yearcycle-100108',
            'catholicby-yearcycle-100109',
          },
        );
      } finally {
        await store.idle();
        await Hive.close();
      }
    },
  );
}
