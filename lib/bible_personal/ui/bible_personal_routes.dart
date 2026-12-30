import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/ui/bookmarks_screen.dart';
import 'package:mybrev_flutter/bible_personal/ui/highlights_screen.dart';
import 'package:mybrev_flutter/bible_personal/ui/history_screen.dart';
import 'package:mybrev_flutter/bible_personal/ui/note_detail_screen.dart';
import 'package:mybrev_flutter/bible_personal/ui/note_editor_screen.dart';
import 'package:mybrev_flutter/bible_personal/ui/notes_screen.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_home_screen.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/plans_screen.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/plan_day_screen.dart';
import 'package:mybrev_flutter/bible_plans/reminders/plan_reminders.dart';

/// «Мая Біблія» lives inside the Bible branch: `/bible/personal/...`.
const kBiblePersonalLocation = '/bible/personal';
const kBibleBookmarksLocation = '/bible/personal/bookmarks';
const kBibleNotesLocation = '/bible/personal/notes';
const kBibleHighlightsLocation = '/bible/personal/highlights';
const kBibleHistoryLocation = '/bible/personal/history';
const kBiblePlansLocation = '/bible/personal/plans';

String bibleNoteLocation(String id) => '$kBibleNotesLocation/$id';
String bibleNoteEditLocation(String id) => '$kBibleNotesLocation/$id/edit';

/// The editor of a new note. Only the reference travels in the address,
/// never personal text.
String bibleNewNoteLocation(BibleAnchor anchor) => Uri(
  path: '$kBibleNotesLocation/new',
  queryParameters: {
    'version': anchor.versionId,
    'book': anchor.bookId,
    'chapter': '${anchor.chapter}',
    if (!anchor.isChapter) 'verses': anchor.verses.join(','),
  },
).toString();

BibleAnchor? _anchorFromQuery(Map<String, String> query) {
  final chapter = int.tryParse(query['chapter'] ?? '');
  final verses = <int>[];
  for (final part in (query['verses'] ?? '').split(',')) {
    if (part.isEmpty) continue;
    final verse = int.tryParse(part);
    if (verse == null || verse < 1) return null;
    verses.add(verse);
  }
  final version = query['version'];
  final book = query['book'];
  if (version == null || book == null || chapter == null || chapter < 1) {
    return null;
  }
  return BibleAnchor(
    versionId: version,
    bookId: book,
    chapter: chapter,
    verses: verses,
  );
}

typedef PersonalPageBuilder =
    Page<void> Function(GoRouterState state, Widget child);

/// Child routes of `/bible`; [page] wraps each screen as the branch does.
List<RouteBase> biblePersonalRoutes(PersonalPageBuilder page) => [
  GoRoute(
    path: 'personal',
    pageBuilder: (context, state) =>
        page(state, const BiblePersonalHomeScreen()),
    routes: [
      GoRoute(
        path: 'bookmarks',
        pageBuilder: (context, state) =>
            page(state, const BibleBookmarksScreen()),
      ),
      GoRoute(
        path: 'notes',
        pageBuilder: (context, state) => page(state, const BibleNotesScreen()),
        routes: [
          GoRoute(
            path: 'new',
            pageBuilder: (context, state) => page(
              state,
              BibleNoteEditorScreen(
                anchor: _anchorFromQuery(state.uri.queryParameters),
              ),
            ),
          ),
          GoRoute(
            path: ':id',
            pageBuilder: (context, state) => page(
              state,
              BibleNoteDetailScreen(noteId: state.pathParameters['id']!),
            ),
            routes: [
              GoRoute(
                path: 'edit',
                pageBuilder: (context, state) => page(
                  state,
                  BibleNoteEditorScreen(noteId: state.pathParameters['id']),
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: 'highlights',
        pageBuilder: (context, state) =>
            page(state, const BibleHighlightsScreen()),
      ),
      GoRoute(
        path: 'history',
        pageBuilder: (context, state) =>
            page(state, const BibleHistoryScreen()),
      ),
      // Days and readings open above it without an address of their own.
      GoRoute(
        path: 'plans',
        pageBuilder: (context, state) {
          final target = state.extra;
          return page(
            state,
            target is ReadingDestination
                ? BiblePlanDayScreen(
                    session: target.session,
                    dayId: target.dayId,
                  )
                : const BiblePlansScreen(),
          );
        },
      ),
    ],
  ),
];
