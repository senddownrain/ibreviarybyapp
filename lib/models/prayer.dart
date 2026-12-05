import 'package:mybrev_flutter/models/prayer_tag.dart';

class Prayer {
  final String id;
  final String title;
  final String? titleBe;
  final String? body;
  final String? textFormat;
  final String? source;

  /// Optional printed page reference supplied by the prayer document.
  final String? pages;
  final List<String> tags;
  final List<PrayerTag>? tagRefs;

  Iterable<PrayerTag> get filterTags =>
      (isLocal || tagRefs == null
              ? tags.map(
                  (tag) =>
                      PrayerTag(id: isLocal ? 'local:$tag' : tag, name: tag),
                )
              : tagRefs!)
          .where((tag) => tag.visibleInFilters);

  Iterable<String> get personalGroupingTags => [
    ...tags,
    if (!isLocal)
      for (final ref in tagRefs ?? const <PrayerTag>[]) ...[
        ...ref.aliases,
        ...ref.personalAliases,
      ],
  ];
  final bool isLocal;
  final bool priestOnly;
  final String? categoryId;
  final List<String> categoryIds;

  const Prayer({
    required this.id,
    required this.title,
    this.titleBe,
    this.body,
    this.textFormat,
    this.source,
    this.pages,
    this.tags = const [],
    this.tagRefs,
    this.isLocal = false,
    this.priestOnly = false,
    this.categoryId,
    this.categoryIds = const [],
  });

  String get displayTitle {
    if (titleBe != null && titleBe!.trim().isNotEmpty) return titleBe!;
    if (title.trim().isNotEmpty) return title;
    return '';
  }

  /// Canonical prayer source: Markdown or legacy HTML (web parity).
  String get displayText => body ?? '';

  bool get isMarkdown =>
      textFormat == 'mybrev-markdown' ||
      (textFormat != 'html' &&
          !RegExp(
            r'</?[a-z][^>]*>',
            caseSensitive: false,
          ).hasMatch(displayText));

  factory Prayer.fromMap(Map<String, dynamic> data, String id) {
    final tags = _resolveTags(data['tags']);
    return Prayer(
      id: id,
      title: _resolveTitle(data),
      titleBe: _asString(data['titleBe']),
      body: _resolveBody(data),
      textFormat: _asString(data['textFormat']),
      source: _asString(data['source']),
      pages: _asString(data['pages']),
      tags: tags,
      tagRefs: PrayerTag.decode(data, tags),
      isLocal: data['isLocal'] == true,
      priestOnly:
          data['priestOnly'] == true || data['effectivePriestOnly'] == true,
      categoryId: _asString(data['categoryId']),
      categoryIds: _resolveTags(data['categoryIds']),
    );
  }

  Map<String, dynamic> toMap() => {
    'title': title,
    if (titleBe != null) 'titleBe': titleBe,
    // Persist under Firestore-canonical `text` so re-sync/round-trip matches web.
    if (body != null) 'text': body,
    if (textFormat != null) 'textFormat': textFormat,
    if (source != null) 'source': source,
    if (pages != null) 'pages': pages,
    'tags': tags,
    if (!isLocal && tagRefs != null)
      'prayerTagRefs': tagRefs!.map((tag) => tag.toMap()).toList(),
    'isLocal': isLocal,
    if (priestOnly) 'priestOnly': true,
    if (categoryId != null) 'categoryId': categoryId,
    if (categoryIds.isNotEmpty) 'categoryIds': categoryIds,
  };

  Prayer copyWith({
    String? id,
    String? title,
    String? titleBe,
    String? body,
    String? textFormat,
    String? source,
    String? pages,
    List<String>? tags,
    bool? isLocal,
  }) => Prayer(
    id: id ?? this.id,
    title: title ?? this.title,
    titleBe: titleBe ?? this.titleBe,
    body: body ?? this.body,
    textFormat: textFormat ?? this.textFormat,
    source: source ?? this.source,
    pages: pages ?? this.pages,
    tags: tags ?? this.tags,
    tagRefs: tags == null ? tagRefs : null,
    isLocal: isLocal ?? this.isLocal,
    priestOnly: priestOnly,
    categoryId: categoryId,
    categoryIds: categoryIds,
  );

  static String _resolveTitle(Map<String, dynamic> data) {
    final title = _asString(data['title']);
    if (title != null && title.trim().isNotEmpty) return title;

    final versions = data['titleVersions'];
    if (versions is Map) {
      final be = _asString(versions['be']);
      if (be != null && be.trim().isNotEmpty) return be;
      final ru = _asString(versions['ru']);
      if (ru != null && ru.trim().isNotEmpty) return ru;
      for (final value in versions.values) {
        final s = _asString(value);
        if (s != null && s.trim().isNotEmpty) return s;
      }
    }
    return '';
  }

  /// Web stores content in `text` / `textVersions`; older mobile used `body`.
  static String? _resolveBody(Map<String, dynamic> data) {
    final text = _asString(data['text']);
    if (text != null && text.trim().isNotEmpty) return text;

    final body = _asString(data['body']);
    if (body != null && body.trim().isNotEmpty) return body;

    final versions = data['textVersions'];
    if (versions is Map) {
      final be = _asString(versions['be']);
      if (be != null && be.trim().isNotEmpty) return be;
      final ru = _asString(versions['ru']);
      if (ru != null && ru.trim().isNotEmpty) return ru;
      for (final value in versions.values) {
        final s = _asString(value);
        if (s != null && s.trim().isNotEmpty) return s;
      }
    }
    return null;
  }

  static List<String> _resolveTags(dynamic raw) {
    if (raw is! List) return const [];
    return raw.map((e) => e.toString()).where((s) => s.isNotEmpty).toList();
  }

  static String? _asString(dynamic v) {
    if (v == null) return null;
    if (v is String) return v;
    return v.toString();
  }
}
