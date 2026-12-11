// Temporary B9 visual smoke (not committed). No Firebase, no Hive.
// flutter run -d chrome -t tool/b9_gate_smoke.dart --web-port 5238
// Query: ?state=loading|error|notice&theme=light|dark&scale=1|2
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mybrev_flutter/main.dart' show buildAppTheme;
import 'package:mybrev_flutter/providers/prayers_provider.dart';
import 'package:mybrev_flutter/theme/app_theme.dart';
import 'package:mybrev_flutter/theme/app_theme_preference.dart';
import 'package:mybrev_flutter/widgets/prayer_content_gate.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final q = Uri.base.queryParameters;
  final state = q['state'] ?? 'loading';
  final dark = q['theme'] == 'dark';
  final scale = double.tryParse(q['scale'] ?? '1') ?? 1;
  final pref = dark ? AppThemePreference.dark : AppThemePreference.light;
  final schemes = AppPalette.schemesFor(pref);
  final messenger = GlobalKey<ScaffoldMessengerState>();
  runApp(
    ProviderScope(
      overrides: [
        prayersContentProvider.overrideWith((ref) {
          if (state == 'error') {
            return Future<void>.error(StateError('simulated'));
          }
          if (state == 'notice') return Future<void>.value();
          return Completer<void>().future;
        }),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: messenger,
        theme: buildAppTheme(schemes.theme, preference: pref),
        darkTheme: buildAppTheme(schemes.darkTheme, preference: pref),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: PrayerContentGate(
          child: Builder(
            builder: (context) {
              if (state == 'notice') {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  messenger.currentState?.showSnackBar(
                    const SnackBar(
                      duration: Duration(minutes: 5),
                      content: Text(
                        'Службовыя даныя праграмы былі пашкоджаныя і '
                        'створаныя нанова. Налады і ўласныя малітвы не '
                        'закранутыя.',
                      ),
                    ),
                  );
                });
              }
              return const Scaffold(body: Center(child: Text('Каталог')));
            },
          ),
        ),
      ),
    ),
  );
}
