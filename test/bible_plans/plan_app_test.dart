import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/bible_personal/ui/bible_personal_routes.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/plan_app.dart';
import 'package:mybrev_flutter/bible_plans/reminders/plan_reminders.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_box.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/navigation/app_navigation.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/widgets/reader/reader_scaffold.dart';

const _personal = AppRouteDescriptor(
  id: 'bible.personal',
  branch: AppBranch.bible,
  defaultChromeMode: ReaderChromeMode.full,
  topChromeOwner: TopChromeOwner.legacy,
);
const _root = AppRouteDescriptor(
  id: 'bible.root',
  branch: AppBranch.bible,
  defaultChromeMode: ReaderChromeMode.full,
  topChromeOwner: TopChromeOwner.reader,
  isBranchRoot: true,
);
const _planId = 'mary-to-jesus-new-year-7';

/// The product connections, the bundled plan, the real reader and journal over
/// the Bible branch as the shell builds it. Only the storage is in memory.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  final plans = BundledBiblePlans();
  late ValidatedBiblePlan approved;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    // A font that arrives in the middle of a test clock breaks its layout.
    await GoogleFonts.pendingFonts([GoogleFonts.literata()]);
    directory = await Directory.systemTemp.createTemp('plan-app-');
    Hive.init(directory.path);
    await Hive.openBox('settings', bytes: Uint8List(0));
    await BibleRepository.ensureVersion('bel');
    await BibleRepository.ensureVersion('ru');
    // Awaited here: a future of the real zone stops the test clock.
    approved = (await plans.catalog()).plans.singleWhere(
      (plan) => plan.plan.id == _planId,
    );
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  tearDown(() => HiveService.settingsBox.clear());

  late GoRouter router;
  late BranchShellController shell;
  late BiblePlanStore store;
  var storesOpened = 0;

  Future<void> pump(
    WidgetTester tester, {
    MemoryBiblePlanBox? box,
    bool supported = true,
    double textScale = 1,
    Size size = const Size(390, 1400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    storesOpened = 0;
    store = await BiblePlanStore.open(
      box ?? MemoryBiblePlanBox(),
      corpus: plans.corpus,
    );
    shell = BranchShellController(AppBranch.bible, _root);
    router = GoRouter(
      initialLocation: kBiblePersonalLocation,
      observers: [BranchRouteObserver(shell)],
      routes: [
        GoRoute(
          path: '/bible',
          builder: (_, _) => const Scaffold(body: Text('ordinary reader')),
          routes: biblePersonalRoutes((state, child) {
            final entry = AppRouteEntry(
              id: state.pageKey.value,
              descriptor: _personal,
            );
            return MaterialPage<void>(
              key: state.pageKey,
              arguments: entry,
              child: AppRouteEntryAdapter(
                entry: entry,
                controller: shell,
                child: child,
              ),
            );
          }),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          ...biblePlanAppOverrides(supported: supported),
          biblePersonalBoxProvider.overrideWithValue(MemoryBiblePersonalBox()),
          biblePlanStoreProvider.overrideWith((ref) async {
            storesOpened++;
            return store;
          }),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(platform: TargetPlatform.android),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    final (openedRouter, openedShell) = (router, shell);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      openedRouter.dispose();
      openedShell.dispose();
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// The catalog and texts are read in isolates, outside the test clock.
  Future<void> until(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finder, findsWidgets);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Finder key(String value) => find.byKey(Key(value));

  Future<void> tap(WidgetTester tester, String target) async {
    for (var i = 0; i < 40 && key(target).evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -300));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await until(tester, key(target));
    await Scrollable.ensureVisible(
      tester.element(key(target).last),
      alignment: .5,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(key(target).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('without the private storage there is no entry', (tester) async {
    await pump(tester, supported: false);
    expect(key('personal-continue'), findsOneWidget);
    expect(key('personal-open-plans'), findsNothing);
    expect(storesOpened, 0);
  });

  for (final version in BiblePlanVersion.values) {
    testWidgets(
      'the whole week offline in ${version.name}; ordinary reading is untouched',
      (tester) async {
        Map<Object?, Object?> places() => {
          for (final entry in HiveService.settingsBox.toMap().entries)
            if ('${entry.key}'.startsWith('bibleLastLocation'))
              entry.key: entry.value,
        };
        await HiveService.settingsBox.put('bibleLastLocation:ru', {
          'book': 'mt',
        });
        final before = places();
        await pump(tester);
        expect(key('personal-continue-plan'), findsNothing);
        await tap(tester, 'personal-open-plans');
        await tap(tester, 'bible-plan-$_planId');
        await tap(tester, 'bible-plan-start');

        final plan = approved.plan;
        for (final (number, day) in plan.days.indexed) {
          expect(find.text('Дзень ${number + 1} з 7'), findsOneWidget);
          await tap(tester, 'bible-plan-read');
          expect(shell.activeDescriptor.id, 'bible.plans.reader');
          if (version == BiblePlanVersion.ru && number == 0) {
            await tester.tap(find.text('РУС'));
            await tester.pump(const Duration(milliseconds: 400));
            await until(tester, find.textContaining('Синодальный'));
          }
          final parts = [
            for (var i = 0; i < day.readings.length; i++)
              ...approved.partsFor(day.id, i, version),
          ];
          for (var i = 0; i < parts.length; i++) {
            await tap(tester, 'bible-plan-continue');
          }
          // The conclusion of the same day, still open.
          expect(shell.activeDescriptor.id, 'bible.plans.page');
          expect(find.text('Дзень ${number + 1} з 7'), findsOneWidget);
          final run = store.runs().single.run.id;
          expect(store.day(run, day.id).closed, isFalse);
          await tap(tester, 'bible-plan-close-day');
          expect(store.day(run, day.id).closed, isTrue);
          // Nothing about the plan in the address.
          expect(router.state.uri.toString(), kBiblePlansLocation);
          if (number < 6) await tap(tester, 'bible-plan-next-day');
        }
        expect(store.runs().single.status, BiblePlanRunStatus.completed);
        // «Наступны дзень» replaced the page: one Back leaves the last day.
        await back(tester);
        expect(shell.activeDescriptor.id, 'bible.personal');
        expect(router.state.uri.toString(), kBiblePlansLocation);
        await back(tester);
        expect(router.state.uri.toString(), kBiblePersonalLocation);
        expect(key('personal-continue-plan'), findsNothing);
        // The translation is one for the Bible and the plans; the place of
        // ordinary reading is not.
        expect(places(), before);
        expect(
          HiveService.settingsBox.get('bibleVersionId', defaultValue: 'bel'),
          version.name,
        );
      },
    );
  }

  testWidgets('an unfinished plan is continued from «Мая Біблія»', (
    tester,
  ) async {
    final box = MemoryBiblePlanBox();
    await pump(tester, box: box);
    await tap(tester, 'personal-open-plans');
    await tap(tester, 'bible-plan-$_planId');
    await tap(tester, 'bible-plan-start');
    final runId = store.runs().single.run.id;
    // A second launch over the same storage.
    await pump(tester, box: box, textScale: 1.6, size: const Size(320, 1400));
    expect(tester.takeException(), isNull);
    await until(tester, key('personal-continue-plan'));
    expect(find.textContaining('Пройдзена дзён: 0 з 7'), findsOneWidget);
    await tap(tester, 'personal-continue-plan');
    // The pinned text of the plan is checked in an isolate.
    await until(tester, find.text('Дзень 1 з 7'));
    expect(find.text('Дзень 1 з 7'), findsOneWidget);
    await tap(tester, 'bible-plan-read');
    await back(tester);
    // Back from a text marks nothing and returns to its day.
    expect(find.text('Дзень 1 з 7'), findsOneWidget);
    final first = approved.plan.days.first.id;
    expect(store.day(runId, first).read, isEmpty);
    await back(tester);
    expect(router.state.uri.toString(), kBiblePersonalLocation);
    expect(shell.activeDescriptor.id, 'bible.personal');
  });

  testWidgets(
    'notification opens a pinned day without putting its ID in the route',
    (tester) async {
      await pump(tester, size: const Size(320, 800), textScale: 1.6);
      await tap(tester, 'personal-open-plans');
      await tap(tester, 'bible-plan-$_planId');
      await tap(tester, 'bible-plan-start');
      final session = await store.session(store.runs().single.run.id);
      await back(tester);
      await back(tester);
      router.push(
        kBiblePlansLocation,
        extra: ReadingDestination(session, approved.plan.days[2].id),
      );
      await tester.pumpAndSettle();
      expect(find.text('Дзень 3 з 7'), findsOneWidget);
      expect(router.state.uri.toString(), kBiblePlansLocation);
      await tap(tester, 'bible-plan-all-days');
      expect(key('plan-reminder-switch'), findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(key('plan-reminder-switch')).value,
        isFalse,
      );
      await tap(tester, 'plan-reminder-time');
      expect(find.byType(TextField), findsNWidgets(2));
      await back(tester);
      await back(tester);
      await back(tester);
      expect(router.state.uri.toString(), kBiblePersonalLocation);
    },
  );

  testWidgets('selecting a verse gives the dock place to its palette', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'personal-open-plans');
    await tap(tester, 'bible-plan-$_planId');
    await tap(tester, 'bible-plan-start');
    await tap(tester, 'bible-plan-read');
    final day = approved.plan.days.first;
    final part = approved.partsFor(day.id, 0, BiblePlanVersion.bel).first;
    await tap(tester, 'bible-verse-${part.numbers.first}');
    await tester.pump();
    expect(shell.navigationDockSuppressed, isTrue);
    await back(tester);
    await tester.pump();
    expect(shell.navigationDockSuppressed, isFalse);
    expect(shell.activeDescriptor.id, 'bible.plans.reader');
  });
}
