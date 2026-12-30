import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/journey_hooks.dart';
import 'package:mybrev_flutter/novena/novena_providers.dart';
import 'package:mybrev_flutter/novena/ui/novena_colors.dart';

/// What the shared overflow menu needs to know. Menus built without a
/// provider scope (isolated hosts) have no novenas.
bool novenaMenuHasActive(BuildContext context) {
  final scope = context
      .getElementForInheritedWidgetOfExactType<UncontrolledProviderScope>();
  if (scope == null) return false;
  final container = (scope.widget as UncontrolledProviderScope).container;
  return container.read(novenaBoxProvider) != null &&
      container.read(novenaProvider).active.isNotEmpty;
}

bool plansInMenu(BuildContext context) {
  final scope = context
      .getElementForInheritedWidgetOfExactType<UncontrolledProviderScope>();
  if (scope == null) return false;
  final container = (scope.widget as UncontrolledProviderScope).container;
  return container.read(biblePlansAvailableProvider) &&
      container.read(hasActiveBiblePlansProvider);
}

enum MenuTask { novenas, readings, all }

class PendingBadge extends ConsumerWidget {
  const PendingBadge(this.task, {super.key});
  final MenuTask task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final novenas =
        task == MenuTask.readings || ref.watch(novenaBoxProvider) == null
        ? 0
        : ref
              .watch(novenaProvider)
              .needingAction(ref.watch(novenaTodayProvider));
    final plans =
        task == MenuTask.novenas || !ref.watch(biblePlansAvailableProvider)
        ? 0
        : ref.watch(pendingBiblePlansProvider).valueOrNull ?? 0;
    final count = novenas + plans;
    if (count == 0) return const SizedBox.shrink();
    final colors = NovenaColors(Theme.of(context).colorScheme);
    return IgnorePointer(
      child: Semantics(
        label: [
          if (novenas > 0) 'Навэнны на сёння: $novenas',
          if (plans > 0) 'Біблійныя планы на сёння: $plans',
        ].join(', '),
        excludeSemantics: true,
        child: Container(
          key: task == MenuTask.all
              ? const Key('novena-badge')
              : Key('menu-${task.name}-badge'),
          constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: colors.badge,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              '$count',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: colors.badgeInk,
                fontSize: 11,
                height: 1.2,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NovenaMenuBadge extends StatelessWidget {
  const NovenaMenuBadge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (context
            .getElementForInheritedWidgetOfExactType<
              UncontrolledProviderScope
            >() ==
        null) {
      return child;
    }
    return Stack(
      children: [
        child,
        const Positioned(top: 3, right: 3, child: PendingBadge(MenuTask.all)),
      ],
    );
  }
}
