import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/models/psalmody_preferences.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:mybrev_flutter/screens/ora_screen.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/services/liturgical_content_service.dart';
import 'package:mybrev_flutter/theme/app_theme.dart';
import 'package:mybrev_flutter/theme/app_theme_preference.dart';
import 'package:mybrev_flutter/theme/liturgical_document.dart';
import 'package:mybrev_flutter/theme/reader.dart';

class _ReaderSettings extends SettingsNotifier {
  @override
  SettingsState build() => const SettingsState();

  @override
  void setFontSize(double size) {
    state = state.copyWith(fontSize: size);
  }

  @override
  Future<void> setPsalmodyMode(PsalmodyMode mode) async {
    state = state.copyWith(psalmodyMode: mode);
  }
}

void main() {
  late Directory directory;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('be');
    directory = await Directory.systemTemp.createTemp('advent-office-screen-');
    await HiveService.init(path: directory.path, loadBundle: true);
    await HiveService.content.ensureLoaded(kLiturgicalCollections);
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<void> showHour(
    WidgetTester tester,
    DateTime date,
    String hour, {
    ProviderContainer? settings,
    AppThemePreference theme = AppThemePreference.light,
  }) async {
    final content = LiturgicalContentService().contentForDate(date);
    final id = content.options
        .firstWhere((option) => option.ordo?.role == 'primary')
        .dayId!;
    final scheme = AppPalette.schemesFor(theme).theme;
    final child = ReaderTypographyScope(
      useSystemFonts: true,
      child: MaterialApp(
        theme: ThemeData(
          colorScheme: scheme,
          extensions: [AppPalette.colorsFor(theme, scheme.brightness)],
        ),
        home: OraScreen(
          key: ValueKey((date, hour)),
          dayId: id,
          oraType: hour,
          date: date,
        ),
      ),
    );
    await tester.pumpWidget(
      settings == null
          ? ProviderScope(child: child)
          : UncontrolledProviderScope(container: settings, child: child),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Finder antiphons(String phrase) => find.byWidgetPredicate(
    (widget) => widget is Html && (widget.data?.contains(phrase) ?? false),
  );

  for (final (day, hour, phrase) in [
    (28, 'vespers', 'Вось імя Пана прыйдзе здалёк'),
    (29, 'laudes', 'Чувайце, бо не ведаеце'),
    (29, 'morning', 'Чувайце, бо не ведаеце'),
    (29, 'vespers', 'Не бойся, Марыя'),
  ]) {
    testWidgets('Advent B $day November $hour renders both antiphons', (
      tester,
    ) async {
      await showHour(tester, DateTime(2026, 11, day), hour);
      expect(find.text('Антыфона · 2 з 3'), findsOneWidget);
      final texts = antiphons(phrase);
      expect(texts, findsNWidgets(2));
      for (final widget in tester.widgetList<Html>(texts)) {
        final context = tester.element(texts.first);
        expect(widget.style['body']?.color, ReaderTheme.of(context).ink);
        expect(widget.style['body']?.fontWeight, FontWeight.w600);
      }
    });
  }

  testWidgets(
    'manual antiphon survives text settings and starts fresh on date change',
    (tester) async {
      final container = ProviderContainer(
        overrides: [settingsProvider.overrideWith(_ReaderSettings.new)],
      );
      addTearDown(container.dispose);
      final date = DateTime(2026, 11, 29);
      await showHour(tester, date, 'laudes', settings: container);
      final picker = find.widgetWithText(TextButton, 'Антыфона · 2 з 3');
      await tester.ensureVisible(picker);
      await tester.pumpAndSettle();
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('alternative-option-0')));
      await tester.pumpAndSettle();
      expect(antiphons('Калі б гаспадар дому ведаў'), findsNWidgets(2));

      final notifier = container.read(settingsProvider.notifier);
      notifier.setFontSize(24);
      for (final mode in PsalmodyMode.values) {
        await notifier.setPsalmodyMode(mode);
        await showHour(
          tester,
          date,
          'laudes',
          settings: container,
          theme: AppThemePreference.dark,
        );
        expect(antiphons('Калі б гаспадар дому ведаў'), findsNWidgets(2));
      }
      await showHour(
        tester,
        DateTime(2026, 11, 30),
        'laudes',
        settings: container,
      );
      expect(antiphons('Калі б гаспадар дому ведаў'), findsNothing);
      await showHour(tester, date, 'laudes', settings: container);
      expect(antiphons('Чувайце, бо не ведаеце'), findsNWidgets(2));
    },
  );

  for (final hour in ['laudes', 'vespers', 'morning']) {
    testWidgets('St Andrew $hour renders one Pater Noster', (tester) async {
      await showHour(tester, DateTime(2026, 11, 30), hour);
      expect(find.text('Ойча наш.', findRichText: true), findsOneWidget);
      expect(antiphons('Ойча наш.'), findsNothing);
    });
  }

  for (final (hour, expected) in [
    ('laudes', 1),
    ('vespers', 1),
    ('lectionis', 2),
    ('morning', 3),
    ('completorium', 1),
  ]) {
    testWidgets('$hour spaces its responsories after each reading', (
      tester,
    ) async {
      await showHour(tester, DateTime(2026, 11, 29), hour);
      final headings = [
        for (final widget in tester.widgetList<LiturgicalSectionHeading>(
          find.byType(LiturgicalSectionHeading),
        ))
          (
            title: widget.title,
            spaceBefore: widget.spaceBefore,
            spaceAfter: widget.spaceAfter,
          ),
        for (final widget in tester.widgetList<LiturgicalHeadingReferenceRow>(
          find.byType(LiturgicalHeadingReferenceRow),
        ))
          (
            title: widget.title,
            spaceBefore: widget.spaceBefore,
            spaceAfter: widget.spaceAfter,
          ),
      ].where((heading) => heading.title.toLowerCase().endsWith('рэспансорый'));
      expect(headings, hasLength(expected));
      for (final heading in headings) {
        expect(heading.spaceBefore, greaterThan(0));
        expect(heading.spaceAfter, LiturgicalSpacing.responsoryTitleToTurn);
      }
    });
  }
}
