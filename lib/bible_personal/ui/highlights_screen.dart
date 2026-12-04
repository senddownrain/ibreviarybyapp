import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_personal/bible_highlight_store.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/ui/bookmarks_screen.dart'
    show PersonalSort, PersonalSortButton;
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Groups of one color filter, in Bible order or by the newest known change.
/// Highlights older than the change record have no time: they follow the
/// dated ones in Bible order instead of receiving an invented date.
List<HighlightGroup> visibleHighlights(
  List<HighlightGroup> groups, {
  String? color,
  PersonalSort sort = PersonalSort.bible,
}) {
  final result = [
    for (final group in groups)
      if (color == null || group.color == color) group,
  ];
  if (sort == PersonalSort.newest) {
    final indexed = {for (var i = 0; i < result.length; i++) result[i]: i};
    result.sort((a, b) {
      final at = a.changedAt;
      final bt = b.changedAt;
      if (at != null && bt != null && at != bt) return bt.compareTo(at);
      if (at != null && bt == null) return -1;
      if (at == null && bt != null) return 1;
      return indexed[a]!.compareTo(indexed[b]!);
    });
  }
  return result;
}

class BibleHighlightsScreen extends ConsumerStatefulWidget {
  const BibleHighlightsScreen({super.key});

  @override
  ConsumerState<BibleHighlightsScreen> createState() =>
      _BibleHighlightsScreenState();
}

class _BibleHighlightsScreenState extends ConsumerState<BibleHighlightsScreen> {
  String? _color;
  var _sort = PersonalSort.bible;

  @override
  Widget build(BuildContext context) {
    final highlights = ref.watch(bibleHighlightsProvider);
    final times = ref.watch(
      biblePersonalProvider.select((state) => state.highlightTimes),
    );
    final groups = groupHighlights(highlights, times);
    final items = visibleHighlights(groups, color: _color, sort: _sort);
    final mixed = mixedTranslations(groups.map((group) => group.anchor));
    final hasTimes = groups.any((group) => group.changedAt != null);
    return PersonalPage(
      title: 'Вылучаныя вершы',
      actions: [
        if (hasTimes)
          PersonalSortButton(
            value: _sort,
            options: const {
              PersonalSort.bible: 'Па парадку кніг Бібліі',
              PersonalSort.newest: 'Нядаўна змененыя',
            },
            onChanged: (value) => setState(() => _sort = value),
          ),
      ],
      header: groups.isEmpty
          ? null
          : _ColorFilter(
              value: _color,
              onChanged: (value) => setState(() => _color = value),
            ),
      children: [
        if (groups.isEmpty)
          const PersonalEmptyState(
            icon: PhosphorIconsRegular.highlighter,
            title: 'Вылучаных вершаў пакуль няма',
            message:
                'Націсніце на верш у чытанні і выберыце колер. Тут з’явяцца '
                'ўсе вылучэнні з усіх кніг.',
          )
        else if (items.isEmpty)
          PersonalEmptyState(
            icon: PhosphorIconsRegular.funnelSimple,
            title: 'Няма вершаў гэтага колеру',
            message: 'Выберыце іншы колер або «Усе».',
            actionLabel: 'Паказаць усе',
            onAction: () => setState(() => _color = null),
          )
        else ...[
          if (_sort == PersonalSort.newest &&
              items.any((group) => group.changedAt == null))
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                'Вылучэнні без даты змены паказаны ў канцы ў парадку кніг.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          PersonalGroup(
            children: [
              for (final group in items)
                HighlightTile(
                  key: ValueKey('${group.anchor.key}-${group.color}'),
                  group: group,
                  showTranslation: mixed,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ColorFilter extends StatelessWidget {
  const _ColorFilter({required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ChoiceChip(
            key: const Key('highlight-filter-all'),
            label: const Text('Усе'),
            selected: value == null,
            showCheckmark: false,
            onSelected: (_) => onChanged(null),
          ),
          for (final color in kBibleHighlightColors.entries)
            Semantics(
              button: true,
              selected: value == color.key,
              label: 'Фільтр: ${kBibleHighlightLabels[color.key]}',
              excludeSemantics: true,
              child: Tooltip(
                message: kBibleHighlightNames[color.key],
                child: InkWell(
                  key: Key('highlight-filter-${color.key}'),
                  customBorder: const CircleBorder(),
                  onTap: () => onChanged(value == color.key ? null : color.key),
                  child: SizedBox.square(
                    dimension: 48,
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: color.value,
                          border: Border.all(
                            color: value == color.key
                                ? cs.onSurface
                                : cs.outlineVariant,
                            width: value == color.key ? 2.5 : 1,
                          ),
                        ),
                        child: value == color.key
                            ? const Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class HighlightTile extends ConsumerWidget {
  const HighlightTile({
    super.key,
    required this.group,
    required this.showTranslation,
  });

  final HighlightGroup group;
  final bool showTranslation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final anchor = group.anchor;
    final excerpt = anchorExcerpt(anchor, maxLength: 140);
    final color = kBibleHighlightColors[group.color]!;
    return Semantics(
      label: '${kBibleHighlightNames[group.color]} колер',
      child: InkWell(
        key: Key('highlight-${anchor.key}'),
        onTap: () => openAnchorInBible(context, ref, anchor),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(width: 14),
              Container(
                width: 4,
                margin: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              anchorReference(anchor),
                              style: text.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (showTranslation) ...[
                            const SizedBox(width: 6),
                            TranslationTag(anchor.versionId),
                          ],
                        ],
                      ),
                      if (excerpt.isNotEmpty)
                        Text(
                          excerpt,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodyMedium?.copyWith(height: 1.35),
                        ),
                      Text(
                        [
                          kBibleHighlightNames[group.color]!,
                          if (anchor.verses.length > 1)
                            versesWord(anchor.verses.length),
                          if (group.changedAt != null)
                            personalDate(group.changedAt!),
                        ].join(' · '),
                        style: text.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Center(child: _HighlightMenu(group: group)),
            ],
          ),
        ),
      ),
    );
  }
}

class _HighlightMenu extends ConsumerWidget {
  const _HighlightMenu({required this.group});

  final HighlightGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupMenuButton<String>(
    key: Key('highlight-menu-${group.anchor.key}'),
    tooltip: 'Дзеянні з вылучэннем',
    icon: const PhosphorIcon(PhosphorIconsRegular.dotsThreeVertical),
    onSelected: (value) =>
        _apply(context, ref, value == 'remove' ? null : value),
    itemBuilder: (context) => [
      for (final color in kBibleHighlightColors.entries)
        if (color.key != group.color)
          PopupMenuItem(
            value: color.key,
            child: Row(
              children: [
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: color.value,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'Колер: ${kBibleHighlightNames[color.key]!.toLowerCase()}',
                ),
              ],
            ),
          ),
      PopupMenuItem(
        value: 'remove',
        child: Text(
          group.anchor.verses.length > 1
              ? 'Прыбраць вылучэнне (${versesWord(group.anchor.verses.length)})'
              : 'Прыбраць вылучэнне',
        ),
      ),
    ],
  );

  /// Applies to exactly the verses of this row; undo restores their colors.
  Future<void> _apply(
    BuildContext context,
    WidgetRef ref,
    String? color,
  ) async {
    final controller = ref.read(bibleHighlightsProvider.notifier);
    final chapterKey = group.anchor.chapterKey;
    final previous = {
      for (final verse in group.anchor.verses)
        verse: controller.chapter(chapterKey)[verse],
    };
    final messenger = ScaffoldMessenger.maybeOf(context);
    final done = await runPersonalChange(context, () async {
      await controller.apply(chapterKey, group.anchor.verses, color);
      return true;
    });
    if (done != true) return;
    showPersonalMessageOn(
      messenger,
      color == null ? 'Вылучэнне прыбрана' : 'Колер зменены',
      onUndo: () => controller.restore(chapterKey, previous),
    );
  }
}
