enum BiblePlanVersion { bel, ru }

/// The 01K catalog always names books in the bel scheme.
const biblePlanBookIds = <String>{
  'gn',
  'ex',
  'lv',
  'nm',
  'dt',
  'js',
  'jdg',
  'rt',
  '1sm',
  '2sm',
  '1kgs',
  '2kgs',
  '1ch',
  '2ch',
  'ezr',
  'ne',
  'tob',
  'jdt',
  'et',
  '1mac',
  '2mac',
  'job',
  'ps',
  'prv',
  'ec',
  'so',
  'wis',
  'sir',
  'is',
  'jr',
  'lm',
  'bar',
  'ez',
  'dn',
  'ho',
  'jl',
  'am',
  'ob',
  'jon',
  'mi',
  'na',
  'hk',
  'zp',
  'hg',
  'zc',
  'ml',
  'mt',
  'mk',
  'lk',
  'jn',
  'acts',
  'rom',
  '1co',
  '2co',
  'gal',
  'eph',
  'php',
  'col',
  '1th',
  '2th',
  '1ti',
  '2ti',
  'tit',
  'phm',
  'heb',
  'jas',
  '1pe',
  '2pe',
  '1jn',
  '2jn',
  '3jn',
  'jud',
  'rev',
};

const biblePlanRussianBookIds = <String, String>{
  'jdg': 'jud',
  'jon': 'jn',
  'jn': 'jo',
  'acts': 'act',
  'rom': 'rm',
  'gal': 'gl',
  'php': 'ph',
  'col': 'cl',
  '1th': '1ts',
  '2th': '2ts',
  '1ti': '1tm',
  '2ti': '2tm',
  'tit': 'tt',
  'heb': 'hb',
  'jas': 'jm',
  '1jn': '1jo',
  '2jn': '2jo',
  '3jn': '3jo',
  'jud': 'jd',
  'rev': 're',
};

const biblePlanBookIdsByVersion = {'ru': biblePlanRussianBookIds};

final _russianToCanonical = {
  for (final id in biblePlanBookIds)
    biblePlanBookId(id, BiblePlanVersion.ru)!: id,
};

String? biblePlanBookId(String canonicalId, BiblePlanVersion version) {
  if (!biblePlanBookIds.contains(canonicalId)) return null;
  return version == BiblePlanVersion.ru
      ? biblePlanRussianBookIds[canonicalId] ?? canonicalId
      : canonicalId;
}

String? canonicalBiblePlanBookId(String id, BiblePlanVersion version) {
  return version == BiblePlanVersion.ru
      ? _russianToCanonical[id]
      : biblePlanBookId(id, version);
}
