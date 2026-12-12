import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'package:mybrev_flutter/navigation/app_navigation.dart';
import 'package:mybrev_flutter/theme/platform_design.dart';
import 'package:mybrev_flutter/theme/ui_typography.dart';
import 'package:mybrev_flutter/widgets/reader/reader_scaffold.dart';

class AppNavigationDock extends StatelessWidget {
  const AppNavigationDock({
    super.key,
    required this.activeBranch,
    required this.mode,
    required this.seasonColor,
    required this.onSelect,
    required this.onExpand,
  });

  final AppBranch activeBranch;
  final ReaderChromeMode mode;

  /// Kept for existing callers; the global dock uses neutral chrome colors.
  final Color seasonColor;
  final ValueChanged<AppBranch> onSelect;
  final VoidCallback onExpand;

  static const _items =
      <({String label, PhosphorIconData icon, PhosphorIconData selected})>[
        (
          label: 'Літургія',
          icon: PhosphorIconsRegular.sunHorizon,
          selected: PhosphorIconsFill.sunHorizon,
        ),
        (
          label: 'Чытанні',
          icon: PhosphorIconsRegular.bookOpenText,
          selected: PhosphorIconsFill.bookOpenText,
        ),
        (
          label: 'Малітоўнік',
          icon: PhosphorIconsRegular.handsPraying,
          selected: PhosphorIconsFill.handsPraying,
        ),
        (
          label: 'Біблія',
          icon: PhosphorIconsRegular.bookOpen,
          selected: PhosphorIconsFill.bookOpen,
        ),
      ];

  @override
  Widget build(BuildContext context) {
    if (mode == ReaderChromeMode.hidden) {
      return const SizedBox.shrink(key: Key('app-dock-hidden'));
    }
    final ios = usesCupertinoGlass(context);
    final platformKey = Key(ios ? 'app-dock-ios' : 'app-dock-android');
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final systemNavigationStripColor = Theme.of(
      context,
    ).colorScheme.surface.withValues(alpha: 0.72);
    return Container(
      key: platformKey,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            systemNavigationStripColor.withValues(alpha: 0),
            systemNavigationStripColor.withValues(alpha: ios ? 0.42 : 0.50),
            systemNavigationStripColor.withValues(alpha: 0.72),
          ],
          stops: const [0, 0.55, 1],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
            child: mode == ReaderChromeMode.full
                ? _FullDock(
                    activeBranch: activeBranch,
                    items: _items,
                    onSelect: onSelect,
                  )
                : _CompactDock(
                    item: _items[activeBranch.index],
                    onExpand: onExpand,
                  ),
          ),
          SizedBox(
            key: const Key('app-dock-system-navigation-strip'),
            height: bottom,
            child: ColoredBox(color: systemNavigationStripColor),
          ),
        ],
      ),
    );
  }
}

class _FullDock extends StatelessWidget {
  const _FullDock({
    required this.activeBranch,
    required this.items,
    required this.onSelect,
  });

  final AppBranch activeBranch;
  final List<({String label, PhosphorIconData icon, PhosphorIconData selected})>
  items;
  final ValueChanged<AppBranch> onSelect;

  @override
  Widget build(BuildContext context) {
    final ios = usesCupertinoGlass(context);
    final style = UiTypography.dockLabel(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: AdaptiveChromeSurface(
        key: const Key('app-dock-full'),
        role: ChromeSurfaceRole.navigation,
        borderRadius: BorderRadius.circular(ios ? 30 : 24),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final painter = TextPainter(
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              locale: Localizations.maybeLocaleOf(context),
            );
            // Measure the selected weight for every label so branch changes
            // cannot reflow the dock.
            final selectedStyle = style.copyWith(fontWeight: FontWeight.w700);
            var minColumnWidth = 48.0;
            for (final item in items) {
              painter.text = TextSpan(text: item.label, style: selectedStyle);
              painter.layout();
              final width =
                  painter.width + _DockDestination.horizontalPadding * 2;
              if (width > minColumnWidth) minColumnWidth = width;
            }
            painter.dispose();
            final columns = switch (constraints.maxWidth / minColumnWidth) {
              >= 4 => 4,
              >= 2 => 2,
              _ => 1,
            };
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var start = 0; start < items.length; start += columns)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (
                          var index = start;
                          index < start + columns;
                          index++
                        )
                          Expanded(
                            child: _DockDestination(
                              item: items[index],
                              labelStyle: style,
                              selected: index == activeBranch.index,
                              onTap: () => onSelect(AppBranch.values[index]),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DockDestination extends StatelessWidget {
  const _DockDestination({
    required this.item,
    required this.labelStyle,
    required this.selected,
    required this.onTap,
  });

  final ({String label, PhosphorIconData icon, PhosphorIconData selected}) item;
  final TextStyle labelStyle;
  final bool selected;
  final VoidCallback onTap;

  static const horizontalPadding = 4.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ios = usesCupertinoGlass(context);
    return Semantics(
      selected: selected,
      button: true,
      label: item.label,
      child: InkResponse(
        key: Key('app-destination-${item.label}'),
        onTap: onTap,
        containedInkWell: true,
        highlightShape: BoxShape.rectangle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: 5,
            ),
            child: DecoratedBox(
              decoration: selected
                  ? BoxDecoration(
                      color: ios
                          ? colorScheme.primary.withValues(alpha: 0.13)
                          : colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(18),
                    )
                  : const BoxDecoration(),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  PhosphorIcon(
                    selected ? item.selected : item.icon,
                    size: 22,
                    color: selected
                        ? (ios
                              ? colorScheme.primary
                              : colorScheme.onSecondaryContainer)
                        : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 2),
                  ExcludeSemantics(
                    child: Text(
                      item.label,
                      textAlign: TextAlign.center,
                      style: labelStyle.copyWith(
                        fontWeight: selected
                            ? FontWeight.w700
                            : labelStyle.fontWeight,
                        color: selected
                            ? colorScheme.onSurface
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactDock extends StatelessWidget {
  const _CompactDock({required this.item, required this.onExpand});

  final ({String label, PhosphorIconData icon, PhosphorIconData selected}) item;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AdaptiveChromeSurface(
      key: const Key('app-dock-compact'),
      role: ChromeSurfaceRole.navigation,
      borderRadius: BorderRadius.circular(28),
      child: Semantics(
        button: true,
        label: '${item.label}. Паказаць усе раздзелы',
        child: InkWell(
          key: const Key('app-dock-expand'),
          onTap: onExpand,
          borderRadius: BorderRadius.circular(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PhosphorIcon(item.selected, size: 23, color: cs.primary),
                  const SizedBox(width: 9),
                  Flexible(
                    child: ExcludeSemantics(
                      child: Text(
                        item.label,
                        style: UiTypography.button(
                          context,
                        ).copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  const Icon(Icons.keyboard_arrow_up_rounded, size: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
