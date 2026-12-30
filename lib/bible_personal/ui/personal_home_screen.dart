import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/ui/bible_personal_routes.dart';
import 'package:mybrev_flutter/bible_personal/ui/bookmarks_screen.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/ui/notes_screen.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/journey_hooks.dart';
import 'package:mybrev_flutter/bible_plans/ui/plans_entry.dart';
import 'package:mybrev_flutter/navigation/bible_navigation.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// The last chapter read in the current translation (the reader's own
/// persisted location), or null when there is none or it is not valid.
BibleLocation? lastReadingLocation(String versionId) {
  if (!HiveService.isSettingsReady) return null;
  final saved = HiveService.settingsBox.get(
    BibleNavigation.lastLocationKey(versionId),
  );
  if (saved is! Map) return null;
  final book = BibleRepository.getBook(versionId, '${saved['bookId']}');
  final chapter = int.tryParse('${saved['chapter']}');
  if (book == null || chapter == null) return null;
  if (chapter < 1 || chapter > book.chapterCount) return null;
  return BibleLocation(versionId: versionId, bookId: book.id, chapter: chapter);
}

class BiblePersonalHomeScreen extends ConsumerWidget {
  const BiblePersonalHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(biblePersonalProvider);
    final highlights = ref.watch(bibleHighlightsProvider);
    final highlightCount = highlights.values.fold<int>(
      0,
      (sum, verses) => sum + verses.length,
    );
    final versionId = ref.watch(settingsProvider).bibleVersionId;
    final last = lastReadingLocation(versionId);
    final empty =
        state.bookmarks.isEmpty && state.notes.isEmpty && highlightCount == 0;
    // A translation label wherever a save is not in the reader's translation
    // or the rows mix translations.
    bool labelled(Iterable<BibleAnchor> anchors) =>
        mixedTranslations(anchors) ||
        anchors.any((anchor) => anchor.versionId != versionId);
    final mixed = labelled(state.bookmarks.take(3).map((item) => item.anchor));

    return PersonalPage(
      title: 'Мая Біблія',
      scrollKey: const PageStorageKey('bible-personal-home'),
      children: [
        _ContinueCard(location: last),
        const SizedBox(height: 12),
        if (ref.watch(biblePlansAvailableProvider)) ...[
          const BiblePlansEntry(location: kBiblePlansLocation),
          const SizedBox(height: 12),
        ],
        _SectionGrid(
          items: [
            _SectionItem(
              key: const Key('personal-open-bookmarks'),
              icon: PhosphorIconsRegular.bookmarkSimple,
              title: 'Закладкі',
              count: state.bookmarks.length,
              location: kBibleBookmarksLocation,
            ),
            _SectionItem(
              key: const Key('personal-open-notes'),
              icon: PhosphorIconsRegular.notePencil,
              title: 'Нататкі',
              count: state.notes.length,
              location: kBibleNotesLocation,
            ),
            _SectionItem(
              key: const Key('personal-open-highlights'),
              icon: PhosphorIconsRegular.highlighter,
              title: 'Вылучаныя вершы',
              count: highlightCount,
              location: kBibleHighlightsLocation,
            ),
            const _SectionItem(
              key: Key('personal-open-history'),
              icon: PhosphorIconsRegular.clockCounterClockwise,
              title: 'Гісторыя чытання',
              location: kBibleHistoryLocation,
            ),
          ],
        ),
        if (!state.available)
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 16, 4, 0),
            child: Text(kPersonalSaveError),
          )
        else if (empty)
          Padding(
            key: const Key('personal-home-hint'),
            padding: const EdgeInsets.fromLTRB(4, 20, 4, 0),
            child: Text(
              'Націсніце на верш, каб дадаць закладку, нататку або вылучыць '
              'яго колерам. Увесь раздзел можна захаваць праз меню «⋯» у '
              'чытанні.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (state.bookmarks.isNotEmpty) ...[
          PersonalSectionLabel(
            'Апошнія закладкі',
            trailing: TextButton(
              key: const Key('personal-all-bookmarks'),
              onPressed: () => context.push(kBibleBookmarksLocation),
              child: const Text('Усе'),
            ),
          ),
          PersonalGroup(
            children: [
              for (final bookmark in state.bookmarks.take(3))
                BookmarkTile(
                  bookmark: bookmark,
                  showTranslation: mixed,
                  compact: true,
                ),
            ],
          ),
        ],
        if (state.notes.isNotEmpty) ...[
          const PersonalSectionLabel('Апошняя нататка'),
          PersonalGroup(
            children: [
              NoteTile(
                note: state.notes.first,
                showTranslation: labelled([state.notes.first.anchor]),
                compact: true,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ContinueCard extends ConsumerWidget {
  const _ContinueCard({required this.location});

  final BibleLocation? location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final place = location;
    final book = place == null
        ? null
        : BibleRepository.getBook(place.versionId, place.bookId);
    final title = book == null || place == null
        ? 'Пачаць чытанне'
        : '${book.name}, ${place.chapter} раздзел';
    return PersonalGroup(
      children: [
        InkWell(
          key: const Key('personal-continue'),
          onTap: () {
            if (place == null) {
              context.go('/bible');
            } else {
              // Without a verse: the reader restores its own saved position.
              context.go(BibleNavigation.route(place));
            }
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(
              children: [
                PersonalRowIcon(
                  PhosphorIconsRegular.bookOpenText,
                  color: cs.tertiary,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Працягнуць чытанне',
                        style: text.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        title,
                        style: text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (place != null)
                        Text(
                          kBibleVersionMeta[place.versionId]?.name ?? '',
                          style: text.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionItem extends StatelessWidget {
  const _SectionItem({
    super.key,
    required this.icon,
    required this.title,
    required this.location,
    this.count,
  });

  final IconData icon;
  final String title;
  final String location;

  /// Shown only when there is something to count.
  final int? count;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final value = count ?? 0;
    return Material(
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant, width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        label: value > 0 ? '$title, $value' : title,
        excludeSemantics: true,
        child: InkWell(
          onTap: () => context.push(location),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: Row(
                children: [
                  PhosphorIcon(icon, size: 22, color: cs.tertiary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ),
                  if (value > 0) ...[
                    const SizedBox(width: 6),
                    Text(
                      '$value',
                      style: text.labelLarge?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two columns; one column on a narrow screen or with large text.
class _SectionGrid extends StatelessWidget {
  const _SectionGrid({required this.items});

  final List<Widget> items;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
      final columns = constraints.maxWidth / scale < 300 ? 1 : 2;
      if (columns == 1) {
        return Column(
          children: [
            for (final item in items) ...[item, const SizedBox(height: 8)],
          ],
        );
      }
      return Column(
        children: [
          for (var i = 0; i < items.length; i += 2) ...[
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: items[i]),
                  const SizedBox(width: 8),
                  Expanded(
                    child: i + 1 < items.length
                        ? items[i + 1]
                        : const SizedBox(),
                  ),
                ],
              ),
            ),
            if (i + 2 < items.length) const SizedBox(height: 8),
          ],
        ],
      );
    },
  );
}
