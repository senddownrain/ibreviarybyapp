class PrayerTag {
  const PrayerTag({
    required this.id,
    required this.name,
    this.visibleInFilters = true,
    this.aliases = const [],
  });

  final String id;
  final String name;
  final bool visibleInFilters;
  final List<String> aliases;

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'visibleInFilters': visibleInFilters,
    'aliases': aliases,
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
          ),
    ];
  }
}
