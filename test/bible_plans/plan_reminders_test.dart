import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_personal/ui/bible_personal_routes.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/reminders/plan_reminders.dart';
import 'package:mybrev_flutter/bible_plans/reminders/reminder_control.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_box.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/journey_hooks.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';
import 'package:mybrev_flutter/novena/novena_providers.dart';
import 'package:mybrev_flutter/novena/novena_session.dart';
import 'package:mybrev_flutter/novena/novena_store.dart';
import 'package:mybrev_flutter/novena/ui/novena_day_watcher.dart';
import 'package:mybrev_flutter/widgets/app_overflow_menu.dart';

class _Notifications implements ReadingNotifications {
  bool permission = true;
  int requests = 0;
  List<ReadingAlarm> alarms = [];
  String? cold;
  ValueChanged<String>? tap;
  bool fail = false;

  @override
  Future<bool> allowed({required bool request}) async {
    if (request) requests++;
    return permission;
  }

  @override
  Future<void> listen(ValueChanged<String>? onTap) async {
    tap = onTap;
    if (cold != null) onTap?.call(cold!);
    cold = null;
  }

  @override
  Future<void> replace(List<ReadingAlarm> alarms) async {
    if (fail) {
      fail = false;
      throw Exception();
    }
    this.alarms = alarms;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final plans = BundledBiblePlans();
  late ValidatedBiblePlan week, year;
  late BiblePlanSession session;
  late BiblePlanStore store;
  late _Notifications gateway;
  late ProviderContainer container;
  late PlanReminders reminders;
  late MemoryNovenaBox novenas;
  late DateTime now;

  setUpAll(() async {
    await Hive.openBox('settings', bytes: Uint8List(0));
    final catalog = await plans.catalog();
    week = catalog.plans.firstWhere((p) => p.plan.days.length == 7);
    year = catalog.plans.firstWhere((p) => p.plan.days.length == 365);
  });
  tearDownAll(Hive.close);

  void launch({Future<BiblePlanCatalog> Function()? local}) {
    container = ProviderContainer(
      overrides: [
        biblePlanCatalogProvider.overrideWith(
          (_) => local?.call() ?? plans.catalog(),
        ),
        biblePlanClockProvider.overrideWithValue(() => now),
        biblePlansAvailableProvider.overrideWithValue(true),
        biblePlanStoreProvider.overrideWith((_) async => store),
        readingNotificationsProvider.overrideWithValue(gateway),
        novenaClockProvider.overrideWithValue(() => now),
        novenaBoxProvider.overrideWithValue(novenas),
      ],
    );
    reminders = container.read(planRemindersProvider);
  }

  Future<void> read(int index, {bool close = true}) async {
    final day = week.plan.days[index];
    String? rev;
    for (final (i, reading) in day.readings.indexed) {
      for (final (part, _) in reading.partsFor(BiblePlanVersion.bel).indexed) {
        rev = (await store.confirmPart(
          session,
          dayId: day.id,
          reading: i,
          version: BiblePlanVersion.bel,
          part: part,
          actionId: newBiblePlanActionId(),
          expectedRev: rev,
        )).rev;
      }
    }
    if (close) {
      await store.closeDay(
        session,
        dayId: day.id,
        actionId: newBiblePlanActionId(),
        expectedRev: rev,
      );
    }
  }

  test('inactive hint skips private storage and catalog at startup', () async {
    await Hive.box('settings').put('activeBiblePlans', false);
    final scope = ProviderContainer(
      overrides: [planMenuReadyProvider.overrideWith((_) => false)],
    );
    addTearDown(scope.dispose);
    await restorePlanMenu(scope);
    expect(await scope.read(pendingBiblePlansProvider.future), 0);
    expect(scope.exists(biblePlanStoreProvider), isFalse);
    expect(scope.exists(biblePlanCatalogProvider), isFalse);
  });

  group('local reminders', () {
    setUp(() async {
      now = DateTime(2026, 12, 31, 23, 59);
      await Hive.box('settings').clear();
      gateway = _Notifications();
      novenas = MemoryNovenaBox();
      store = await BiblePlanStore.open(
        MemoryBiblePlanBox(),
        corpus: plans.corpus,
        clock: () => now,
      );
      session = await store.start(week, actionId: newBiblePlanActionId());
      launch();
    });
    tearDown(() async {
      container.dispose();
      await store.close();
    });

    test(
      'BIBLE-07 notification opens corrected day without refreshing the catalog on schedule',
      () async {
        final root =
            jsonDecode(utf8.decode((await plans.catalog()).canonicalBytes))
                as Map;
        final plan = root['plans'][0] as Map;
        plan['revision'] = 2;
        plan['days'][0]['title'] = 'Праўка';
        final result = await loadBiblePlanCatalog(
          jcsBytes(root),
          corpus: (await plans.corpus(week.corpusSha256))!,
          expectedCorpusSha256: week.corpusSha256,
        );
        expect(result.catalog, isNotNull);
        container.dispose();
        var calls = 0;
        launch(
          local: () async {
            calls++;
            return result.catalog!;
          },
        );
        await reminders.start((_) {});
        await reminders.set(session.run.id, 500);
        await reminders.refresh();
        expect(calls, 0);
        final target = await reminders.resolve(gateway.alarms.single.token);
        expect(target!.session.displayDay(target.dayId).title, 'Праўка');
        expect(calls, 1);
        expect(store.reminderMinute(session.run.id), 500);
      },
    );

    test(
      'day one survives travel, midnight, spring shift and a year boundary',
      () {
        final run = session.run;
        expect(run.calendarDay('2026-12-31'), 1);
        expect(run.calendarDay('2027-01-01'), 2);
        final shifted = BiblePlanRun.fromJson({
          ...run.toJson(),
          'startedAt': '2027-03-27T23:55:00Z',
          'startedOn': '2027-03-28',
        });
        expect(shifted.calendarDay('2027-03-27'), 0);
        expect(shifted.calendarDay('2027-03-29'), 2);
        final old = BiblePlanRun.fromJson(run.toJson()..remove('startedOn'));
        expect(old.calendarDay('2027-01-01'), 2);
      },
    );

    test(
      'badges count runs, including gaps and missed days, without notifications',
      () async {
        gateway.permission = false;
        await container.read(biblePlanStoreProvider.future);
        Future<int> pending() async {
          await Future<void>.delayed(Duration.zero);
          return container.read(pendingBiblePlansProvider.future);
        }

        expect(await pending(), 1);
        expect(container.read(hasActiveBiblePlansProvider), isTrue);
        await read(2);
        expect(await pending(), 1); // a later day cannot cover day one
        await read(0);
        expect(await pending(), 0);
        expect(container.read(hasActiveBiblePlansProvider), isTrue);
        now = DateTime(2027, 1, 1);
        container.invalidate(biblePlanTodayProvider);
        expect(await pending(), 1);
        final other = await store.start(year, actionId: newBiblePlanActionId());
        expect(await pending(), 2);
        await read(1);
        expect(await pending(), 1);
        now = DateTime(2027, 1, 2);
        container.invalidate(biblePlanTodayProvider);
        expect(await pending(), 1); // day three already closed
        now = DateTime(2027, 1, 15);
        container.invalidate(biblePlanTodayProvider);
        expect(await pending(), 2);
        for (final run in [other.run, session.run]) {
          await store.setArchived(
            run.id,
            archived: true,
            actionId: newBiblePlanActionId(),
            expectedRev: run.rev,
          );
        }
        expect(await pending(), 0);
        expect(container.read(hasActiveBiblePlansProvider), isFalse);
        expect(gateway.requests, 0);
        expect(gateway.alarms, isEmpty);
      },
    );

    test(
      'opt-in only, denial, queue failure, change time, separate runs and cancel',
      () async {
        final id = session.run.id;
        await reminders.start((_) {});
        expect(gateway.requests, 0);
        expect(gateway.alarms, isEmpty);
        gateway.permission = false;
        await reminders.set(id, 500);
        expect(reminders.problem, ReminderProblem.denied);
        expect(store.reminderMinute(id), isNull);
        gateway.permission = true;
        gateway.fail = true;
        await reminders.set(id, 500);
        expect(reminders.problem, ReminderProblem.unavailable);
        expect(store.reminderMinute(id), isNull);
        await reminders.set(id, 500);
        await reminders.set(id, 600);
        expect(gateway.requests, 3);
        expect(gateway.alarms.single.minute, 600);
        final other = await store.start(year, actionId: newBiblePlanActionId());
        await reminders.set(other.run.id, 600);
        expect(gateway.alarms.map((a) => a.token).toSet().length, 2);
        expect(reminders.count, 2);
        await reminders.set(id, null);
        expect(reminders.count, 1);
        expect(gateway.alarms.single.token, endsWith(other.run.id));
        await reminders.set(other.run.id, null);
        expect(gateway.alarms, isEmpty);
      },
    );

    test(
      'resume, read ahead, close late, no early alert, cold and stale taps',
      () async {
        final id = session.run.id;
        await reminders.set(id, 540);
        final alarm = gateway.alarms.single;
        expect(alarm.from, '2026-12-31');
        await read(1);
        await read(0, close: false);
        now = DateTime(2027, 1, 1, 0, 1);
        container.dispose();
        launch();
        gateway.cold = alarm.token;
        final target = Completer<ReadingDestination>();
        await reminders.start(target.complete);
        expect((await target.future).dayId, week.plan.days.first.id);
        expect(jsonEncode(await target.future), 'null');
        expect(reminders.count, 1);
        expect(gateway.alarms.single, alarm);
        expect(gateway.requests, 1);
        final first = week.plan.days.first.id;
        await store.closeDay(
          session,
          dayId: first,
          expectedRev: store.day(id, first).rev,
          actionId: newBiblePlanActionId(),
        );
        await Future<void>.delayed(Duration.zero);
        expect(reminders.count, 0);
        expect(gateway.alarms.single.from, '2027-01-02');
        expect(await reminders.resolve(alarm.token), isNull);
        now = DateTime(2027, 1, 3);
        await reminders.refresh();
        expect(
          (await reminders.resolve(alarm.token))?.dayId,
          week.plan.days[2].id,
        );
        expect(await reminders.resolve('novena.$id'), isNull);
        expect(
          await reminders.resolve('reading.${newBiblePlanActionId()}'),
          isNull,
        );
        await store.start(
          week,
          actionId: newBiblePlanActionId(),
          confirmRestart: true,
        );
        await Future<void>.delayed(Duration.zero);
        expect(gateway.alarms, isEmpty);
        expect(await reminders.resolve(alarm.token), isNull);
      },
    );

    for (final archive in [true, false]) {
      test(
        'cancel automatically on ${archive ? "archive" : "completion"}',
        () async {
          final run = session.run;
          await reminders.set(run.id, 450);
          final token = gateway.alarms.single.token;
          if (archive) {
            await store.setArchived(
              run.id,
              archived: true,
              actionId: newBiblePlanActionId(),
              expectedRev: run.rev,
            );
          } else {
            for (var i = 0; i < 7; i++) {
              await read(i);
            }
          }
          await Future<void>.delayed(Duration.zero);
          expect(gateway.alarms, isEmpty);
          expect(reminders.count, 0);
          expect(await reminders.resolve(token), isNull);
        },
      );
    }
  });
  testWidgets(
    'menu keeps both badges while open, only explicit completion clears each',
    (tester) async {
      // Keep the store and notification queue in the widget test's clock zone.
      now = DateTime(2026, 12, 31, 23, 59);
      gateway = _Notifications();
      novenas = MemoryNovenaBox();
      store = await BiblePlanStore.open(
        MemoryBiblePlanBox(),
        corpus: plans.corpus,
        clock: () => now,
      );
      final starting = store.start(week, actionId: newBiblePlanActionId());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      session = await starting;
      launch();
      addTearDown(container.dispose);
      await novenas.write(
        's:demo',
        jsonEncode(
          const NovenaSession(
            sessionId: 'demo',
            novenaId: 'demo',
            title: 'Навэнна',
            contentVersion: 1,
            startDate: '2026-12-31',
            durationDays: 9,
          ).toMap(),
        ),
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              appBar: AppBar(actions: const [AppOverflowMenu()]),
              body: PlanReminderControl(runId: session.run.id),
            ),
          ),
          GoRoute(
            path: kBiblePlansLocation,
            builder: (_, _) => const Text('opened plans'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: NovenaDayWatcher(
            onRefresh: () {
              container.invalidate(biblePlanTodayProvider);
              reminders.refresh();
            },
            child: MaterialApp.router(routerConfig: router),
          ),
        ),
      );
      Finder key(String k) => find.byKey(Key(k));
      gateway.permission = false;
      await tester.tap(key('plan-reminder-switch'));
      await tester.pumpAndSettle();
      expect(find.textContaining('забароненыя'), findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(key('plan-reminder-switch')).value,
        isFalse,
      );
      await tester.tap(key('app-overflow-open'));
      await tester.pumpAndSettle();
      expect(find.text('Біблійныя планы'), findsOneWidget);
      expect(key('menu-readings-badge'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      gateway.permission = true;
      await tester.tap(key('plan-reminder-switch'));
      await tester.pumpAndSettle();
      await tester.tap(key('app-overflow-open'));
      await tester.pumpAndSettle();
      expect(key('novena-badge'), findsOneWidget);
      expect(key('menu-novenas-badge'), findsOneWidget);
      expect(key('menu-readings-badge'), findsOneWidget);
      await read(0, close: false);
      await tester.pumpAndSettle();
      expect(key('menu-readings-badge'), findsOneWidget);
      await container.read(novenaProvider.notifier).setDay('demo', 1, true);
      await tester.pumpAndSettle();
      expect(key('menu-novenas-badge'), findsNothing);
      expect(key('menu-readings-badge'), findsOneWidget);
      expect(key('novena-badge'), findsOneWidget);
      await tester.tap(find.text('Біблійныя планы'));
      await tester.pumpAndSettle();
      expect(find.text('opened plans'), findsOneWidget);
      expect(reminders.count, 1);
      router.pop();
      await tester.pumpAndSettle();
      final first = week.plan.days.first.id;
      await store.closeDay(
        session,
        dayId: first,
        expectedRev: store.day(session.run.id, first).rev,
        actionId: newBiblePlanActionId(),
      );
      await tester.pumpAndSettle();
      expect(key('novena-badge'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = DateTime(2027, 1, 1, 0, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(reminders.count, 1);
      expect(key('novena-badge'), findsOneWidget);
      await tester.tap(key('app-overflow-open'));
      await tester.pumpAndSettle();
      expect(key('menu-novenas-badge'), findsOneWidget);
      expect(key('menu-readings-badge'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await store.close();
    },
  );
}
