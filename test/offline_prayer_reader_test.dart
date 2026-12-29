import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/dev/prayer_formatting_harness.dart';
import 'package:mybrev_flutter/providers/liturgical_provider.dart';
import 'package:mybrev_flutter/providers/local_prayers_provider.dart';
import 'package:mybrev_flutter/providers/prayer_categories_provider.dart';
import 'package:mybrev_flutter/providers/prayers_provider.dart';
import 'package:mybrev_flutter/providers/priest_access_provider.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:mybrev_flutter/screens/prayer_detail_screen.dart';
import 'package:mybrev_flutter/services/priest_access_gateway.dart';
import 'package:mybrev_flutter/theme/reader.dart';
import 'package:mybrev_flutter/widgets/priest_access_settings_section.dart';
import 'package:mybrev_flutter/widgets/protected_catalog_control.dart';

import '../tool/access_03_smoke.dart' show MemoryCatalog;
import 'priest_access_test.dart' show MemoryStorage, SparkGateway;

class _ReaderGateway extends SparkGateway {
  final delay = Completer<void>();
  int checks = 0;
  @override
  Future<PriestDeviceGrant?> grant(String id) async {
    checks++;
    await delay.future;
    return super.grant(id);
  }

  @override
  Future<PrayerAccessContent> protectedContent(String id) async {
    await pauseContent?.future;
    return const PrayerAccessContent({
      'sample': {
        'title': 'Новая малітва',
        'text': 'Новы тэкст',
        'priestOnly': true,
      },
    }, {});
  }
}

void main() {
  testWidgets(
    'a saved link stays open during a check and replacement, closes on revocation',
    (tester) async {
      final gateway = _ReaderGateway()
        ..uid = 'device'
        ..active = true
        ..exists = true;
      final catalog = MemoryCatalog();
      final controller = PriestAccessController(
        gateway,
        MemoryStorage(),
        offlineStorage: catalog,
      );
      controller.suspend(online: false);
      await controller.initialize();
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(FormattingSettings.new),
          liturgicalSeasonColorProvider.overrideWithValue(Colors.indigo),
          localPrayersProvider.overrideWith(FormattingLocals.new),
          prayersContentProvider.overrideWith((ref) async {}),
          priestAccessProvider.overrideWith((_) => controller),
          protectedCatalogStorageProvider.overrideWithValue(catalog),
        ],
      );

      addTearDown(gateway.close);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const ReaderTypographyScope(
            useSystemFonts: true,
            child: MaterialApp(home: PrayerDetailScreen(prayerId: 'sample')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final reader = find.byKey(const ValueKey('prayer-reader-sample'));
      expect(reader, findsOneWidget);
      await container.read(settingsProvider.notifier).toggleFavorite('sample');
      expect(container.read(favoritePrayersProvider).single.id, 'sample');
      container.read(prayersFilterProvider.notifier).setSearch('цішыні');
      expect(container.read(filteredPrayersProvider).single.id, 'sample');
      expect(
        container.read(prayerMenuCategoriesProvider).single.comment?.content,
        'Тлумачэнне',
      );
      expect(gateway.checks, 0);
      final scroll = find
          .descendant(of: reader, matching: find.byType(Scrollable))
          .first;
      await tester.drag(scroll, const Offset(0, -350));
      await tester.pumpAndSettle();
      final position = tester.state<ScrollableState>(scroll).position;
      final before = position.pixels;
      expect(before, greaterThan(0));
      final checking = controller.resume(online: true);
      await tester.pump();
      expect(gateway.checks, 1);
      expect(gateway.delay.isCompleted, isFalse);
      expect(tester.state<ScrollableState>(scroll).position, same(position));
      expect(position.pixels, before);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      gateway.delay.complete();
      await checking;
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(scroll).position, same(position));
      expect(position.pixels, before);
      expect(
        container.read(favoritePrayersProvider).single.displayTitle,
        'Новая малітва',
      );
      gateway.active = false;
      await controller.refresh();
      await tester.pumpAndSettle();
      expect(reader, findsNothing);
      expect(container.read(favoritePrayersProvider), isEmpty);
      expect(container.read(settingsProvider).favoriteIds, contains('sample'));
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );

  testWidgets(
    'settings offer manual refresh while only the first download shows progress',
    (tester) async {
      final gateway = _ReaderGateway()
        ..uid = 'device'
        ..active = true
        ..exists = true
        ..pauseContent = Completer<void>();
      gateway.delay.complete();
      final catalog = MemoryCatalog()..current = null;
      var now = DateTime.utc(2026, 1, 1);
      final controller = PriestAccessController(
        gateway,
        MemoryStorage(),
        offlineStorage: catalog,
        now: () => now,
      );
      final container = ProviderContainer(
        overrides: [
          priestAccessProvider.overrideWith((_) => controller),
          protectedCatalogStorageProvider.overrideWithValue(catalog),
        ],
      );

      addTearDown(gateway.close);
      await controller.initialize();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: ListViewFixture())),
        ),
      );
      await tester.pump();
      expect(find.text('Спампоўваем малітвы…'), findsOneWidget);
      gateway.pauseContent!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Малітвы даступныя без інтэрнэту'), findsOneWidget);
      gateway.pauseContent = Completer<void>();
      await tester.tap(find.text('Праверыць абнаўленні'));
      await tester.pump();
      expect(gateway.checks, 2);
      expect(controller.state.catalogLoading, isTrue);
      expect(find.text('Доступ актываваны'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byKey(const Key('priest-code')), findsNothing);
      gateway.pauseContent!.complete();
      await tester.pumpAndSettle();
      now = now.add(const Duration(hours: 24));
      await tester.pump(const Duration(hours: 24));
      expect(gateway.checks, 3);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );
}

class ListViewFixture extends StatelessWidget {
  const ListViewFixture({super.key});
  @override
  Widget build(BuildContext context) => ListView(
    children: const [PriestAccessSettingsSection(), ProtectedCatalogControl()],
  );
}
