import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_models.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_store.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_home_screen.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/navigation/bible_navigation.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

enum _HistoryAction { toggle, clear }

class BibleHistoryScreen extends ConsumerWidget {
  const BibleHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(biblePersonalProvider);
    final now = ref.watch(biblePersonalClockProvider)();
    final versionId = ref.watch(settingsProvider).bibleVersionId;
    final last = lastReadingLocation(versionId);
    final mixed = mixedTranslations(state.history.map((e) => e.anchor));
    final days = <String, List<BibleHistoryEntry>>{};
    for (final entry in state.history) {
      days.putIfAbsent(entry.day, () => []).add(entry);
    }
    final dayKeys = days.keys.toList()..sort((a, b) => b.compareTo(a));
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return PersonalPage(
      title: 'Гісторыя чытання',
      actions: [
        PopupMenuButton<_HistoryAction>(
          key: const Key('history-menu'),
          tooltip: 'Налады гісторыі',
          icon: const PhosphorIcon(PhosphorIconsRegular.dotsThreeVertical),
          onSelected: (action) => _run(context, ref, action, state),
          itemBuilder: (context) => [
            CheckedPopupMenuItem(
              key: const Key('history-toggle'),
              value: _HistoryAction.toggle,
              checked: state.historyEnabled,
              child: const Text('Захоўваць гісторыю чытання'),
            ),
            PopupMenuItem(
              key: const Key('history-clear'),
              value: _HistoryAction.clear,
              enabled: state.history.isNotEmpty,
              // Match the checkmark slot of CheckedPopupMenuItem above.
              child: const Padding(
                padding: EdgeInsetsDirectional.only(start: 40),
                child: Text('Ачысціць гісторыю'),
              ),
            ),
          ],
        ),
      ],
      children: [
        if (last != null) ...[
          const PersonalSectionLabel('Апошняе месца чытання'),
          PersonalGroup(
            children: [
              _HistoryRow(
                key: const Key('history-last-place'),
                icon: PhosphorIconsRegular.bookOpenText,
                title:
                    BibleRepository.getBook(
                      last.versionId,
                      last.bookId,
                    )?.name ??
                    last.bookId,
                subtitle: '${last.chapter} раздзел',
                versionId: mixed ? last.versionId : null,
                onTap: () => context.go(BibleNavigation.route(last)),
              ),
            ],
          ),
        ],
        if (!state.historyEnabled)
          Padding(
            key: const Key('history-disabled'),
            padding: const EdgeInsets.fromLTRB(4, 20, 4, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Гісторыя не запісваецца',
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Новыя адкрыцці раздзелаў не захоўваюцца. Ранейшыя запісы '
                  'застаюцца да ачысткі або $kBibleHistoryDays дзён. Месца, '
                  'дзе вы спыніліся, працуе як і раней.',
                  style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                FilledButton.tonal(
                  key: const Key('history-enable'),
                  onPressed: () => runPersonalChange(
                    context,
                    () => ref
                        .read(biblePersonalProvider.notifier)
                        .setHistoryEnabled(true),
                  ),
                  child: const Text('Уключыць гісторыю'),
                ),
              ],
            ),
          ),
        if (state.history.isEmpty && state.historyEnabled)
          const PersonalEmptyState(
            icon: PhosphorIconsRegular.clockCounterClockwise,
            title: 'Гісторыя пакуль пустая',
            message:
                'Тут з’явяцца раздзелы, якія вы адкрываеце ў Бібліі, за '
                'апошнія $kBibleHistoryDays дзён.',
          ),
        for (final day in dayKeys) ...[
          PersonalSectionLabel(historyDayLabel(day, now)),
          PersonalGroup(
            children: [
              for (final entry in days[day]!)
                _HistoryRow(
                  key: Key('history-${entry.key}'),
                  icon: PhosphorIconsRegular.clockCounterClockwise,
                  title:
                      BibleRepository.getBook(
                        entry.versionId,
                        entry.bookId,
                      )?.name ??
                      'Кніга «${entry.bookId}»',
                  subtitle: '${entry.chapter} раздзел',
                  trailing: personalTime(entry.lastOpenedAt),
                  versionId: mixed ? entry.versionId : null,
                  onTap: () {
                    if (!anchorAvailable(entry.anchor)) {
                      openAnchorInBible(context, ref, entry.anchor);
                      return;
                    }
                    ref
                        .read(settingsProvider.notifier)
                        .setBibleVersion(entry.versionId);
                    // The reader restores its saved position, or the start.
                    context.go(
                      BibleNavigation.route(
                        BibleLocation(
                          versionId: entry.versionId,
                          bookId: entry.bookId,
                          chapter: entry.chapter,
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    _HistoryAction action,
    BiblePersonalState state,
  ) async {
    final controller = ref.read(biblePersonalProvider.notifier);
    switch (action) {
      case _HistoryAction.toggle:
        await runPersonalChange(
          context,
          () => controller.setHistoryEnabled(!state.historyEnabled),
        );
      case _HistoryAction.clear:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Ачысціць гісторыю?'),
            content: const Text(
              'Спіс адкрытых раздзелаў будзе выдалены. Закладкі, нататкі, '
              'вылучэнні і месца, дзе вы спыніліся, застануцца.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Скасаваць'),
              ),
              FilledButton(
                key: const Key('history-clear-confirm'),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Ачысціць'),
              ),
            ],
          ),
        );
        if (confirmed != true || !context.mounted) return;
        await runPersonalChange(context, controller.clearHistory);
    }
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
    this.versionId,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? trailing;
  final String? versionId;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Row(
            children: [
              PersonalRowIcon(icon),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: text.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (versionId != null) ...[
                const SizedBox(width: 6),
                TranslationTag(versionId!),
              ],
              if (trailing != null) ...[
                const SizedBox(width: 10),
                Text(
                  trailing!,
                  style: text.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
