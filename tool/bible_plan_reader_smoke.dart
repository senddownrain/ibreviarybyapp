import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';
import 'package:mybrev_flutter/bible_plans/reader/plan_part_reader.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:mybrev_flutter/main.dart' show buildAppTheme;
import 'package:mybrev_flutter/theme/app_theme_preference.dart';
import 'package:mybrev_flutter/theme/app_theme.dart';

/// Isolated visual check of the plan passage reader:
/// flutter run -d chrome -t tool/bible_plan_reader_smoke.dart --web-port 5243
/// Bundled Bible texts only, storage in memory, no Firebase. Address options:
/// ?dark=1&scale=1.6&step=3
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await Hive.openBox('settings', bytes: Uint8List(0));
  await BibleRepository.preload();
  runApp(
    ProviderScope(
      overrides: [
        biblePersonalBoxProvider.overrideWithValue(MemoryBiblePersonalBox()),
      ],
      child: const _Smoke(),
    ),
  );
}

typedef _Address = (String book, int chapter, int first, int last);

/// Synthetic day: a range, a psalm with two ru parts, a range with a gap.
const _readings = <Map<BiblePlanVersion, List<_Address>>>[
  {
    BiblePlanVersion.bel: [('jn', 1, 1, 14)],
    BiblePlanVersion.ru: [('jo', 1, 1, 14)],
  },
  {
    BiblePlanVersion.bel: [('ps', 147, 1, 999)],
    BiblePlanVersion.ru: [('ps', 146, 1, 999), ('ps', 147, 1, 999)],
  },
  {
    BiblePlanVersion.bel: [('mt', 17, 14, 27)],
    BiblePlanVersion.ru: [('mt', 17, 14, 27)],
  },
];

class _Smoke extends StatefulWidget {
  const _Smoke();

  @override
  State<_Smoke> createState() => _SmokeState();
}

class _SmokeState extends State<_Smoke> {
  final _query = Uri.base.queryParameters;
  final _navigator = GlobalKey<NavigatorState>();
  var _version = BiblePlanVersion.bel;
  late int _reading = (int.tryParse(_query['step'] ?? '') ?? 1) - 1;
  int _part = 0;
  int? _verse;
  bool _failNext = false;

  void _go(int reading, int part) => setState(() {
    _reading = reading;
    _part = part;
    _verse = null;
  });

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _navigator,
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(
      AppPalette.scheme(
        _query['dark'] == '1' ? Brightness.dark : Brightness.light,
      ),
      preference: _query['dark'] == '1'
          ? AppThemePreference.dark
          : AppThemePreference.light,
      platform: TargetPlatform.android,
    ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(
          double.tryParse(_query['scale'] ?? '') ?? 1,
        ),
      ),
      child: child!,
    ),
    home: Builder(
      builder: (context) => Scaffold(
        appBar: AppBar(title: const Text('Праверка чытання плана')),
        body: ListView(
          children: [
            SwitchListTile(
              title: const Text('Памылка наступнага запісу'),
              value: _failNext,
              onChanged: (value) => setState(() => _failNext = value),
            ),
            for (var i = 0; i < _readings.length; i++)
              ListTile(
                title: Text('Тэкст ${i + 1}'),
                onTap: () {
                  _go(i, 0);
                  _open(context);
                },
              ),
          ],
        ),
      ),
    ),
  );

  void _open(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => StatefulBuilder(
        builder: (context, refresh) {
          final parts = _readings[_reading][_version]!;
          final (book, chapter, first, last) = parts[_part];
          return BiblePlanPartReader(
            part: BiblePlanPart(
              version: _version,
              seedSha256: BibleRepository.loadedSeedSha256(_version.name)!,
              bookId: book,
              chapter: chapter,
              sourceReadingIndex: _reading,
              partIndex: _part,
              numbers: [
                for (final verse in BibleRepository.getChapter(
                  _version.name,
                  book,
                  chapter,
                ))
                  if (verse.verse >= first && verse.verse <= last) verse.verse,
              ],
            ),
            partCount: parts.length,
            readingCount: _readings.length,
            initialVerse: _verse,
            onPosition: (verse) => debugPrint('position $verse'),
            onVersionChanged: (version) {
              _version = version;
              _go(_reading, 0);
              refresh(() {});
            },
            onPrevious: _reading == 0
                ? null
                : () {
                    _go(_reading - 1, 0);
                    refresh(() {});
                  },
            onContinue: () async {
              await Future<void>.delayed(const Duration(milliseconds: 300));
              if (_failNext) {
                _failNext = false;
                throw Exception('synthetic');
              }
              if (_part + 1 < parts.length) {
                _go(_reading, _part + 1);
              } else if (_reading + 1 < _readings.length) {
                _go(_reading + 1, 0);
              } else if (context.mounted) {
                Navigator.pop(context);
                return;
              }
              refresh(() {});
            },
          );
        },
      ),
    ),
  );
}
