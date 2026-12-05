class PrayerTag {
  const PrayerTag({
    required this.id,
    required this.name,
    this.visibleInFilters = true,
    this.aliases = const [],
    this.personalAliases = const [],
  });

  final String id;
  final String name;
  final bool visibleInFilters;
  final List<String> aliases;

  /// Prior grouping names of this assignment after a merge. Filter selection
  /// uses [aliases] only, since the target may also label other prayers.
  final List<String> personalAliases;

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'visibleInFilters': visibleInFilters,
    'aliases': aliases,
    if (personalAliases.isNotEmpty) 'personalAliases': personalAliases,
  };

  static List<PrayerTag>? decode(
    Map<String, dynamic> data,
    List<String> assigned,
  ) {
    if (!data.containsKey('prayerTagRefs')) return null;
    final raw = data['prayerTagRefs'];
    if (raw is! List) return const [];
    return [
      for (final entry in raw)
        if (entry is Map &&
            entry['id'] is String &&
            (entry['id'] as String).isNotEmpty &&
            entry['name'] is String &&
            assigned.contains(entry['name']) &&
            entry['visibleInFilters'] is bool &&
            entry['aliases'] is List &&
            (entry['aliases'] as List).every((alias) => alias is String))
          PrayerTag(
            id: entry['id'] as String,
            name: entry['name'] as String,
            visibleInFilters: entry['visibleInFilters'] as bool,
            aliases: List<String>.from(entry['aliases'] as List),
            personalAliases: switch (entry['personalAliases']) {
              final List values when values.every((value) => value is String) =>
                List<String>.from(values),
              _ => const [],
            },
          ),
    ];
  }
}
