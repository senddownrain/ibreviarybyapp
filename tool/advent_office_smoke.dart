// Runs the production Hours routes against the bundled offline corpus.
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/providers/connectivity_provider.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:mybrev_flutter/router/router.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/services/liturgical_content_service.dart';
import 'package:mybrev_flutter/theme/app_theme.dart';
import 'package:mybrev_flutter/theme/app_theme_preference.dart';

@JS('adventOfficeText')
external set _textBridge(JSFunction callback);

@JS('adventOfficeScroll')
external set _scrollBridge(JSFunction callback);

List<({Element element, String text})> _readerText() {
  final result = <({Element element, String text})>[];
  void visit(Element element) {
    if (element.widget case Offstage(offstage: true)) return;
    final text = switch (element.widget) {
      Text(:final data, :final textSpan) => data ?? textSpan?.toPlainText(),
      RichText(:final text) => text.toPlainText(),
      _ => null,
    };
    if (text != null && text.trim().isNotEmpty) {
      result.add((element: element, text: text));
      if (element.widget is Text) return;
    }
    element.visitChildElements(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildElements(visit);
  return result;
}

Future<bool> _scroll(String needle, int index) async {
  final matches = _readerText()
      .where((item) => item.text.contains(needle))
      .toList();
  if (index >= matches.length) return false;
  await Scrollable.ensureVisible(matches[index].element, alignment: .20);
  return true;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await initializeDateFormatting('be');
  await HiveService.init(detectFirstLaunch: false);
  await HiveService.content.ensureLoaded(kLiturgicalCollections);
  final container = ProviderContainer(
    overrides: [
      isOfflineProvider.overrideWithValue(true),
      connectivityProvider.overrideWith((ref) => Stream.value(false)),
    ],
  );
  final query = Uri.base.queryParameters;
  final date = DateTime.parse(query['date'] ?? '2026-11-29');
  final iso = date.toIso8601String().substring(0, 10);
  final hour = query['hour'] ?? 'laudes';
  final diocese = query['diocese'] ?? 'minsk-mohilev';
  final content = LiturgicalContentService().contentForDate(
    date,
    diocese: diocese,
  );
  final dayId = content.options
      .firstWhere((option) => option.ordo?.role == 'primary')
      .dayId!;
  final settings = container.read(settingsProvider.notifier);
  await settings.setThemePreference(
    AppThemePreference.fromStorage(query['theme'] ?? 'light'),
  );
  settings.setFontSize(
    query['scale'] == 'large' ? kMaxReaderFontSize : kDefaultReaderFontSize,
  );
  SemanticsBinding.instance.ensureSemantics();
  _textBridge = (() => jsonEncode(
    _readerText().map((item) => item.text).toList(),
  ).toJS).toJS;
  _scrollBridge = ((JSString needle, JSNumber index) => _scroll(
    needle.toDart,
    index.toDartInt,
  ).toJS).toJS;
  router.go('/hours/ora/$iso/$dayId/$hour?diocese=$diocese');
  runApp(
    UncontrolledProviderScope(container: container, child: const _SmokeApp()),
  );
}

class _SmokeApp extends ConsumerWidget {
  const _SmokeApp();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final preference = settings.themePreference;
    final schemes = AppPalette.schemesFor(preference);
    ThemeData theme(ColorScheme scheme) => ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      extensions: [AppPalette.colorsFor(preference, scheme.brightness)],
    );
    return MaterialApp.router(
      routerConfig: router,
      theme: theme(schemes.theme),
      darkTheme: theme(schemes.darkTheme),
      themeMode: settings.themeMode,
      debugShowCheckedModeBanner: false,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('be')],
      locale: const Locale('be'),
    );
  }
}
