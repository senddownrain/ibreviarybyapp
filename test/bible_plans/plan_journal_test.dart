import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/bible_personal/ui/notes_screen.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/corpus_index.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_box.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/bible_plans/ui/journal/journal_provider.dart';
import 'package:mybrev_flutter/bible_plans/ui/journal/journal_widgets.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late ValidatedBiblePlan plan;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    // A font that arrives in the middle of a test clock breaks its layout.
    await GoogleFonts.pendingFonts([GoogleFonts.literata()]);
    directory = await Directory.systemTemp.createTemp('plan-journal-');
    Hive.init(directory.path);
    await Hive.openBox('settings', bytes: Uint8List(0));
    await BibleRepository.ensureVersion('bel');
    final corpus = BiblePlanCorpusIndex.fromBytes(
      Uint8List.fromList(
        GZipDecoder().decodeBytes(
          File('tool/bible_plans/reference-02c.json.gz').readAsBytesSync(),
        ),
      ),
      expectedCorpusSha256: biblePlanCorpusSha256,
    );
    final result = await loadBiblePlanCatalog(
      jcsBytes({
        'schemaVersion': 2,
        'locale': 'be',
        'bookIdScheme': 'bel',
        'bookIdsByVersion': biblePlanBookIdsByVersion,
        'plans': [
          {
            'id': 'demo',
            'kind': 'thematic',
            'revision': 1,
            'title': 'Тэставы план',
            'description': 'Апісанне',
            'days': [
              {
                'id': 'one',
                'title': 'Першы',
                'readings': [
                  {'book': 'lk', 'chapter': 2, 'firstVerse': 1, 'lastVerse': 5},
                ],
              },
            ],
          },
        ],
      }),
      corpus: corpus,
      expectedCorpusSha256: biblePlanCorpusSha256,
    );
    plan = result.catalog!.plans.single;
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  late MemoryBiblePlanBox box;
  late MemoryBiblePersonalBox personal;
  late BiblePlanStore store;
  late BiblePlanSession session;
  late ProviderContainer container;
  var storeReads = 0;

  Future<void> pump(
    WidgetTester tester, {
    bool notes = false,
    bool enabled = true,
    bool unavailable = false,
    MemoryBiblePlanBox? reuse,
  }) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    storeReads = 0;
    box = reuse ?? MemoryBiblePlanBox();
    personal = MemoryBiblePersonalBox();
    // The edition is missing on purpose: notes must work without the plan.
    store = await BiblePlanStore.open(box, corpus: (_) async => null);
    if (store.runs().isEmpty) {
      // Pinning yields between its writes: the fake clock has to move.
      final started = store.start(plan, actionId: newBiblePlanActionId());
      await tester.pump(const Duration(milliseconds: 10));
      session = await started;
    } else {
      session = BiblePlanSession(store.runs().first.run, plan);
    }
    container = ProviderContainer(
      overrides: [
        biblePersonalBoxProvider.overrideWithValue(personal),
        biblePlanNotesEnabledProvider.overrideWithValue(enabled),
        biblePlanStoreProvider.overrideWith((ref) async {
          storeReads++;
          if (unavailable) {
            throw const BiblePlanStoreException(
              BiblePlanStoreError.unavailable,
            );
          }
          return store;
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        key: UniqueKey(),
        container: container,
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: notes
              ? const BibleNotesScreen()
              : Scaffold(
                  body: SingleChildScrollView(
                    child: BiblePlanJournalSlot(session: session, dayId: 'one'),
                  ),
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final field = find.byKey(const Key('plan-note-field'));
  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  Future<void> write(WidgetTester tester, String text) async {
    await tap(tester, 'plan-journal-open');
    await tester.enterText(field, text);
    await tester.pump();
  }

  BiblePlanJournal journal() => store.journal(session.run.id, 'one');

  testWidgets('one note per day: write, reopen, edit, delete', (tester) async {
    await pump(tester);
    await write(tester, 'Дзякую');
    expect(find.textContaining('Лукі 2,\u00A01–\u20605'), findsOneWidget);
    await tap(tester, 'plan-note-save');
    expect(find.text('Дзякую'), findsOneWidget);
    await write(tester, 'Дзякую Табе');
    await tap(tester, 'plan-note-save');
    expect(store.notes().single.text, 'Дзякую Табе');
    await tap(tester, 'plan-journal-open');
    await tap(tester, 'plan-note-delete');
    await tap(tester, 'plan-note-delete-confirm');
    expect(store.notes(), isEmpty);
    expect(find.text('Напісаць нататку'), findsOneWidget);
    // Never disguised as a note to a verse.
    expect(container.read(biblePersonalProvider).notes, isEmpty);
  });

  testWidgets('leaving asks; a draft survives the background and a restart', (
    tester,
  ) async {
    await pump(tester);
    await write(tester, 'недапісанае');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(journal().draft!.text, 'недапісанае');
    expect(journal().note, isNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pump(tester, reuse: box);
    expect(find.text('Ёсць незахаваны чарнавік'), findsOneWidget);
    await tap(tester, 'plan-journal-open');
    expect(find.text('недапісанае'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, 'plan-note-discard');
    expect(journal().draft, isNull);
    expect(field, findsNothing);
  });

  testWidgets('typing keeps a draft after a pause', (tester) async {
    await pump(tester);
    await write(tester, 'а');
    expect(journal().draft, isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(journal().draft!.text, 'а');
  });

  testWidgets('a failed save keeps the text and can be repeated', (
    tester,
  ) async {
    await pump(tester);
    await write(tester, 'важнае');
    box.writesLeft = 0;
    await tap(tester, 'plan-note-save');
    expect(find.text('важнае'), findsOneWidget);
    expect(find.text('Не ўдалося захаваць. Паспрабуйце яшчэ.'), findsOneWidget);
    expect(find.text('Нататка захавана'), findsNothing);
    box.writesLeft = null;
    await tap(tester, 'plan-note-save');
    expect(store.notes().single.text, 'важнае');
  });

  testWidgets('a draft older than the note shows both texts', (tester) async {
    await pump(tester);
    final id = session.run.id;
    Future<BiblePlanNote> save(String text, String? rev) => store.saveNote(
      id,
      'one',
      session: session,
      text: text,
      actionId: newBiblePlanActionId(),
      expectedRev: rev,
    );
    final first = await save('першая', null);
    await save('другая', first.rev);
    await store.saveDraft(id, 'one', text: 'чарнавік', baseRev: first.rev);
    await tap(tester, 'plan-journal-open');
    expect(find.text('другая'), findsOneWidget);
    expect(find.text('чарнавік'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('plan-note-save')))
          .onPressed,
      isNull,
    );
    await tap(tester, 'plan-note-keep-draft');
    await tap(tester, 'plan-note-save');
    expect(store.notes().single.text, 'чарнавік');
  });

  testWidgets('«Планы» lists, finds and edits notes, also of an archived run', (
    tester,
  ) async {
    await pump(tester);
    await write(tester, 'шукаю святло');
    await tap(tester, 'plan-note-save');
    await store.setArchived(
      session.run.id,
      archived: true,
      actionId: newBiblePlanActionId(),
      expectedRev: session.run.rev,
    );
    await pump(tester, notes: true, reuse: box);
    // The ordinary filter does not open the plan storage.
    expect(storeReads, 0);
    expect(find.text('Нататак пакуль няма'), findsOneWidget);
    await container
        .read(biblePersonalProvider.notifier)
        .addNote(
          BibleAnchor.chapter(versionId: 'bel', bookId: 'jn', chapter: 1),
          body: 'да раздзела',
        );
    await tester.pumpAndSettle();
    await tap(tester, 'notes-filter-plans');
    expect(find.text('да раздзела'), findsNothing);
    expect(find.text('Дзень 1. Першы'), findsOneWidget);
    for (final (query, found) in [
      ('святло', true),
      ('Лукі 2', true),
      ('тэставы', true),
      ('няма такога', false),
    ]) {
      await tester.enterText(find.byKey(const Key('personal-search')), query);
      await tester.pumpAndSettle();
      expect(
        find.text('шукаю святло'),
        found ? findsOneWidget : findsNothing,
        reason: query,
      );
    }
    await tester.enterText(find.byKey(const Key('personal-search')), '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('шукаю святло'));
    await tester.pumpAndSettle();
    await tester.enterText(field, 'знайшоў');
    await tester.pump();
    await tap(tester, 'plan-note-save');
    expect(find.text('знайшоў'), findsOneWidget);
    await tap(tester, 'notes-filter-verses');
    expect(find.text('да раздзела'), findsOneWidget);
  });

  testWidgets('disabled filter and unavailable storage leave notes as before', (
    tester,
  ) async {
    await pump(tester, notes: true, enabled: false);
    expect(find.byKey(const Key('notes-filter-plans')), findsNothing);
    expect(find.byKey(const Key('personal-search')), findsNothing);
    expect(storeReads, 0);
    await pump(tester, notes: true, unavailable: true);
    await tap(tester, 'notes-filter-plans');
    expect(find.text('Нататкі планаў зараз недаступныя'), findsOneWidget);
  });
}
