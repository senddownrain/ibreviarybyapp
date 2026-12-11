import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/providers/prayers_provider.dart';
import 'package:mybrev_flutter/widgets/adaptive_app_bar.dart';
import 'package:mybrev_flutter/widgets/loading/app_load_states.dart';

/// Prayer texts are decoded on first use, not at launch. A Prayerbook
/// screen opened directly (a link, a restored route, a quick tap) waits for
/// them here instead of reporting «not found» or an empty list; a failed
/// decode can be tried again.
class PrayerContentGate extends ConsumerWidget {
  const PrayerContentGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final content = ref.watch(prayersContentProvider);
    if (content.hasValue) return child;
    return Scaffold(
      appBar: AdaptiveAppBar.text('Малітоўнік'),
      body: Center(
        child: content.hasError && !content.isLoading
            ? AppErrorState(
                title: 'Не ўдалося адкрыць тэксты малітваў',
                onRetry: () => ref.invalidate(prayersContentProvider),
              )
            : const AppLoadingState(label: 'Адкрываем малітвы…'),
      ),
    );
  }
}
