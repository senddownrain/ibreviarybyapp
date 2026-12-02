import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:mybrev_flutter/constants/compendium.dart';
import 'package:mybrev_flutter/providers/compendium_provider.dart';
import 'package:mybrev_flutter/theme/platform_design.dart';

/// Two independent actions: ordinary Back and a direct return to the
/// four-part contents, discarding the nested Compendium navigation history.
class CompendiumContentsPill extends ConsumerWidget {
  const CompendiumContentsPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cupertino = usesCupertinoGlass(context);

    return AdaptiveChromeSurface(
      role: ChromeSurfaceRole.group,
      borderRadius: BorderRadius.circular(24),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 224),
          child: SizedBox(
            height: 48,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 48,
                  child: IconButton(
                    key: const Key('reader-chrome-back'),
                    tooltip: 'Назад',
                    onPressed: () => Navigator.maybePop(context),
                    icon: Icon(
                      cupertino
                          ? Icons.arrow_back_ios_new
                          : Icons.arrow_back_rounded,
                      size: cupertino ? 18 : 22,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  indent: 9,
                  endIndent: 9,
                  color: cs.outlineVariant,
                ),
                Flexible(
                  child: Tooltip(
                    message: 'Да зместу Кампендыя',
                    child: InkWell(
                      key: const Key('compendium-contents-action'),
                      onTap: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        // Unlike ordinary Back, contents always shows the
                        // four parts rather than the previous search results.
                        ref.read(compendiumSearchQueryProvider.notifier).set('');
                        context.go(compendiumLocation());
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Align(
                          widthFactor: 1,
                          child: Text(
                            'Кампендый',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
