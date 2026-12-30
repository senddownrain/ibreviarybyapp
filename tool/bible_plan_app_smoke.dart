import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/bible_personal/ui/bible_personal_routes.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/plan_app.dart';
import 'package:mybrev_flutter/bible_plans/reminders/plan_reminders.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_box.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/plan_day_screen.dart';
import 'package:mybrev_flutter/main.dart' show buildAppTheme;
import 'package:mybrev_flutter/novena/novena_providers.dart';
import 'package:mybrev_flutter/novena/novena_session.dart';
import 'package:mybrev_flutter/novena/novena_store.dart';
import 'package:mybrev_flutter/novena/ui/novena_routes.dart';
import 'package:mybrev_flutter/router/router.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/theme/app_theme.dart';
import 'package:mybrev_flutter/theme/app_theme_preference.dart';

/// Visual check of Bible plans in the product router, shell and dock:
///   flutter build web --release -t tool/bible_plan_app_smoke.dart
/// ?dark=1&scale=1.6 before the `#`. No Firebase; the plan and «Мая Біблія»
/// are kept in memory. It is not a product entry.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  final plans = BundledBiblePlans();
  final box = MemoryBiblePlanBox();
  final query = Uri.base.queryParameters;
  final dark = query['dark'] == '1';
  final preference = dark ? AppThemePreference.dark : AppThemePreference.light;
  // ?demo=1 adds synthetic progress and two pending menu items.
  final demo = query['demo'] == '1';
  var now = DateTime(2026, 12, 29, 23, 55);
  final novenas = MemoryNovenaBox();
  final store = await BiblePlanStore.open(
    box,
    corpus: plans.corpus,
    clock: () => demo ? now : DateTime.now(),
  );
  late GoRouter preview;
  if (demo) {
    // No application bootstrap, update scheduler or remote services.
    await Hive.openBox('settings', bytes: Uint8List(0));
    final session = await store.start(
      (await plans.catalog()).plans.firstWhere(
        (p) => p.plan.days.length == 365,
      ),
      actionId: newBiblePlanActionId(),
    );
    for (final index in [0, 2, 3]) {
      final day = session.plan.plan.days[index];
      String? rev;
      for (final (i, reading) in day.readings.indexed) {
        for (final part in reading.partsFor(BiblePlanVersion.bel).indexed) {
          rev = (await store.confirmPart(
            session,
            dayId: day.id,
            reading: i,
            version: BiblePlanVersion.bel,
            part: part.$1,
            actionId: newBiblePlanActionId(),
            expectedRev: rev,
          )).rev;
        }
        if (index == 2) break;
      }
      if (index == 0) {
        await store.closeDay(
          session,
          dayId: day.id,
          actionId: newBiblePlanActionId(),
          expectedRev: rev,
        );
      }
    }
    now = DateTime(2027, 1, 2, 9);
    await store.setReminder(session.run.id, 540);
    await HiveService.settingsBox.put('readingReminders', true);
    await novenas.write(
      's:demo',
      jsonEncode(
        const NovenaSession(
          sessionId: 'demo',
          novenaId: 'demo',
          title: 'Навэнна',
          contentVersion: 1,
          startDate: '2027-01-02',
          durationDays: 9,
        ).toMap(),
      ),
    );
    preview = GoRouter(
      initialLocation: '/bible',
      routes: [
        GoRoute(
          path: '/bible',
          builder: (_, _) => BiblePlanDayScreen(
            session: session,
            dayId: session.plan.plan.days[1].id,
          ),
          routes: biblePersonalRoutes(
            (state, child) => MaterialPage(key: state.pageKey, child: child),
          ),
        ),
        GoRoute(
          path: novenasLocation,
          builder: (_, _) => const Scaffold(body: Text('Мае навэнны')),
        ),
      ],
    );
  } else {
    await HiveService.init();
    router.go('/bible/personal');
    preview = router;
  }
  runApp(
    ProviderScope(
      overrides: [
        ...biblePlanAppOverrides(supported: true),
        biblePersonalBoxProvider.overrideWithValue(MemoryBiblePersonalBox()),
        biblePlanStoreProvider.overrideWith((ref) async => store),
        biblePlanTransportProvider.overrideWithValue(null),
        readingNotificationsProvider.overrideWithValue(_FakeNotifications()),
        if (demo) ...[
          novenaBoxProvider.overrideWithValue(novenas),
          novenaClockProvider.overrideWithValue(() => now),
          biblePlanClockProvider.overrideWithValue(() => now),
        ],
      ],
      child: Consumer(
        builder: (context, ref, _) {
          if (demo) ref.watch(_startProvider);
          return MaterialApp.router(
            debugShowCheckedModeBanner: false,
            routerConfig: preview,
            theme: buildAppTheme(
              AppPalette.scheme(dark ? Brightness.dark : Brightness.light),
              preference: preference,
              platform: TargetPlatform.android,
            ),
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('be')],
            locale: const Locale('be'),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(
                  double.tryParse(query['scale'] ?? '') ?? 1,
                ),
              ),
              child: child!,
            ),
          );
        },
      ),
    ),
  );
}

final _startProvider = FutureProvider<void>((ref) async {
  await ref.read(planRemindersProvider).start((_) {});
});

class _FakeNotifications implements ReadingNotifications {
  @override
  Future<bool> allowed({required bool request}) async => true;
  @override
  Future<void> listen(ValueChanged<String>? onTap) async {}
  @override
  Future<void> replace(List<ReadingAlarm> alarms) async {}
}
