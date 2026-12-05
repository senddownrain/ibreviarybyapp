import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/models/prayer.dart';
import 'package:mybrev_flutter/models/prayer_menu_category.dart';
import 'package:mybrev_flutter/providers/prayers_provider.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';

Prayer _catalogPrayer(
  String name, {
  bool? visible,
  List<String> aliases = const [],
  List<String> personalAliases = const [],
}) => Prayer.fromMap({
  'title': 'Сінтэтычная малітва',
  'tags': [name],
  if (visible != null)
    'prayerTagRefs': [
      {
        'id': 'tag_rosary',
        'name': name,
        'visibleInFilters': visible,
        'aliases': aliases,
        if (personalAliases.isNotEmpty) 'personalAliases': personalAliases,
      },
    ],
}, 'server');

void main() {
  test(
    'renaming preserves the filter and hiding clears it without changing grouping',
    () async {
      final initial = StateProvider<List<Prayer>>(
        (_) => [_catalogPrayer('Ружанец')],
      );
      final container = ProviderContainer(
        overrides: [
          prayerCatalogProvider.overrideWith((ref) => ref.watch(initial)),
        ],
      );
      addTearDown(container.dispose);
      final filters = container.read(prayersFilterProvider.notifier);
      filters.toggleTag('Ружанец');
      expect(container.read(prayersFilterProvider).selectedTags, {'Ружанец'});

      final renamed = _catalogPrayer(
        'Святы Ружанец',
        visible: true,
        aliases: const ['Ружанец'],
      );
      container.read(initial.notifier).state = [renamed];
      await container.pump();
      expect(container.read(prayersFilterProvider).selectedTags, {
        'tag_rosary',
      });
      expect(container.read(allTagsProvider).single.name, 'Святы Ружанец');

      final hidden = _catalogPrayer(
        'Святы Ружанец',
        visible: false,
        aliases: const ['Ружанец'],
      );
      container.read(initial.notifier).state = [hidden];
      await container.pump();
      expect(container.read(prayersFilterProvider).selectedTags, isEmpty);
      expect(container.read(allTagsProvider), isEmpty);
      final personal = PrayerMenuCategory.personal(
        const UserCategory(id: 'personal', name: 'Падборка', tags: ['Ружанец']),
      );
      expect(
        prayerBelongsToCategory(hidden, personal, const SettingsState()),
        isTrue,
      );
      final global = PrayerMenuCategory.global('folder', {
        'tags': ['Святы Ружанец'],
      });
      expect(
        prayerBelongsToCategory(hidden, global, const SettingsState()),
        isTrue,
      );
    },
  );

  test(
    'merge history matches only the original personal assignments',
    () {
      final moved = _catalogPrayer(
        'Мэтавы тэг',
        visible: true,
        personalAliases: const ['Зыходны тэг'],
      );
      final targetOnly = _catalogPrayer('Мэтавы тэг', visible: true);
      final personal = PrayerMenuCategory.personal(
        const UserCategory(
          id: 'personal',
          name: 'Падборка',
          tags: ['Зыходны тэг'],
        ),
      );
      final global = PrayerMenuCategory.global('folder', {
        'tags': ['Зыходны тэг'],
      });

      expect(
        prayerBelongsToCategory(moved, personal, const SettingsState()),
        isTrue,
      );
      expect(
        prayerBelongsToCategory(targetOnly, personal, const SettingsState()),
        isFalse,
      );
      expect(
        prayerBelongsToCategory(moved, global, const SettingsState()),
        isFalse,
      );
      expect(reconcileTagSelection({'Зыходны тэг'}, moved.filterTags), isEmpty);
      expect(moved.filterTags.single.toMap()['personalAliases'], ['Зыходны тэг']);
      expect(targetOnly.filterTags.single.toMap().containsKey('personalAliases'), isFalse);
    },
  );

  test(
    'canonical deletion and incomplete metadata preserve independent local tags',
    () {
      final malformed = Prayer.fromMap({
        'tags': ['Ружанец'],
        'prayerTagRefs': const [],
      }, 'incomplete');
      const local = Prayer(
        id: 'local-prayer',
        title: 'Мая малітва',
        tags: ['Ружанец'],
        isLocal: true,
      );
      expect(malformed.filterTags, isEmpty);
      expect(local.filterTags.single.id, 'local:Ружанец');
      expect(reconcileTagSelection({'tag_rosary'}, local.filterTags), isEmpty);
      expect(
        filterAndSortPrayers(
          [malformed, local],
          const PrayersFilter(selectedTags: {'local:Ружанец'}),
          const [],
        ).map((prayer) => prayer.id),
        ['local-prayer'],
      );
    },
  );
}
