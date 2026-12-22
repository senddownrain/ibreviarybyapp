// A publication of the calendar is one generation: new definitions never
// meet old Propers. One update changes a celebration's colour (definitions)
// and its Proper text (liturgicalProperTexts); the engine and the Hours see
// both or neither — also after a crash at any phase.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/ordo/runtime.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/services/liturgical_content_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ordo-update-');
  });
  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<void> open() async {
    await HiveService.init(path: directory.path, loadBundle: true);
    await ContentStore.instance.ensureLoaded(kContentCollections);
  }

  const marker = '<p>Малітва (абноўленая)</p>';
  final version = DateTime(2030).millisecondsSinceEpoch;

  Future<void> publish({ContentCommitPhase? crashAfter}) async {
    final store = ContentStore.instance;
    final celebrations = store.collection('liturgicalCelebrations');
    final propers = store.collection('liturgicalProperTexts');
    final bruno = {
      ...Map<String, dynamic>.from(celebrations.get('sv-bruno') as Map),
      'color': 'ruber',
    };
    final proper = {
      ...Map<String, dynamic>.from(propers.get('06-10-sv-bruno') as Map),
      'laudesPr': marker,
    };
    await store.commit(
      {
        'liturgicalCalendarMeta': store
            .collection('liturgicalCalendarMeta')
            .planUpdate(
              {
                'current': {
                  ...(store.collection('liturgicalCalendarMeta').get('current')
                          as Map)
                      .cast<String, dynamic>(),
                  'revision': store.calendarRevision + 1,
                },
              },
              {},
              version,
            ),
        'liturgicalCelebrations': celebrations.planUpdate(
          {'sv-bruno': bruno},
          {'sv-bruno': documentHash(bruno)},
          version,
        ),
        'liturgicalProperTexts': propers.planUpdate(
          {'06-10-sv-bruno': proper},
          {'06-10-sv-bruno': documentHash(proper)},
          version,
        ),
      },
      version,
      stopAfter: crashAfter,
    );
  }

  (String, Object?) observed() {
    final color = OrdoRuntime.engine
        .resolve('2026-10-06')
        .option('sv-bruno')!
        .color;
    final bruno = LiturgicalContentService()
        .contentForDate(DateTime(2026, 10, 6))
        .options
        .firstWhere((o) => o.optionId == 'sv-bruno');
    return (color, bruno.day!.data['laudesPr']);
  }

  test('a completed publication: definitions and Proper together', () async {
    await open();
    expect(observed().$1, 'albus');
    await publish();
    expect(observed(), ('ruber', marker));
  });

  test('legacy Ordo notes activate only with a newer notes revision', () async {
    await open();
    final store = ContentStore.instance;
    final meta = store.collection('liturgicalCalendarMeta');
    final baseline = meta.baselineDocument('current')!;
    final bundled = baseline['notesRevision'] as int;
    final notes = store.collection('liturgicalOrdoNotes');
    const id = 'ordo-03-test-exact';
    const date = '2026-12-26';
    final note = {
      'id': id,
      'scope': {'level': 'diocese', 'dioceseId': 'vitebsk'},
      'selector': {'type': 'exact-date', 'date': date},
      'category': 'liturgical-rule',
      'text': 'Умова праверанай дыспенсацыі.',
    };
    bool visible(String iso, String diocese) {
      final engine = OrdoRuntime.engine;
      return engine
          .notesOf(engine.resolve(iso, diocese: diocese))
          .any((note) => note['id'] == id);
    }

    await store.commit({
      'liturgicalOrdoNotes': notes.planUpdate(
        {id: note},
        {id: documentHash(note)},
        version,
      ),
    }, version);
    expect(visible(date, 'vitebsk'), isFalse);
    final advanced = {...baseline, 'notesRevision': bundled + 1};
    await store.commit({
      'liturgicalCalendarMeta': meta.planUpdate(
        {'current': advanced},
        {'current': documentHash(advanced)},
        version + 1,
      ),
    }, version + 1);
    expect(visible(date, 'vitebsk'), isTrue);
    expect(visible('2027-12-26', 'vitebsk'), isFalse);
    expect(visible(date, 'pinsk'), isFalse);
  });

  for (final phase in ContentCommitPhase.values) {
    test('crash after ${phase.name}: never new colour with old text', () async {
      await open();
      await publish(crashAfter: phase);
      final (color, prayer) = observed();
      expect(color == 'ruber', prayer == marker);
      await Hive.close();
      await open();
      final (afterColor, afterPrayer) = observed();
      expect(afterColor == 'ruber', afterPrayer == marker);
    });
  }
}
