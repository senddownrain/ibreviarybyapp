import 'package:html/dom.dart';
import 'package:html/parser.dart' show parseFragment;
import 'package:mybrev_flutter/utils/liturgical_html.dart';

const _maxTitleLength = 56;
// A reading's title is a work or Scripture reference, longer than a hymn's first verse.
const _maxReadingTitleLength = 84;
final _alternativeMarker = RegExp(
  r'^\s*А\s*бо(?:\s+(?:інш(?:ае|ая|ыя)|яшчэ))?\s*:',
  caseSensitive: false,
);
// Readings only: «Або іншае, пра святую, якая жыла ў сужэнстве:» and «Іншае, пра святую …:» also open a new choice.
final _readingQualifiedMarker = RegExp(
  r'^\s*(?:А\s*бо\s+)?Інш(?:ае|ая|ыя)\s*,[^:]{1,100}:\s*$',
  caseSensitive: false,
);
// D-1: the volumes print «Выбіраюцца найбольш адпаведныя тэксты … з Агульных тэкстаў …, с. N» instead of a text.
// It is the rubric of the choice, not a reading: the reader shows it as a note above the readings.
final _readingReference = RegExp(
  r'^\s*Выбіраюцца\s+найбольш\s+адпаведныя',
  caseSensitive: false,
);
final _categoryMarker = RegExp(
  r'^\s*(?:Пра|За|Для)\s+[^:]{1,72}\s*:',
  caseSensitive: false,
);
final _instructionMarker = RegExp(
  r'^(?:Калі\s+няма\s+ўласнай|Чытаецца\s+на\s+выбар|На\s+выбар)\b',
  caseSensitive: false,
);
final _repeatedSectionMarker = RegExp(
  r'^(?:Кароткае\s+чытанне|Гімн)\b',
  caseSensitive: false,
);
final _gospelCycleMarker = RegExp(
  r'^Год\s+([АAВBСC])\s*:',
  caseSensitive: false,
);

class LiturgicalAlternative {
  const LiturgicalAlternative({
    required this.title,
    required this.html,
    this.reference = false,
  });

  final String title;
  final String html;

  /// D-1: only the volume's «Выбіраюцца найбольш адпаведныя тэксты …» sentence (office readings).
  final bool reference;
}

/// Readings of an Office as the reader shows them: the volume's reference
/// sentence(s) as a note and the legal readings to choose from. Nothing is
/// added or reworded; with no real choice `options` has one item.
class ReadingChoices {
  const ReadingChoices({required this.notes, required this.options});

  final List<LiturgicalAlternative> notes;
  final List<LiturgicalAlternative> options;
}

ReadingChoices getReadingChoices(String html) {
  final all = getLiturgicalAlternatives(html, kind: 'office-reading');
  final notes = all.where((option) => option.reference).toList();
  final options = all.where((option) => !option.reference).toList();
  return options.isNotEmpty
      ? ReadingChoices(notes: notes, options: options)
      : ReadingChoices(
          notes: const [],
          options: [
            for (final option in all)
              LiturgicalAlternative(title: option.title, html: option.html),
          ],
        );
}

class _RawAlternative {
  const _RawAlternative(this.html, [this.explicitTitle = '']);

  final String html;
  final String explicitTitle;
}

List<LiturgicalAlternative> getLiturgicalAlternatives(
  String html, {
  String kind = 'generic',
}) {
  // Some imported Office antiphons (including ordinary-w32-d1 on
  // 2026-11-08) contain the malformed literal `<span">` instead of `<span>`.
  // Repair only this exact damaged opening tag *before* parsing. Otherwise
  // the HTML parser may swallow the Year A/B/C antiphon text while retaining
  // its red heading. Preserve the source collection unchanged.
  final source = kind == 'gospel-antiphon'
      ? html.trim().replaceAll('<span">', '<span>')
      : html.trim();
  if (source.isEmpty) return const [];

  final root = parseFragment(source);
  final structured = kind == 'gospel-antiphon'
      ? (_gospelCycleAlternatives(root) ?? _structuredAlternatives(root))
      : _structuredAlternatives(root);
  final split = structured ?? _splitAtRules(root, kind);
  final raw = <_RawAlternative>[];
  for (final option in split) {
    // Web D-1: a responsory-only variant belongs to the preceding reading.
    if (kind == 'office-reading' &&
        raw.isNotEmpty &&
        _isResponsoryVariant(option.html)) {
      final previous = raw.removeLast();
      raw.add(
        _RawAlternative(
          '${previous.html}\n<hr />\n${option.html}',
          previous.explicitTitle,
        ),
      );
    } else {
      raw.add(option);
    }
  }
  final unique = <_RawAlternative>[];
  final seen = <String>{};
  for (final option in raw) {
    final plain = _substantiveText(option.html);
    final key = kind == 'gospel-antiphon' && option.explicitTitle.isNotEmpty
        ? '${option.explicitTitle}:$plain'
        : plain;
    if (plain.isEmpty || !seen.add(key)) continue;
    unique.add(option);
  }

  final titleCounts = <String, int>{};
  final options = <LiturgicalAlternative>[];
  for (var index = 0; index < unique.length; index++) {
    final option = unique[index];
    final reference =
        kind == 'office-reading' && _isReadingReference(option.html);
    var title = reference ? 'Адсылка' : _optionTitle(option, index, kind);
    final count = (titleCounts[title] ?? 0) + 1;
    titleCounts[title] = count;
    if (count > 1) title = _shorten('$title · $count');
    options.add(
      LiturgicalAlternative(
        title: title,
        html: removeBreakAfterCadenceMarker(
          kind == 'gospel-antiphon'
              ? _withoutGospelCycleLabels(option.html)
              : option.html,
        ),
        reference: reference,
      ),
    );
  }
  return options.isNotEmpty
      ? options
      : [
          LiturgicalAlternative(
            title: 'Варыянт 1',
            html: removeBreakAfterCadenceMarker(source),
          ),
        ];
}

bool hasLiturgicalAlternatives(String html, {String kind = 'generic'}) =>
    getLiturgicalAlternatives(html, kind: kind).length > 1;

List<Node> _directNodes(DocumentFragment root) => List<Node>.from(root.nodes);

List<Element> _directElements(DocumentFragment root) =>
    root.nodes.whereType<Element>().toList();

String _nodeHtml(Node node) =>
    node is Element ? node.outerHtml : node.text ?? '';

// A line break is whitespace in the text, as in the Web parser («прэзбітэра<br>(Nn. 41-42)»).
String _textOf(String value) =>
    (parseFragment(
              value.replaceAll(
                RegExp(r'<br\s*/?>', caseSensitive: false),
                '\n',
              ),
            ).text ??
            '')
        .replaceAll(RegExp(r'&nbsp;|&#x0*20;', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

bool _isMarkerText(String text) =>
    _alternativeMarker.hasMatch(text) ||
    _readingQualifiedMarker.hasMatch(text) ||
    _readingReference.hasMatch(text) ||
    _categoryMarker.hasMatch(text) ||
    _instructionMarker.hasMatch(text);

// A hymn heading («Пра аднаго святога:») stands alone on the first line of its
// paragraph. A stanza that begins with «Для …» / «За …» and ends a LATER line
// with a colon is verse, not a heading.
String _firstLineText(Element element) {
  for (final part in element.innerHtml.split(
    RegExp(r'<br\s*/?>', caseSensitive: false),
  )) {
    final text = _textOf(part);
    if (text.isNotEmpty) return text;
  }
  return '';
}

bool _isReadingCategoryHeading(String text) {
  // Scripture and homilies can start with «Пра …: …» too. A category
  // occupies the whole heading line, as in the Web office-reading parser.
  final match = _categoryMarker.firstMatch(text);
  return match != null && match.end == text.length;
}

bool _isAlternativeBoundary(Element element, String kind) {
  if (element.localName != 'p') return false;
  final text = _textOf(element.outerHtml);
  if (kind == 'office-reading' &&
      (_readingQualifiedMarker.hasMatch(text) ||
          _readingReference.hasMatch(text))) {
    return true;
  }
  // A Scripture verse such as "Пра Цябе кажа маё сэрца:" is not a
  // psalm alternative. Preserve explicit "Або:" and <hr> alternatives.
  return _alternativeMarker.hasMatch(text) ||
      _instructionMarker.hasMatch(text) ||
      (kind == 'office-reading'
          ? _isReadingCategoryHeading(_firstLineText(element))
          : kind != 'psalm' &&
                _categoryMarker.hasMatch(
                  kind == 'hymn' ? _firstLineText(element) : text,
                ));
}

List<_RawAlternative> _splitAtRules(DocumentFragment root, String kind) {
  final nodes = _directNodes(root);
  final hasRule = nodes.any(
    (node) => node is Element && node.localName == 'hr',
  );
  final repeated = <String, int>{};
  if (!hasRule) {
    for (final node in nodes.whereType<Element>()) {
      if (node.localName != 'p') continue;
      final marker = _repeatedSectionMarker.firstMatch(_textOf(node.outerHtml));
      final key = marker?.group(0)?.toLowerCase();
      if (key != null) repeated[key] = (repeated[key] ?? 0) + 1;
    }
  }

  final groups = <List<String>>[[]];
  for (final node in nodes) {
    if (node is Element && node.localName == 'hr') {
      if (groups.last.isNotEmpty) groups.add([]);
      continue;
    }
    String marker = '';
    if (node is Element && node.localName == 'p') {
      marker =
          _repeatedSectionMarker
              .firstMatch(_textOf(node.outerHtml))
              ?.group(0)
              ?.toLowerCase() ??
          '';
    }
    final startsNew =
        !hasRule &&
        groups.last.isNotEmpty &&
        ((node is Element && _isAlternativeBoundary(node, kind)) ||
            (marker.isNotEmpty && (repeated[marker] ?? 0) > 1));
    if (startsNew) groups.add([]);
    groups.last.add(_nodeHtml(node));
  }
  return groups
      .map((group) => group.join('\n').trim())
      .where((value) => value.isNotEmpty)
      .map(_RawAlternative.new)
      .toList();
}

List<_RawAlternative>? _structuredAlternatives(DocumentFragment root) {
  final elements = _directElements(root);
  final blocks = elements
      .where(
        (element) => element.attributes.containsKey('data-alternative-title'),
      )
      .toList();
  if (blocks.length < 2) return null;
  final suffixes = elements
      .where(
        (element) => element.attributes.containsKey('data-alternative-suffix'),
      )
      .toList();
  final excluded = <Node>{...blocks, ...suffixes};
  final shared = root.nodes
      .where((node) => !excluded.contains(node))
      .map(_nodeHtml)
      .join('\n')
      .trim();
  final suffix = suffixes.map((element) => element.innerHtml.trim()).join('\n');
  return blocks
      .map(
        (block) => _RawAlternative(
          [
            shared,
            block.innerHtml.trim(),
            suffix,
          ].where((part) => part.isNotEmpty).join('\n'),
          block.attributes['data-alternative-title'] ?? '',
        ),
      )
      .toList();
}

List<_RawAlternative>? _gospelCycleAlternatives(DocumentFragment root) {
  final shared = <String>[];
  final options = <({String title, List<String> parts})>[];
  ({String title, List<String> parts})? current;
  for (final node in _directNodes(root)) {
    if (node is! Element) {
      final html = _nodeHtml(node);
      if (_textOf(html).isNotEmpty) (current?.parts ?? shared).add(html);
      continue;
    }
    final element = node;
    if (!const {'p', 'div'}.contains(element.localName) ||
        element.querySelector('p, div') != null) {
      (current?.parts ?? shared).add(element.outerHtml);
      continue;
    }
    final attributes = element.attributes.entries
        .map((entry) => '${entry.key}="${entry.value}"')
        .join(' ');
    final prefix = attributes.isEmpty ? '' : ' $attributes';
    final lines = element.innerHtml
        .split(RegExp(r'<br\s*/?>', caseSensitive: false))
        .where((line) => _textOf(line).isNotEmpty);
    for (final line in lines) {
      final match = _gospelCycleMarker.firstMatch(_textOf(line));
      if (match != null) {
        final content = _removeGospelCycleMarker(line);
        current = (
          title: 'Год ${match.group(1)!.toUpperCase()}',
          parts: <String>[
            if (_textOf(content).isNotEmpty) '<p$prefix>$content</p>',
          ],
        );
        options.add(current);
      } else {
        final lineHtml = '<p$prefix>${line.trim()}</p>';
        (current?.parts ?? shared).add(lineHtml);
      }
    }
  }
  if (options.length < 2) return null;
  final common = shared.join('\n');
  return options
      .map(
        (option) => _RawAlternative(
          [common, ...option.parts].where((part) => part.isNotEmpty).join('\n'),
          option.title,
        ),
      )
      .toList();
}

/// A single labelled antiphon (no choice) loses its «Год X:» too.
String _withoutGospelCycleLabels(String html) {
  final root = parseFragment(html);
  var changed = false;
  for (final paragraph in root.querySelectorAll('p')) {
    if (!_gospelCycleMarker.hasMatch(_textOf(paragraph.outerHtml))) continue;
    paragraph.innerHtml = _removeGospelCycleMarker(paragraph.innerHtml);
    changed = true;
  }
  return changed ? root.outerHtml : html;
}

String _removeGospelCycleMarker(String html) {
  // Legacy records use both plain markers and red <span>-wrapped markers.
  // Keep everything after the marker so the selected antiphon itself is not
  // lost, but do not render the large redundant "Год A" inside the prayer.
  final marker = RegExp(
    r'^\s*(?:(?:<[^>]+>)|&nbsp;|\s)*Год(?:(?:<[^>]+>)|&nbsp;|\s)+'
    r'[АAВBСC](?:(?:<[^>]+>)|&nbsp;|\s)*:'
    r'(?:(?:<\/[^>]+>)|&nbsp;|\s)*',
    caseSensitive: false,
  );
  final stripped = html.replaceFirst(marker, '').trim();
  if (_textOf(stripped).isNotEmpty) return stripped;

  // A malformed inline wrapper may prevent the HTML-aware expression from
  // matching. Falling back to text is preferable to showing an empty option.
  final plain = _textOf(html).replaceFirst(_gospelCycleMarker, '').trim();
  return plain;
}

String _substantiveText(String html) {
  final root = parseFragment(html);
  final paragraphs = root.querySelectorAll('p');
  final texts = (paragraphs.isEmpty ? <Node>[root] : paragraphs)
      .map((node) => _textOf(_nodeHtml(node)))
      .map(
        (text) => text
            .replaceFirst(_alternativeMarker, '')
            .replaceFirst(_categoryMarker, '')
            .replaceFirst(
              RegExp(
                r'^(?:Калі\s+няма\s+ўласнай|Чытаецца\s+на\s+выбар|На\s+выбар)[^:]{0,160}:\s*',
                caseSensitive: false,
              ),
              '',
            )
            .replaceFirst(RegExp(r'^\d{1,2}[.)]\s*'), '')
            .trim(),
      )
      .where((text) => text.isNotEmpty);
  return texts.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
}

String _shorten(String value, [int maxLength = _maxTitleLength]) {
  final text = value
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceFirst(RegExp(r'\s*[:.;,–—-]+$'), '');
  if (text.length <= maxLength) return text;
  final length = maxLength - 1;
  final slice = text.substring(0, length + 1);
  final boundary = slice.lastIndexOf(' ');
  return '${slice.substring(0, boundary > 28 ? boundary : length).trim()}…';
}

List<String> _paragraphTexts(String html) {
  final root = parseFragment(html);
  final paragraphs = root.querySelectorAll('p');
  return (paragraphs.isEmpty ? <Node>[root] : paragraphs)
      .map((node) => _textOf(_nodeHtml(node)))
      .where((text) => text.isNotEmpty)
      .toList();
}

String _categoryTitle(List<String> paragraphs, String kind) {
  for (final paragraph in paragraphs.take(3)) {
    if (kind == 'office-reading' && !_isReadingCategoryHeading(paragraph)) {
      continue;
    }
    final match = _categoryMarker.firstMatch(paragraph);
    if (match != null) {
      return _shorten(match.group(0)!.replaceFirst(RegExp(r'\s*:\s*$'), ''));
    }
  }
  return '';
}

String _firstVerseLine(String html) {
  final lines = html.replaceAll(
    RegExp(r'<br\s*/?>', caseSensitive: false),
    '\n',
  );
  for (final line in lines.split('\n')) {
    final text = _textOf(line);
    if (text.isNotEmpty &&
        !RegExp(
          r'^(?:Гімн|А\s*бо|Пра\s+[^:]+):?$',
          caseSensitive: false,
        ).hasMatch(text)) {
      return text;
    }
  }
  return '';
}

final _sectionHeading = RegExp(
  r'^(?:Першае|Другое)\s+чытанне$',
  caseSensitive: false,
);
final _authorLine = RegExp(r'^(?:св\.|бл\.|Св\.|Бл\.)\s');
final _hasDigit = RegExp(r'\d');

bool _looksLikeReference(String text) =>
    text.length <= 90 &&
    _hasDigit.hasMatch(text) &&
    !RegExp(r'^\(|[A-Za-z]{3}').hasMatch(text) &&
    (RegExp(r'(?:пар\.|[А-ЯЁІЎ][а-яёіў]{0,5})\s*\d').hasMatch(text) ||
        RegExp(
          r'\p{L}\.?\s*\d{1,3}\s*[,:–-]\s*\d',
          unicode: true,
        ).hasMatch(text));

// The source HTML sometimes glues the book and the chapter («Прыпавесцяў31, 10-31»).
String _spaceBookAndNumber(String text) => text.replaceAllMapped(
  RegExp(r'([а-яёіўА-ЯЁІЎ.])(\d)'),
  (match) => '${match.group(1)} ${match.group(2)}',
);

// The printed «Пра законніцу: Пс … / Н. … / К. …» block is a
// responsory variant, not another reading. Keep the Web predicate's limits.
bool _isResponsoryVariant(String html) {
  final paragraphs = _paragraphTexts(html);
  if (paragraphs.isEmpty || paragraphs.length > 6) return false;
  final text = paragraphs.join(' ');
  return RegExp(
        r'^Пра\s+[^:]{1,60}:\s*\p{L}{1,6}\s*\d',
        unicode: true,
      ).hasMatch(paragraphs.first) &&
      RegExp(r'(?:^|\s)Н\.\s').hasMatch(text) &&
      RegExp(r'(?:^|\s)К\.\s').hasMatch(text) &&
      text.length < 700;
}

bool _isReadingReference(String html) {
  final paragraphs = _paragraphTexts(html);
  return paragraphs.isNotEmpty &&
      paragraphs.length <= 2 &&
      _readingReference.hasMatch(paragraphs.first);
}

String _readingTitle(List<String> paragraphs, {bool office = false}) {
  for (final paragraph in paragraphs.take(4)) {
    final match = RegExp(
      r'Кароткае\s+чытанне\s+(.{1,42})$',
      caseSensitive: false,
    ).firstMatch(paragraph);
    if (match != null) return _shorten(match.group(1)!);
  }
  final body = paragraphs
      // «Або іншае: Казанне св. Аўгустына» keeps its title after the marker; a bare marker is dropped.
      .map((text) => text.replaceFirst(_alternativeMarker, '').trim())
      .where(
        (text) =>
            text.isNotEmpty &&
            !_readingQualifiedMarker.hasMatch(text) &&
            !_readingReference.hasMatch(text) &&
            !_sectionHeading.hasMatch(text) &&
            !(_categoryMarker.hasMatch(text) && text.endsWith(':')),
      )
      .toList();
  final limit = office ? _maxReadingTitleLength : _maxTitleLength;
  // A Patristic or magisterial text: its title line followed by the author line («св. Яна Хрызастома, біскупа»).
  if (office &&
      body.length > 1 &&
      !_hasDigit.hasMatch(body[0]) &&
      _authorLine.hasMatch(body[1]) &&
      !_hasDigit.hasMatch(body[1])) {
    return _shorten('${body[0]} ${body[1]}', limit);
  }
  for (var index = 0; index < body.length && index < 4; index++) {
    final paragraph = body[index];
    if (!_looksLikeReference(paragraph)) continue;
    // «Першае пасланне» / «св. апостала Пятра 3, 1-6» are two paragraphs of one title.
    final previous = index > 0 ? body[index - 1] : '';
    final joined =
        index > 0 && previous.length <= 40 && !_hasDigit.hasMatch(previous)
        ? '$previous $paragraph'
        : paragraph;
    return _shorten(
      _spaceBookAndNumber(
        joined.replaceFirst(
          RegExp(r'^(?:Першае|Другое)\s+чытанне\s*', caseSensitive: false),
          '',
        ),
      ),
      limit,
    );
  }
  if (office && body.isNotEmpty && !body[0].startsWith('(')) {
    return _shorten(
      body[0].replaceFirst(RegExp(r'\s*\([^)]*\)\s*$'), ''),
      limit,
    );
  }
  return '';
}

String _optionTitle(_RawAlternative option, int index, String kind) {
  if (option.explicitTitle.isNotEmpty) return _shorten(option.explicitTitle);
  final paragraphs = _paragraphTexts(option.html);
  final category = _categoryTitle(paragraphs, kind);
  if (kind == 'office-reading') {
    // The reading itself names the choice; the category («Пра святога, які жыў у сужэнстве») only qualifies it.
    final reading = _readingTitle(paragraphs, office: true);
    if (reading.isNotEmpty) {
      return _shorten(
        category.isNotEmpty
            ? '$reading · ${category[0].toLowerCase()}${category.substring(1)}'
            : reading,
        _maxReadingTitleLength,
      );
    }
  }
  if (category.isNotEmpty) return category;
  if (kind == 'reading') {
    final reading = _readingTitle(paragraphs);
    if (reading.isNotEmpty) return reading;
  }
  if (kind == 'hymn' || kind == 'marian-antiphon') {
    final line = _firstVerseLine(option.html);
    if (line.isNotEmpty) return _shorten(line);
  }
  if (kind == 'prayer' || paragraphs.any(_instructionMarker.hasMatch)) {
    return 'Варыянт ${index + 1}';
  }
  for (final text in paragraphs) {
    if (!_isMarkerText(text) &&
        !RegExp(
          r'^(?:Гімн|Кароткае чытанне)$',
          caseSensitive: false,
        ).hasMatch(text) &&
        text.length <= _maxTitleLength) {
      return _shorten(text);
    }
  }
  return 'Варыянт ${index + 1}';
}

String formatIntercessions(String html) {
  final root = parseFragment(html);
  final normalized = <String>[];
  for (final node in root.nodes) {
    if (node is! Element ||
        node.localName != 'p' ||
        !node.innerHtml.contains(RegExp(r'<br\s*/?>', caseSensitive: false))) {
      normalized.add(_nodeHtml(node));
      continue;
    }
    final attrs = node.attributes.entries
        .map((entry) => '${entry.key}="${entry.value}"')
        .join(' ');
    final prefix = attrs.isEmpty ? '' : ' $attrs';
    for (final line in node.innerHtml.split(
      RegExp(r'<br\s*/?>', caseSensitive: false),
    )) {
      if (_textOf(line).isNotEmpty) normalized.add('<p$prefix>$line</p>');
    }
  }
  final parsed = parseFragment(normalized.join('\n'));
  final paragraphs = parsed.querySelectorAll('p');
  if (paragraphs.isEmpty) return html;

  var refrain = paragraphs.indexWhere(
    (paragraph) =>
        paragraphs.indexOf(paragraph) < 3 &&
        paragraph.querySelector('em') != null,
  );
  if (refrain < 0) {
    for (var index = 1; index < paragraphs.length && index <= 3; index++) {
      final previous = _textOf(paragraphs[index - 1].outerHtml);
      final current = _textOf(paragraphs[index].outerHtml);
      if (previous.endsWith(':') &&
          current.isNotEmpty &&
          current.length <= 120) {
        refrain = index;
        break;
      }
    }
  }
  final anchor = refrain >= 0 ? refrain : (paragraphs.length > 1 ? 1 : 0);
  final intro = anchor > 0 ? anchor - 1 : 0;
  final refrainText = _textOf(paragraphs[anchor].outerHtml);
  var separateLine = 0;
  for (var index = 0; index < paragraphs.length; index++) {
    final paragraph = paragraphs[index];
    final text = _textOf(paragraph.outerHtml);
    if (index == intro) paragraph.classes.add('intercessions__intro');
    if (index == anchor) paragraph.classes.add('intercessions__refrain');
    if (index <= anchor) continue;
    if (RegExp(r'^Ойча\s+наш\.?$', caseSensitive: false).hasMatch(text)) {
      paragraph.classes.add('intercessions__conclusion');
    } else if (text == refrainText) {
      paragraph.classes.addAll([
        'intercessions__refrain',
        'intercessions__refrain--repeat',
      ]);
    } else {
      separateLine += 1;
      paragraph.classes.add(
        separateLine.isOdd
            ? 'intercessions__petition'
            : 'intercessions__response',
      );
    }
  }
  final result = parsed.nodes.map(_nodeHtml).join();
  return result.replaceAllMapped(
    RegExp(
      r'(<p\b[^>]*\bintercessions__response\b[^>]*>\s*)([-–—])',
      caseSensitive: false,
    ),
    (match) =>
        '${match.group(1)}<span class="intercessions__marker">${match.group(2)}</span>',
  );
}

/// Choose a printed cycle label rather than relying on the source order.
int gospelCycleIndex(String html, String cycle) {
  const aliases = {'А': 'A', 'В': 'B', 'С': 'C'};
  String normalize(String value) =>
      aliases[value.toUpperCase()] ?? value.toUpperCase();
  final options = getLiturgicalAlternatives(html, kind: 'gospel-antiphon');
  final label = RegExp(r'^Год\s+([AАBВCС])(?: · \d+)?$', caseSensitive: false);
  final matching = <int>[];
  for (var i = 0; i < options.length; i++) {
    final match = label.firstMatch(options[i].title);
    if (match != null && normalize(match.group(1)!) == normalize(cycle)) {
      matching.add(i);
    }
  }
  return matching.length == 1 ? matching.single : 0;
}
