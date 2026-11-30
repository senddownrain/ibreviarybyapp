// Offline screenshot tour of the liturgical reader on a real device or emulator:
// bundled texts, production router and screens, no Firebase, no network.
//   flutter run -t tool/typography_screens_smoke.dart -d <device>
// The app walks through [_scenes], scrolls to the text of each scene and logs
// «SHOT <name>»; tool/typography_screens.sh captures the device screen then.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/hyphenation/hyphenation_service.dart';
import 'package:mybrev_flutter/hyphenation/justified_hyphen_text.dart';
import 'package:mybrev_flutter/models/psalmody_preferences.dart';
import 'package:mybrev_flutter/providers/connectivity_provider.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:mybrev_flutter/router/router.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/theme/app_theme.dart';
import 'package:mybrev_flutter/theme/ib_colors.dart';

const _base = '/hours/ora/2026-08-27/27-08-sv-monica';

class _Scene {
  const _Scene(
    this.name,
    this.hour, {
    this.find,
    this.dark = false,
    this.fontSize = kDefaultReaderFontSize,
    this.mode = PsalmodyMode.leftBreak,
    this.openIntro = false,
  });

  /// Opens «Уступ да літургіі дня» before the shot.
  final bool openIntro;
  final String name;
  final String hour;

  /// Text to bring to the top third of the screen; null = start of the page.
  final String? find;
  final bool dark;
  final double fontSize;
  final PsalmodyMode mode;
}

final _scenes = <_Scene>[
  const _Scene('laudes-psalm', 'laudes', find: 'Псальм'),
  const _Scene('laudes-pater', 'laudes', find: 'Ойча наш'),
  const _Scene('laudes-responsory', 'laudes', find: 'РЭСПАНСОРЫЙ'),
  const _Scene('vespers-intercessions', 'vespers', find: 'Просьбы'),
  const _Scene('readings-long', 'lectionis', find: 'Другое чытанне'),
  const _Scene('compline-prayer', 'completorium', find: 'Малітва'),
  const _Scene('intro-collapsed', 'laudes'),
  const _Scene('intro-expanded', 'laudes', openIntro: true),
  const _Scene(
    'laudes-psalm-dark-max',
    'laudes',
    find: 'Псальм',
    dark: true,
    fontSize: kMaxReaderFontSize,
  ),
  const _Scene(
    'laudes-psalm-min',
    'laudes',
    find: 'Псальм',
    fontSize: kMinReaderFontSize,
  ),
  const _Scene(
    'readings-long-max',
    'lectionis',
    find: 'Другое чытанне',
    fontSize: kMaxReaderFontSize,
  ),
  for (final mode in PsalmodyMode.values)
    _Scene('mode-${mode.name}', 'vespers', find: 'Псальм', mode: mode),
];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await initializeDateFormatting('be');
  await HiveService.init(detectFirstLaunch: false);
  await HiveService.content.ensureLoaded(kLiturgicalCollections);
  await BelarusianHyphenation.ensureLoaded();
  final container = ProviderContainer(
    overrides: [
      isOfflineProvider.overrideWithValue(true),
      connectivityProvider.overrideWith((ref) => Stream.value(false)),
    ],
  );
  runApp(
    UncontrolledProviderScope(container: container, child: const _SmokeApp()),
  );
  await _tour(container);
}

Future<void> _pause(int milliseconds) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

Future<void> _tour(ProviderContainer container) async {
  const only = String.fromEnvironment('SCENES');
  final settings = container.read(settingsProvider.notifier);
  await _pause(4000);
  for (final scene in _scenes) {
    if (only.isNotEmpty && !only.split(',').contains(scene.name)) continue;
    settings.setThemeMode(scene.dark ? ThemeMode.dark : ThemeMode.light);
    settings.setFontSize(scene.fontSize);
    await settings.setPsalmodyMode(scene.mode);
    router.go('/hours');
    await _pause(500);
    router.go('$_base/${scene.hour}?diocese=minsk-mohilev');
    await _pause(2500);
    final found = scene.find == null || await _scrollTo(scene.find!);
    if (scene.openIntro) _openIntro();
    await _pause(1500);
    debugPrint('SHOT ${scene.name}${found ? '' : ' NOT-FOUND'}');
    await _pause(3000);
  }
  debugPrint('SHOT done');
}

void _openIntro() {
  void visit(Element element) {
    final widget = element.widget;
    if (widget.key == const Key('ora-feast-comment-toggle')) {
      void tap(Element child) {
        final ink = child.widget;
        if (ink is InkWell) {
          ink.onTap?.call();
        } else {
          child.visitChildren(tap);
        }
      }

      element.visitChildren(tap);
      return;
    }
    element.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(visit);
}

/// Pages down the reader until a text containing [needle] is built, then puts
/// it near the top.
Future<bool> _scrollTo(String needle) async {
  for (var step = 0; step < 60; step++) {
    Element? hit;
    ScrollableState? reader;
    void visit(Element element) {
      final widget = element.widget;
      // Prose is drawn by several renderers.
      final text = switch (widget) {
        RichText() => widget.text.toPlainText(),
        EditableText() => widget.controller.text,
        HyphenatedJustifiedText() => widget.text.toPlainText(),
        _ => null,
      };
      if (hit == null &&
          text != null &&
          text
              .replaceAll('\u2060', '')
              .replaceAll('\u00a0', ' ')
              .contains(needle)) {
        hit = element;
      }
      if (element is StatefulElement && element.state is ScrollableState) {
        final state = element.state as ScrollableState;
        if (state.position.axis == Axis.vertical &&
            (reader == null ||
                state.position.maxScrollExtent >
                    reader!.position.maxScrollExtent)) {
          reader = state;
        }
      }
      element.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement!.visitChildren(visit);
    if (hit != null) {
      await Scrollable.ensureVisible(hit!, alignment: .12);
      return true;
    }
    final position = reader?.position;
    if (position == null || position.pixels >= position.maxScrollExtent) {
      return false;
    }
    position.jumpTo(
      (position.pixels + position.viewportDimension * .7).clamp(
        0,
        position.maxScrollExtent,
      ),
    );
    await _pause(350);
  }
  return false;
}

class _SmokeApp extends ConsumerWidget {
  const _SmokeApp();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ThemeData theme(Brightness brightness) => ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: AppPalette.scheme(brightness),
      extensions: [IbColors.forBrightness(brightness)],
    );
    return MaterialApp.router(
      title: 'Typography offline smoke',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: ref.watch(settingsProvider).themeMode,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('be')],
      locale: const Locale('be'),
    );
  }
}
