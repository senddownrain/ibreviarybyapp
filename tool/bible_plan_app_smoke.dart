import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/plan_app.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_box.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/main.dart' show buildAppTheme;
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
  await HiveService.init();
  final plans = BundledBiblePlans();
  final box = MemoryBiblePlanBox();
  final query = Uri.base.queryParameters;
  final dark = query['dark'] == '1';
  final preference = dark ? AppThemePreference.dark : AppThemePreference.light;
  router.go('/bible/personal');
  runApp(
    ProviderScope(
      overrides: [
        ...biblePlanAppOverrides(supported: true),
        biblePersonalBoxProvider.overrideWithValue(MemoryBiblePersonalBox()),
        biblePlanStoreProvider.overrideWith(
          (ref) => BiblePlanStore.open(box, corpus: plans.corpus),
        ),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        routerConfig: router,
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
      ),
    ),
  );
}
