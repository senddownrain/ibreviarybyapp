import 'dart:convert';
import 'package:mybrev_flutter/utils/office_responsory_repeats.dart';
import 'package:mybrev_flutter/utils/psalm_opening.dart';

import 'package:mybrev_flutter/models/psalmody_preferences.dart';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' show parseFragment;

/// Semantic preparation for legacy liturgical HTML.
///
/// The web application styles psalm metadata, strophes and cadence signs
/// separately. Flutter HTML needs explicit classes for the same result.
final _paragraphPattern = RegExp(
  r'<p\b([^>]*)>([\s\S]*?)</p>',
  caseSensitive: false,
);
final _breakPattern = RegExp(r'<br\s*/?>', caseSensitive: false);
final _cadencePattern = RegExp(
  r'(?:\*|&#0*42;|&#x0*2a;|&ast;|†|&#0*8224;|&#x0*2020;|&dagger;)',
  caseSensitive: false,
);
final _asteriskPattern = RegExp(
  r'(?:\*|&#0*42;|&#x0*2a;|&ast;)',
  caseSensitive: false,
);

String removeBreakAfterCadenceMarker(String html) => html.replaceAllMapped(
  RegExp(
    r'((?:\*|&#0*42;|&#x0*2a;|&ast;|†|&#0*8224;|&#x0*2020;|&dagger;)(?:\s|&nbsp;)*(?:</(?:span|font|strong|b|em|i)>\s*)*)(?:<br\s*/?>\s*)+',
    caseSensitive: false,
  ),
  (match) => '${match.group(1)} ',
);

@Deprecated('Use removeBreakAfterCadenceMarker')
String removeBreakAfterAsterisk(String html) =>
    removeBreakAfterCadenceMarker(html);

String markLiturgicalCadenceSigns(String html) {
  final out = StringBuffer();
  final tagPattern = RegExp(r'<[^>]*>');
  var cursor = 0;
  for (final tag in tagPattern.allMatches(html)) {
    out.write(_markCadenceInText(html.substring(cursor, tag.start)));
    out.write(tag.group(0));
    cursor = tag.end;
  }
  out.write(_markCadenceInText(html.substring(cursor)));
  return out.toString();
}

/// Render-only: prevent a cadence sign from wrapping away from its word,
/// including when its color span or choir link splits the inline text.
/// A continuation dagger is bound to the word that follows it.
String keepCadenceWithWord(String html) {
  final root = parseFragment(html);
  final run = <dom.Text>[];
  void flush() {
    if (run.isEmpty) return;
    final plain = run.map((node) => node.data).join();
    final edits = <int, String>{};
    final continuationOffsets = <int>{};
    var position = 0;
    for (final node in run) {
      dom.Node? ancestor = node.parentNode;
      while (ancestor != null) {
        if (ancestor is dom.Element &&
            ancestor.classes.contains('psalm-opening-flexa')) {
          final dagger = node.data.indexOf('†');
          if (dagger >= 0) continuationOffsets.add(position + dagger);
          break;
        }
        ancestor = ancestor.parentNode;
      }
      position += node.data.length;
    }
    final pattern = RegExp(r'([ \t\r\n\u00a0]*)([*†]|/(?=\s|$))');
    for (final match in pattern.allMatches(plain)) {
      final gap = match.group(1)!;
      final marker = match.end - 1;
      if (match.start == 0 ||
          RegExp(r'[\s\u2060]').hasMatch(plain[match.start - 1]) ||
          (gap.isEmpty && plain[marker] == '/')) {
        continue;
      }
      final continuation = continuationOffsets.contains(marker);
      if (gap.isNotEmpty) {
        edits[match.start] = continuation ? ' ' : '\u00a0';
        for (var i = match.start + 1; i < marker; i++) {
          edits[i] = '';
        }
      }
      if (!continuation) {
        // Word joiner also protects the inline-style boundary.
        edits[marker] = '\u2060${plain[marker]}';
      } else if (gap.isEmpty) {
        edits[marker] = ' †';
      }
    }
    for (final match in RegExp(
      r'†[ \t\r\n\u00a0]*(?=[^\s\u2060])',
    ).allMatches(plain)) {
      if (!continuationOffsets.contains(match.start)) continue;
      const join = '\u2060\u00a0\u2060';
      if (match.end == match.start + 1) {
        edits[match.start] = (edits[match.start] ?? '†') + join;
      } else {
        edits[match.start + 1] = join;
        for (var i = match.start + 2; i < match.end; i++) {
          edits[i] = '';
        }
      }
    }
    var offset = 0;
    for (final node in run) {
      final original = node.data;
      final value = StringBuffer();
      for (var i = 0; i < original.length; i++) {
        value.write(edits[offset + i] ?? original[i]);
      }
      node.data = value.toString();
      offset += original.length;
    }
    run.clear();
  }

  void visit(dom.Node node) {
    if (node is dom.Text) {
      run.add(node);
      return;
    }
    const blockTags = {
      'p',
      'div',
      'br',
      'hr',
      'li',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
    };
    final boundary =
        node is dom.Element &&
        (blockTags.contains(node.localName) ||
            node.classes.contains('psalm-line'));
    if (boundary) flush();
    for (final child in node.nodes) {
      visit(child);
    }
    if (boundary) flush();
  }

  visit(root);
  flush();
  return root.outerHtml;
}

String _markCadenceInText(String text) => text.replaceAllMapped(
  _cadencePattern,
  (match) => '<span class="psalm-marker">${match.group(0)}</span>',
);

String formatLiturgicalHtml(String html) => _uppercaseDocumentHeadings(
  markLiturgicalCadenceSigns(
    _normalizeLegacyPresentation(
      _normalizeRubricColors(
        _markInlineReadingReference(
          _normalizeRubricBlocks(_markLeadingMetadata(html)),
        ),
      ),
    ),
  ),
);

/// Uppercase only displayed section titles, not Scripture, references or rubrics.
/// Keep inline markup and the normalized source headings unchanged.
String _uppercaseDocumentHeadings(String html) {
  if (!html.contains('liturgical-heading')) return html;
  final fragment = parseFragment(html);
  void uppercaseText(dom.Node node) {
    if (node is dom.Text) {
      node.data = node.data.toUpperCase();
      return;
    }
    if (node is dom.Element &&
        (node.classes.contains('liturgical-reading-reference') ||
            node.classes.contains('liturgical-reference'))) {
      return;
    }
    for (final child in node.nodes) {
      uppercaseText(child);
    }
  }

  for (final heading in fragment.querySelectorAll('.liturgical-heading')) {
    uppercaseText(heading);
  }
  return fragment.outerHtml;
}

String _normalizeRubricBlocks(String html) {
  final fragment = parseFragment(html);
  for (final rubric in fragment.querySelectorAll('.liturgical-rubric')) {
    for (final emphasis in rubric.querySelectorAll('em, i')) {
      emphasis.replaceWith(dom.Text(emphasis.text));
    }
  }
  return fragment.outerHtml;
}

/// Derives office roles from legacy paragraphs without changing the corpus.
/// A heading is split only when the whole first source line matches a known
/// liturgical label followed by an optional reference.
String normalizeOfficeHtml(String source, {bool officeReading = false}) {
  final fragment = parseFragment(
    source.contains('<')
        ? source
        : source
              .split(RegExp(r'\r?\n'))
              .where((line) => line.trim().isNotEmpty)
              .map((line) => '<p>${const HtmlEscape().convert(line)}</p>')
              .join(),
  );
  for (final rubric in fragment.querySelectorAll('.liturgical-rubric')) {
    for (final emphasis in rubric.querySelectorAll('em, i')) {
      emphasis.replaceWith(dom.Text(emphasis.text));
    }
  }

  final heading = RegExp(
    r'^(КАРОТКАЕ\s+ЧЫТАННЕ|КАРОТКІ\s+РЭСПАНСОРЫЙ|РЭСПАНСОРЫЙ)(?:\s+(.+))?$',
    caseSensitive: false,
  );
  const blocks = 'p, div, h1, h2, h3, h4, h5, h6';
  if (fragment.querySelector(blocks) == null && fragment.nodes.isNotEmpty) {
    final paragraph = dom.Element.tag('p');
    paragraph.nodes.addAll(fragment.nodes.toList());
    fragment.nodes.add(paragraph);
  }
  for (final paragraph in fragment.querySelectorAll(blocks).toList()) {
    if (paragraph.querySelector(blocks) != null) continue;
    final plain = _textWithBreaks(paragraph);
    var cursor = 0;
    var lineStart = 0;
    var foundHeading = false;
    void insertBody(int end) {
      var start = cursor;
      while (start < end && plain[start].trim().isEmpty) {
        start++;
      }
      while (end > start && plain[end - 1].trim().isEmpty) {
        end--;
      }
      if (start == end) return;
      final body = dom.Element.tag('p')
        ..attributes.addAll(paragraph.attributes);
      body.nodes.addAll(_copyTextRange(paragraph, start, end));
      paragraph.parentNode!.insertBefore(body, paragraph);
    }

    // A responsory may start after the reading in the SAME source paragraph.
    // Match whole displayed lines; retain the surrounding inline body markup.
    for (final line in plain.split('\n')) {
      final match = heading.firstMatch(
        line
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim()
            .replaceAllMapped(RegExp(r'\s+([,.;:])'), (m) => m.group(1)!),
      );
      if (match != null) {
        insertBody(lineStart);
        final title = switch (match.group(1)!.toUpperCase()) {
          'КАРОТКАЕ ЧЫТАННЕ' => 'Кароткае чытанне',
          'КАРОТКІ РЭСПАНСОРЫЙ' => 'Кароткі рэспансорый',
          _ => 'Рэспансорый',
        };
        final titleNode = dom.Element.tag('p')
          ..classes.add('liturgical-heading')
          ..text = title;
        paragraph.parentNode!.insertBefore(titleNode, paragraph);
        final reference = match.group(2)?.trim();
        if (reference != null && reference.isNotEmpty) {
          final referenceNode = dom.Element.tag('p')
            ..classes.add('liturgical-reference')
            ..text = reference;
          paragraph.parentNode!.insertBefore(referenceNode, paragraph);
        }
        cursor = lineStart + line.length + 1;
        foundHeading = true;
      }
      lineStart += line.length + 1;
    }
    if (foundHeading) {
      cursor = cursor.clamp(0, plain.length);
      insertBody(plain.length);
      paragraph.remove();
    }
  }

  // Some imports put the reference on its own line/paragraph after the title.
  final bibleReference = RegExp(
    r'^(?:пар\.\s*)?(?:[1-3]\s*)?[\p{L}]+(?:\s+[\p{L}]+)?\s+\d+\s*[,.:][\d\p{L}\s,;.:–—()\-]*$',
    unicode: true,
    caseSensitive: false,
  );
  for (final title in fragment.querySelectorAll('.liturgical-heading')) {
    final next = title.nextElementSibling;
    if (next == null || next.classes.contains('liturgical-reference')) continue;
    final plain = _textWithBreaks(next);
    final firstLine = plain.split('\n').first.trim();
    if (!bibleReference.hasMatch(firstLine)) continue;
    final reference = dom.Element.tag('p')
      ..classes.add('liturgical-reference')
      ..text = firstLine;
    next.parentNode!.insertBefore(reference, next);
    final start = plain.indexOf('\n');
    if (start < 0) {
      next.remove();
    } else {
      final body = _copyTextRange(next, start + 1, plain.length);
      next.nodes.clear();
      next.nodes.addAll(body);
    }
  }

  // Responsory source often places several turns in one paragraph, including
  // inline spans. Rebuild only those paragraphs as turns; other text survives.
  final speaker = RegExp(r'(?:^|(?<=\n))[ \t]*([КН]\.)(?=\s|$)');
  final compactSpeaker = RegExp(r'(?:^|(?<=[\s*†]))[ \t]*([КН]\.)(?=\s|$)');
  for (final paragraph in fragment.querySelectorAll('p, div').toList()) {
    if (paragraph.querySelector('p, div') != null) continue;
    if (paragraph.classes.contains('liturgical-heading') ||
        paragraph.classes.contains('liturgical-reference')) {
      continue;
    }
    final plain = _textWithBreaks(paragraph).replaceAll('\u00a0', ' ');
    final lineStarts = speaker.allMatches(plain).toList();
    // In a label-led paragraph, old imports can omit every break between
    // turns. Only recover inline labels when both participants are present.
    final compact = lineStarts.firstOrNull?.start == 0
        ? compactSpeaker.allMatches(plain).toList()
        : const <RegExpMatch>[];
    final matches = compact.any((match) => match[1] != compact.first[1])
        ? compact
        : lineStarts;
    if (matches.isEmpty) {
      if (plain.trimLeft().startsWith('*') &&
          paragraph.previousElementSibling?.classes.contains(
                'responsory-turn',
              ) ==
              true) {
        paragraph.classes.add('responsory-turn');
      }
      continue;
    }
    if (matches.first.start > 0 &&
        plain.substring(0, matches.first.start).trim().isNotEmpty) {
      final prefix = dom.Element.tag('p');
      prefix.nodes.addAll(_copyTextRange(paragraph, 0, matches.first.start));
      paragraph.parentNode!.insertBefore(prefix, paragraph);
    }
    for (var i = 0; i < matches.length; i++) {
      // A <br> before the next speaker separates turns in legacy HTML. Once
      // each turn becomes its own paragraph it must not add an empty line.
      var end = i + 1 < matches.length ? matches[i + 1].start : plain.length;
      while (end > matches[i].start + 2 &&
          RegExp(r'\s').hasMatch(plain[end - 1])) {
        end--;
      }
      final node = dom.Element.tag('p')..classes.add('responsory-turn');
      final marker = dom.Element.tag('span')
        ..classes.addAll(['liturgical-rubric-inline', 'office-speaker'])
        ..text = matches[i][1]!;
      node.nodes.add(marker);
      node.nodes.addAll(_copyTextRange(paragraph, matches[i].end, end));
      paragraph.parentNode!.insertBefore(node, paragraph);
    }
    paragraph.remove();
  }

  // Empty legacy paragraphs between turns are separators, not spoken lines.
  for (final paragraph in fragment.querySelectorAll('p').toList()) {
    if (paragraph.text.trim().isNotEmpty) continue;
    var next = paragraph.nextElementSibling;
    while (next?.localName == 'p' && next!.text.trim().isEmpty) {
      next = next.nextElementSibling;
    }
    if (paragraph.previousElementSibling?.classes.contains('responsory-turn') ==
            true &&
        next?.classes.contains('responsory-turn') == true) {
      paragraph.remove();
    }
  }

  if (officeReading) {
    final paragraphs = fragment.querySelectorAll('p');
    final bibliography = RegExp(
      r'^\s*\([^)]*(?:auctore|[12]\d{3}|\b(?:PL|PG|CCL|CCSL|SC)\s*\d)',
      caseSensitive: false,
    );
    for (var i = 0; i < paragraphs.length && i < 5; i++) {
      final paragraph = paragraphs[i];
      final plain = _textWithBreaks(paragraph);
      if (plain.length > 420 || paragraph.classes.contains('responsory-turn')) {
        break;
      }
      final lines = plain.split('\n');
      final bibliographyLine = lines.indexWhere(bibliography.hasMatch);
      if (bibliographyLine >= 0) {
        final split = lines.take(bibliographyLine).join('\n').length;
        if (split > 0) {
          paragraph.parentNode!.insertBefore(
            dom.Element.tag('p')
              ..classes.add('office-reading-source')
              ..nodes.addAll(_copyTextRange(paragraph, 0, split)),
            paragraph,
          );
        }
        paragraph.nodes.clear();
        paragraph
          ..classes.add('office-reading-bibliography')
          ..text = lines.skip(bibliographyLine).join(' ');
        continue;
      }
      if (i > 0 &&
          _allVisibleTextStyled(paragraph.innerHtml, italicOnly: true)) {
        paragraph.classes
          ..remove('liturgical-subheading')
          ..add('office-reading-pericope-title');
        final previous = paragraphs[i - 1];
        if (!previous.classes.contains('office-reading-bibliography') &&
            previous.text.trim().length < 160) {
          previous.classes
            ..remove('liturgical-subheading')
            ..add('office-reading-source');
        }
        break;
      }
    }
  }
  // Display-only: repeat existing starred words within this responsory.
  return expandOfficeResponsoryRepeats(fragment.outerHtml);
}

/// Moves only a first reading's explicit Scripture citation into header metadata.
/// Book/author introductions and Patristic references remain ordinary source text.
({String? reference, String bodyHtml}) extractOfficeReadingReference(
  String html,
) {
  final root = parseFragment(html);
  dom.Element? first;
  for (final node in root.querySelectorAll('p, div')) {
    if (node.querySelector('p, div') == null) {
      first = node;
      break;
    }
  }
  if (first == null) return (reference: null, bodyHtml: html);
  final citation = RegExp(
    r'^\(?\s*(?:(?:[1-3]\s*)?[\p{L}.]{1,12}(?:\s+[\p{L}.]{1,12})?\s+)?\d+\s*[,.:](?:\d+[\p{L}]?|[\s,;.:–—()\-])+\)?$',
    unicode: true,
  );
  final full = first.text.trim();
  final patristic = RegExp(
    r'\b(?:PL|PG|CCL|CCSL|SC)\s*\d',
    caseSensitive: false,
  );
  if (patristic.hasMatch(full)) return (reference: null, bodyHtml: html);
  if (citation.hasMatch(full)) {
    first.remove();
    return (reference: full, bodyHtml: root.outerHtml);
  }
  for (final node in first.querySelectorAll('span, font').reversed) {
    final text = node.text.trim();
    if (!citation.hasMatch(text)) continue;
    final red =
        (node.attributes['style'] ?? '').contains(
          RegExp(r'color\s*:\s*(?:red|#ff0000)', caseSensitive: false),
        ) ||
        node.classes.contains('liturgical-rubric-inline') ||
        node.attributes['color'] == 'red';
    if (!red) continue;
    node.remove();
    return (reference: text, bodyHtml: root.outerHtml);
  }
  return (reference: null, bodyHtml: html);
}

/// Pulls the already-normalized short-reading header out as semantic pieces.
/// The body retains its original inline HTML for the common document renderer.
({String title, String? reference, String bodyHtml})? extractShortReadingHeader(
  String normalizedHtml,
) {
  final root = parseFragment(normalizedHtml);
  final heading = root.querySelector('.liturgical-heading');
  if (heading?.text.trim() != 'Кароткае чытанне') return null;
  final reference = heading!.nextElementSibling;
  final referenceText =
      reference?.classes.contains('liturgical-reference') == true
      ? reference!.text.trim()
      : null;
  heading.remove();
  if (referenceText != null) reference!.remove();
  return (
    title: 'Кароткае чытанне',
    reference: referenceText,
    bodyHtml: root.outerHtml,
  );
}

/// The Hours already render their own Pater Noster after intercessions.
String omitTrailingPaterNoster(String html) {
  if (!html.contains('<')) {
    return html.replaceFirst(
      RegExp(
        r'(?:^|\r?\n)[^\S\r\n]*Ойча\s+наш\s*\.?\s*$',
        caseSensitive: false,
      ),
      '',
    );
  }
  final root = parseFragment(html);
  final formula = RegExp(
    r'(?:^|\u0000)\s*Ойча\s+наш\s*\.?[\s\u0000]*$',
    caseSensitive: false,
  );
  const blocks = 'p, div, li, blockquote, section, article, center';
  final candidates = [
    if (root.querySelector(blocks) == null)
      (node: root, hasContent: root.querySelector('hr, img') != null),
    for (final block in root.querySelectorAll(blocks))
      if (block.querySelector(blocks) == null)
        (node: block, hasContent: block.querySelector('hr, img') != null),
  ];
  for (final candidate in candidates.reversed) {
    final block = candidate.node;
    final match = formula.firstMatch(
      _textWithBreaks(block, separator: '\u0000'),
    );
    if (match == null) continue;
    dom.Node current = block;
    while (current.parentNode != null) {
      final parent = current.parentNode!;
      final index = parent.nodes.indexOf(current);
      if (parent.nodes
          .skip(index + 1)
          .any(
            (node) =>
                (node.text ?? '').trim().isNotEmpty ||
                node is dom.Element &&
                    (const {'hr', 'img'}.contains(node.localName) ||
                        node.querySelector('hr, img') != null),
          )) {
        return html;
      }
      current = parent;
    }
    if (candidate.hasContent) return html;
    if (match.start == 0 && block != root) {
      block.remove();
    } else {
      final preceding = _copyTextRange(block, 0, match.start);
      block.nodes
        ..clear()
        ..addAll(preceding);
    }
    return root.outerHtml;
  }
  return html;
}

String _textWithBreaks(dom.Node node, {String separator = '\n'}) {
  if (node is dom.Text) return node.data;
  if (node is dom.Element && node.localName == 'br') return separator;
  return node.nodes
      .map((child) => _textWithBreaks(child, separator: separator))
      .join();
}

/// Copies a character range while retaining every inline ancestor and style.
List<dom.Node> _copyTextRange(dom.Node root, int start, int end) {
  var position = 0;
  List<dom.Node> copyChildren(dom.Node parent) {
    final result = <dom.Node>[];
    for (final child in parent.nodes) {
      final length = _textWithBreaks(child).length;
      final from = (start - position).clamp(0, length);
      final to = (end - position).clamp(0, length);
      if (child is dom.Text) {
        if (to > from) result.add(dom.Text(child.data.substring(from, to)));
        position += length;
      } else if (child is dom.Element && child.localName == 'br') {
        if (to > from) result.add(dom.Element.tag('br'));
        position += length;
      } else if (child is dom.Element) {
        final clone = dom.Element.tag(child.localName!)
          ..attributes.addAll(child.attributes);
        clone.nodes.addAll(copyChildren(child));
        if (clone.nodes.isNotEmpty) result.add(clone);
      }
    }
    return result;
  }

  return copyChildren(root);
}

// A printed wrap can split a relative clause in the second half-verse.
bool _isRelativePsalmTail(String previous, String next) {
  final before = (parseFragment(previous).text ?? '').trimRight();
  final after = (parseFragment(next).text ?? '').trimLeft();
  return RegExp(
        r'(?:^|\s)(?:тых|таго|той|тыя),$',
        caseSensitive: false,
      ).hasMatch(before) &&
      RegExp(
        r'^(?:хто|што|які|якая|якія|каго|каму)\s',
        unicode: true,
      ).hasMatch(after);
}

String formatPsalmHtml(String html) {
  var value = removeBreakAfterCadenceMarker(html);

  var stropheIndex = 0;
  value = value.replaceAllMapped(_paragraphPattern, (match) {
    final attributes = match.group(1) ?? '';
    final content = match.group(2) ?? '';
    if (!_asteriskPattern.hasMatch(content)) return match.group(0)!;

    final strophes = <String>[];
    var cursor = 0;
    var current = '';
    final breaks = _breakPattern.allMatches(content).toList();
    for (var i = 0; i < breaks.length; i++) {
      final br = breaks[i];
      current += content.substring(cursor, br.start);
      final nextLineEnd = i + 1 < breaks.length
          ? breaks[i + 1].start
          : content.length;
      final nextLine = content.substring(br.end, nextLineEnd);

      // A source <br> can be a soft wrap inside one verse. Split only when
      // the following line introduces another cadence-bearing strophe.
      // Otherwise a trailing half-verse becomes a false choir/indent.
      if (_asteriskPattern.hasMatch(current) &&
          _cadencePattern.hasMatch(nextLine)) {
        if (current.trim().isNotEmpty) strophes.add(current);
        current = '';
      } else if (_asteriskPattern.hasMatch(current) &&
          _isRelativePsalmTail(current, nextLine)) {
        current = '${current.trimRight()} ';
      } else {
        current += br.group(0)!;
      }
      cursor = br.end;
    }
    current += content.substring(cursor);
    if (current.trim().isNotEmpty) strophes.add(current);

    return strophes.map((strophe) {
      stropheIndex += 1;
      final parity = stropheIndex.isEven ? ' psalm-strophe-even' : '';
      final choir = stropheIndex.isEven ? 2 : 1;
      return '<p data-psalm-choir="$choir"${_withClass(attributes, 'psalm-strophe$parity')}>$strophe</p>';
    }).join();
  });

  return markLiturgicalCadenceSigns(
    _normalizeLegacyPresentation(
      _normalizeRubricColors(
        ownsStructuredPsalmPackage(value)
            ? _markStructuredPsalmMetadata(value)
            : _markLeadingMetadata(value, limit: null, psalmMetadata: true),
      ),
    ),
  );
}

String _markStructuredPsalmMetadata(String html) {
  final root = parseFragment(html);
  for (final psalm in root.querySelectorAll('.ora-psalm')) {
    psalm.innerHtml = _markLeadingMetadata(
      psalm.innerHtml,
      limit: null,
      psalmMetadata: true,
    );
  }
  return root.outerHtml;
}

/// Singing layout for responsorial psalm verses on the readings page.
String formatReadingPsalmText(String text) => text
    .replaceAll(RegExp(r'\*[\s\u00a0]*'), '*\n')
    .replaceAll(RegExp(r'[\s\u00a0]+(?=\d+\.[\s\u00a0])'), '\n')
    .trim();

String formatReadingPsalmHtml(String html) {
  // Decode source entities before cadence normalization so encoded spaces
  // do not make an existing half-verse break look like a new strophe.
  final fragment = parseFragment(
    formatPsalmHtml(parseFragment(html).outerHtml.replaceAll('&nbsp;', ' ')),
  );
  for (final paragraph in fragment.querySelectorAll('p')) {
    var needsBreak = false;
    var lineStart = true;
    void visit(dom.Node node) {
      if (node is dom.Element && node.localName == 'br') {
        needsBreak = false;
        lineStart = true;
        return;
      }
      if (node is dom.Text) {
        var text = node.data;
        if (needsBreak || lineStart) {
          text = text.replaceFirst(RegExp(r'^[\s\u00a0]+'), '');
        }
        if (text.isEmpty) {
          node.data = '';
          return;
        }
        text = text.replaceAll(RegExp(r'[\s\u00a0]+(?=\d+\.[\s\u00a0])'), '\n');
        final parts = text.split('\n');
        final replacement = <dom.Node>[];
        if (needsBreak) replacement.add(dom.Element.tag('br'));
        for (var i = 0; i < parts.length; i++) {
          if (i > 0) replacement.add(dom.Element.tag('br'));
          replacement.add(dom.Text(parts[i]));
        }
        final parent = node.parentNode!;
        final index = parent.nodes.indexOf(node);
        node.remove();
        parent.nodes.insertAll(index, replacement);
        needsBreak = text.trimRight().endsWith('*');
        lineStart = text.endsWith('\n');
        return;
      }
      for (final child in node.nodes.toList()) {
        visit(child);
      }
    }

    visit(paragraph);
  }
  return fragment.outerHtml;
}

enum PsalmodyBlock { psalm, invitatoryPsalm, hymn, opening }

/// The spoken text of a sung block, keeping authored verse lines for hymns
/// and opening prayers and one line per strophe for psalms.
///
/// The visible strophes are links (see [preparePsalmChoirHtml]); a link is its
/// own accessibility node, and the reader drops such nodes while they are off
/// screen, so TalkBack skipped the psalms inside the long hour. The same text
/// as a plain label is part of the hour's text node instead.
String psalmPlainText(
  String html, {
  PsalmodyBlock block = PsalmodyBlock.psalm,
}) {
  final preserveLines =
      block == PsalmodyBlock.hymn || block == PsalmodyBlock.opening;
  final fragment = parseFragment(
    preserveLines ? html.replaceAll('</p>', '</p>\n') : html,
  );
  if (preserveLines) {
    return _textWithBreaks(fragment)
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .join('\n');
  }
  final strophes = fragment.querySelectorAll('p');
  final blocks = strophes.isEmpty
      ? [fragment.text ?? '']
      : [for (final strophe in strophes) strophe.text];
  return [
    for (final block in blocks)
      if (block.replaceAll(RegExp(r'\s+'), ' ').trim() case final line
          when line.isNotEmpty)
        line,
  ].join('\n');
}

String _choirLink(String html, int choir, int? mutedChoir) {
  final muted = choir == mutedChoir ? ' psalm-choir-muted' : '';
  return '<a href="psalm-choir:$choir" class="psalm-choir-strophe$muted">$html</a>';
}

/// Projects the choir onto the semantic units of each liturgical block.
///
/// Odd and even strophes represent the two choirs. When [selectedChoir] is
/// set, strophes belonging to that choir receive a muted style hook.
String preparePsalmChoirHtml(
  String html, {
  int? selectedChoir,
  PsalmodyMode mode = PsalmodyMode.leftBreak,
  PsalmodyBlock block = PsalmodyBlock.psalm,
}) {
  final mutedChoir =
      selectedChoir ??
      (mode == PsalmodyMode.alternatingStanzas &&
              (block == PsalmodyBlock.hymn || block == PsalmodyBlock.opening)
          ? 2
          : null);
  if (block == PsalmodyBlock.hymn) return _prepareHymnChoirs(html, mutedChoir);

  final opening = block == PsalmodyBlock.opening;
  final hasChoirs = block != PsalmodyBlock.invitatoryPsalm;
  final breakAfterMarker = mode != PsalmodyMode.alternatingStanzas;
  var openingStrophe = 0;
  return html.replaceAllMapped(_paragraphPattern, (match) {
    final attributes = match.group(1) ?? '';
    final content = match.group(2) ?? '';
    if (!opening &&
        !RegExp(
          r'''\bclass\s*=\s*["'][^"']*\bpsalm-strophe\b''',
          caseSensitive: false,
        ).hasMatch(attributes)) {
      return match.group(0)!;
    }

    final semanticChoir = int.tryParse(
      RegExp(r'data-psalm-choir="([12])"').firstMatch(attributes)?.group(1) ??
          '',
    );
    final choir = opening
        ? (openingStrophe++ % 2) + 1
        : semanticChoir ??
              (RegExp(
                    r'\bpsalm-strophe-even\b',
                    caseSensitive: false,
                  ).hasMatch(attributes)
                  ? 2
                  : 1);

    final fragment = parseFragment(content);
    // Keep an authored initial dagger with the following word even if the
    // opening antiphon did not match.
    final firstMarker = fragment.querySelector('.psalm-marker');
    if (firstMarker != null && isLeadingPsalmDagger(fragment, firstMarker)) {
      firstMarker.classes.add('psalm-opening-flexa');
    }
    // Let the renderer decide where cadence signs break the line, including
    // when the legacy break and its sign sit under different inline elements.
    _removePsalmLineBreaks(fragment, all: !opening && !breakAfterMarker);
    final pieces = fragment.nodes.expand(_choirPieces);
    final rendered = StringBuffer();
    final segments = <({String html, bool indent})>[];
    var indent = false;
    void finishLine({required bool indentNext}) {
      segments.add((html: rendered.toString(), indent: indent));
      rendered.clear();
      indent = indentNext;
    }

    final linked = StringBuffer();
    void flushLink() {
      if (linked.isEmpty) return;
      final text = linked.toString();
      rendered.write(hasChoirs ? _choirLink(text, choir, mutedChoir) : text);
      linked.clear();
    }

    for (final piece in pieces) {
      if (piece.isMarker) {
        flushLink();
        final cadence = parseFragment(
          piece.html,
        ).querySelector('.psalm-marker');
        final opensLine =
            cadence?.classes.contains('psalm-opening-flexa') ?? false;
        if (opensLine &&
            parseFragment(rendered.toString()).text!.trim().isNotEmpty) {
          finishLine(indentNext: false);
        }
        rendered.write(piece.html);
        final asterisk = cadence?.text.trim() == '*';
        if (breakAfterMarker &&
            cadence != null &&
            !opensLine &&
            (mode == PsalmodyMode.leftBreak || asterisk)) {
          finishLine(indentNext: mode == PsalmodyMode.leftBreakIndent);
        }
      } else {
        linked.write(piece.html);
      }
    }
    flushLink();
    if (segments.isNotEmpty) {
      if (parseFragment(rendered.toString()).text!.trim().isNotEmpty) {
        finishLine(indentNext: false);
      }
      final lines = StringBuffer();
      for (var i = 0; i < segments.length; i++) {
        // Ignore separator whitespace inherited from the source line.
        final segment = segments[i];
        final html = segment.html.replaceFirst(RegExp(r'^(\s|&nbsp;)+'), '');
        final continuation = i == 0 ? '' : ' psalm-continuation';
        final indentClass = segment.indent ? ' psalm-cadence-indent' : '';
        lines.write(
          '<span class="psalm-line$continuation$indentClass">$html</span>',
        );
      }
      return '<p$attributes>$lines</p>';
    }
    return '<p$attributes>$rendered</p>';
  });
}

/// Paragraphs and blank verse lines delimit hymn strophes. Leave the source
/// breaks in place, including double breaks in older span-based hymns.
String _prepareHymnChoirs(String html, int? mutedChoir) {
  final root = parseFragment(html);
  var choir = 2;
  const breakMarker = '\u0000';
  final blankLines = RegExp(
    r'\x00[ \t\r\n\u00a0]*\x00(?:[ \t\r\n\u00a0]*\x00)*',
  );

  List<dom.Node> styleStrophe(List<dom.Node> nodes) {
    if (nodes.every((node) => _textWithBreaks(node).trim().isEmpty)) {
      return nodes;
    }
    choir = 3 - choir;
    final result = StringBuffer();
    final linked = StringBuffer();
    void flush() {
      if (linked.isEmpty) return;
      result.write(_choirLink(linked.toString(), choir, mutedChoir));
      linked.clear();
    }

    for (final piece in nodes.expand(
      (node) => _choirPieces(node, keepLinks: true),
    )) {
      if (piece.isMarker) {
        flush();
        result.write(piece.html);
      } else {
        linked.write(piece.html);
      }
    }
    flush();
    return parseFragment(result.toString()).nodes.toList();
  }

  List<dom.Node> styleRun(List<dom.Node> nodes) {
    if (nodes.isEmpty) return const [];
    final content = dom.DocumentFragment()..nodes.addAll(nodes);
    final text = _textWithBreaks(content, separator: breakMarker);
    final gaps = blankLines.allMatches(text).toList();
    if (gaps.isEmpty) return styleStrophe(content.nodes.toList());
    final result = <dom.Node>[];
    var start = 0;
    for (final gap in gaps) {
      result.addAll(styleStrophe(_copyTextRange(content, start, gap.start)));
      result.addAll(_copyTextRange(content, gap.start, gap.end));
      start = gap.end;
    }
    result.addAll(styleStrophe(_copyTextRange(content, start, text.length)));
    return result;
  }

  void visit(dom.Node container) {
    final result = <dom.Node>[];
    final run = <dom.Node>[];
    void flush() {
      result.addAll(styleRun(run));
      run.clear();
    }

    for (final node in container.nodes.toList()) {
      if (node is dom.Element) {
        final isDirection = node.classes.any(
          (name) => const {
            'liturgical-heading',
            'liturgical-subheading',
            'liturgical-rubric',
            'hymn-direction',
          }.contains(name),
        );
        if (isDirection ||
            const {
              'h1',
              'h2',
              'h3',
              'h4',
              'h5',
              'h6',
              'hr',
            }.contains(node.localName)) {
          flush();
          result.add(node);
          continue;
        }
        if (const {
          'p',
          'div',
          'section',
          'blockquote',
        }.contains(node.localName)) {
          flush();
          visit(node);
          result.add(node);
          continue;
        }
      }
      run.add(node);
    }
    flush();
    container.nodes.clear();
    container.nodes.addAll(result);
  }

  visit(root);
  return root.outerHtml;
}

void _removePsalmLineBreaks(dom.Node root, {required bool all}) {
  var afterCadence = false;
  void visit(dom.Node node) {
    if (node is dom.Text) {
      final text = node.data.trimRight();
      if (text.isNotEmpty) {
        afterCadence = text.endsWith('†') || text.endsWith('*');
      }
    } else if (node is dom.Element && node.localName == 'br') {
      if (all || afterCadence) node.replaceWith(dom.Text(' '));
    } else {
      for (final child in node.nodes.toList()) {
        visit(child);
      }
    }
  }

  visit(root);
}

/// Lift cadence marks out of the choir link while preserving their inline
/// ancestors. flutter_html applies a link's color after descendant classes.
Iterable<({String html, bool isMarker})> _choirPieces(
  dom.Node node, {
  bool keepLinks = false,
}) sync* {
  if (node is! dom.Element) {
    yield (html: htmlEscape.convert(node.text ?? ''), isMarker: false);
    return;
  }
  final rubric =
      node.classes.contains('liturgical-rubric-inline') ||
      node.classes.contains('liturgical-rubric') ||
      node.classes.contains('office-speaker');
  if (node.classes.contains('psalm-marker') ||
      (rubric && node.querySelector('.psalm-marker') == null) ||
      (keepLinks && node.localName == 'a')) {
    yield (html: node.outerHtml, isMarker: true);
    return;
  }
  if (node.nodes.isEmpty) {
    yield (html: node.outerHtml, isMarker: false);
    return;
  }
  final outer = node.outerHtml;
  final openEnd = outer.indexOf('>') + 1;
  final closeStart = outer.lastIndexOf('</');
  if (closeStart < openEnd) {
    yield (html: outer, isMarker: false);
    return;
  }
  final opening = outer.substring(0, openEnd);
  final closing = outer.substring(closeStart);
  for (final child in node.nodes) {
    for (final piece in _choirPieces(child, keepLinks: keepLinks)) {
      yield (
        html: '$opening${piece.html}$closing',
        isMarker: rubric || piece.isMarker,
      );
    }
  }
}

String _markInlineReadingReference(String html) => html.replaceAllMapped(
  _paragraphPattern,
  (paragraph) {
    final content = paragraph.group(2) ?? '';
    final visible = _visibleText(content);
    if (!RegExp(
      r'^(?:ПЕРШАЕ|ДРУГОЕ|КАРОТКАЕ)?\s*ЧЫТАННЕ(?:\s|$)',
      caseSensitive: false,
    ).hasMatch(visible)) {
      return paragraph.group(0)!;
    }
    final marked = content.replaceFirstMapped(
      RegExp(r'\(([^<>]{1,80})\)'),
      (match) =>
          '<span class="liturgical-reading-reference">${match.group(0)}</span>',
    );
    return '<p${paragraph.group(1) ?? ''}>$marked</p>';
  },
);

String _normalizeLegacyPresentation(String html) => html.replaceAllMapped(
  RegExp(r'''\sstyle\s*=\s*(["'])(.*?)\1''', caseSensitive: false),
  (match) {
    var style = match.group(2) ?? '';
    style = style
        .replaceAll(
          RegExp(
            r'''(?:text-align|margin-left|font-size)\s*:[^;"']*;?''',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    return style.isEmpty
        ? ''
        : ' style=${match.group(1)}$style${match.group(1)}';
  },
);

String _normalizeRubricColors(String html) {
  return html.replaceAllMapped(
    RegExp(r'<(span|font)\b([^>]*)>', caseSensitive: false),
    (match) {
      final attributes = match.group(2) ?? '';
      final hasRubricColor = RegExp(
        r'''(?:color\s*:\s*(?:red|#ff0000)|color\s*=\s*["']?(?:red|#ff0000))''',
        caseSensitive: false,
      ).hasMatch(attributes);
      if (!hasRubricColor) return match.group(0)!;

      var cleaned = attributes
          .replaceAll(
            RegExp(r'color\s*:\s*(?:red|#ff0000)\s*;?', caseSensitive: false),
            '',
          )
          .replaceAll(
            RegExp(
              r'''\s+color\s*=\s*(?:["'](?:red|#ff0000)["']|(?:red|#ff0000))''',
              caseSensitive: false,
            ),
            '',
          );
      cleaned = _withClass(cleaned, 'liturgical-rubric-inline');
      return '<${match.group(1)}$cleaned>';
    },
  );
}

String _markLeadingMetadata(
  String html, {
  int? limit = 2,
  bool psalmMetadata = false,
}) {
  var remaining = limit;
  var canMark = true;
  return html.replaceAllMapped(_paragraphPattern, (match) {
    final attributes = match.group(1) ?? '';
    final content = match.group(2) ?? '';
    final visible = _visibleText(content);

    // Explicit document roles own their typography. In particular, opening
    // rubrics must not be reclassified as smaller leading metadata merely
    // because all of their source text is red or emphasized.
    if (_hasClass(attributes, 'liturgical-heading') ||
        _hasClass(attributes, 'liturgical-reference') ||
        _hasClass(attributes, 'responsory-turn') ||
        _hasClass(attributes, 'liturgical-rubric') ||
        _hasClass(attributes, 'office-reading-pericope-title') ||
        _hasClass(attributes, 'office-reading-source') ||
        _hasClass(attributes, 'office-reading-bibliography')) {
      return match.group(0)!;
    }

    if (RegExp(
      r'^(?:ПЕРШАЕ|ДРУГОЕ)\s+ЧЫТАННЕ\s*$',
      caseSensitive: false,
    ).hasMatch(visible)) {
      return '<p${_withClass(attributes, 'liturgical-heading')}>$content</p>';
    }

    final centered = RegExp(
      r'text-align\s*:\s*center',
      caseSensitive: false,
    ).hasMatch(attributes);
    final outerItalic = RegExp(
      r'font-style\s*:\s*italic',
      caseSensitive: false,
    ).hasMatch(attributes);
    final italic =
        outerItalic || _allVisibleTextStyled(content, italicOnly: true);
    final emphasized = italic || _allVisibleTextStyled(content);
    final red = _allVisibleTextIsRubric(content, visible);
    final psalmTitle =
        psalmMetadata &&
        RegExp(r'^Псальм\s+\d+', caseSensitive: false).hasMatch(visible);

    // Legacy instructions sometimes have only a red inline span. Their
    // semantic role is the entire paragraph, unlike K./N. dialogue markers.
    if (!psalmMetadata &&
        (red ||
            RegExp(
              r'color\s*:\s*(?:red|#ff0000)',
              caseSensitive: false,
            ).hasMatch(content)) &&
        RegExp(
          r'^(?:Потым|Калі|Пасля|Перад|Паводле)(?:\s|$|[.,])',
          caseSensitive: false,
        ).hasMatch(visible)) {
      return '<p${_withClass(attributes, 'liturgical-rubric')}>$content</p>';
    }

    final hasRoom = remaining == null || remaining! > 0;
    if (canMark && hasRoom && (centered || emphasized || red || psalmTitle)) {
      if (remaining != null && remaining! > 0) {
        remaining = remaining! - 1;
      }
      final className = psalmMetadata
          ? 'liturgical-subheading psalm-metadata${italic && !red && !psalmTitle ? ' psalm-subtitle' : ''}'
          : 'liturgical-subheading';
      return '<p${_withClass(attributes, className)}>$content</p>';
    }

    if (!RegExp(
      r'^(?:ПЕРШАЕ|ДРУГОЕ|КАРОТКАЕ)\s+ЧЫТАННЕ',
      caseSensitive: false,
    ).hasMatch(visible)) {
      canMark = false;
    }
    return match.group(0)!;
  });
}

bool _allVisibleTextStyled(String html, {bool italicOnly = false}) {
  final root = parseFragment(html);
  var sawText = false;
  var unstyled = false;
  void visit(dom.Node node, bool styled) {
    if (node is dom.Text) {
      if (node.data.trim().isNotEmpty) {
        sawText = true;
        if (!styled) unstyled = true;
      }
      return;
    }
    if (node is dom.Element) {
      final tag = node.localName;
      final style = node.attributes['style'] ?? '';
      styled =
          styled ||
          tag == 'em' ||
          tag == 'i' ||
          (!italicOnly && (tag == 'strong' || tag == 'b')) ||
          RegExp(
            r'font-style\s*:\s*italic',
            caseSensitive: false,
          ).hasMatch(style);
    }
    for (final child in node.nodes) {
      visit(child, styled);
    }
  }

  visit(root, false);
  return sawText && !unstyled;
}

bool _hasClass(String attributes, String className) {
  final match = RegExp(
    r'''\bclass\s*=\s*(["'])(.*?)\1''',
    caseSensitive: false,
  ).firstMatch(attributes);
  if (match == null) return false;
  return match
      .group(2)!
      .split(RegExp(r'\s+'))
      .any((value) => value.toLowerCase() == className.toLowerCase());
}

bool _allVisibleTextIsRubric(String content, String visible) {
  if (visible.isEmpty) return false;
  final styled = RegExp(
    r'''<(span|font)\b(?=[^>]*(?:color\s*:\s*(?:#ff0000|red)|color\s*=\s*["']?(?:#ff0000|red)))[^>]*>([\s\S]*?)</\1>''',
    caseSensitive: false,
  ).allMatches(content);
  if (styled.isEmpty) return false;
  final styledText = styled
      .map((match) => _visibleText(match.group(2)!))
      .join(' ');
  return _normalizeVisible(styledText) == _normalizeVisible(visible);
}

String _normalizeVisible(String value) =>
    value.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

/// Removes a trailing antiphon only when composition already owns the exact
/// external antiphon. Generic psalm HTML is otherwise left untouched.
String stripEmbeddedAntiphon(String html, {String? externalAntiphon}) {
  final expected = _normalizeVisible(_visibleText(externalAntiphon ?? ''));
  if (expected.isEmpty) return html;
  final matches = _paragraphPattern.allMatches(html).toList();
  if (matches.isEmpty) return html;
  final last = matches.last;
  var actual = _normalizeVisible(_visibleText(last.group(2) ?? ''));
  actual = actual.replaceFirst(RegExp(r'^ант\.?\s*', caseSensitive: false), '');
  final normalizedExpected = expected.replaceFirst(
    RegExp(r'^ант\.?\s*', caseSensitive: false),
    '',
  );
  if (actual != normalizedExpected) return html;
  return html.replaceRange(last.start, last.end, '');
}

bool ownsStructuredPsalmPackage(String html) =>
    RegExp(
      r'''class\s*=\s*["'][^"']*\bora-ant\b''',
      caseSensitive: false,
    ).hasMatch(html) &&
    RegExp(
      r'''class\s*=\s*["'][^"']*\bora-psalm\b''',
      caseSensitive: false,
    ).hasMatch(html);

bool structuredPsalmEndsWithAntiphon(String html) {
  final blocks = parseFragment(html).querySelectorAll('.ora-ant, .ora-psalm');
  return blocks.isNotEmpty && blocks.last.classes.contains('ora-ant');
}

/// Removes only the legacy structural label already supplied by composition.
/// Source/reference/body content following a break remains intact.
String stripLeadingReadingHeading(String html, String structuralLabel) {
  final expected = _normalizeVisible(structuralLabel);
  final fragment = parseFragment(html);

  // The legacy heading is sometimes its own paragraph and sometimes the
  // first line of a styled paragraph. Parsing first makes encoded spaces
  // (&#x20;, &#32; and &nbsp;) ordinary whitespace and keeps nested spans valid.
  final standalone = fragment
      .querySelectorAll('p, h1, h2, h3, h4, h5, h6')
      .where((element) => _normalizeVisible(element.text) == expected)
      .firstOrNull;
  if (standalone != null && _hasNoVisibleTextBefore(fragment, standalone)) {
    standalone.remove();
    return fragment.outerHtml;
  }

  final firstBreak = fragment.querySelector('br');
  if (firstBreak == null) return html;
  dom.Node lineRoot = fragment;
  var ancestor = firstBreak.parentNode;
  while (ancestor != null && ancestor != fragment) {
    if (ancestor is dom.Element &&
        const {'p', 'div', 'li'}.contains(ancestor.localName)) {
      lineRoot = ancestor;
      break;
    }
    ancestor = ancestor.parentNode;
  }

  final beforeBreak = <dom.Text>[];
  var reachedBreak = false;
  void collect(dom.Node node) {
    if (reachedBreak) return;
    if (identical(node, firstBreak)) {
      reachedBreak = true;
      return;
    }
    if (node is dom.Text) beforeBreak.add(node);
    for (final child in node.nodes.toList()) {
      collect(child);
      if (reachedBreak) return;
    }
  }

  collect(lineRoot);
  final firstLine = _normalizeVisible(
    beforeBreak.map((node) => node.data).join(' '),
  );
  if (firstLine != expected || !_hasNoVisibleTextBefore(fragment, lineRoot)) {
    return html;
  }

  for (final node in beforeBreak) {
    node.remove();
  }
  firstBreak.remove();
  return fragment.outerHtml;
}

bool _hasNoVisibleTextBefore(dom.Node root, dom.Node target) {
  var reachedTarget = false;
  final text = StringBuffer();

  void visit(dom.Node node) {
    if (reachedTarget) return;
    if (identical(node, target)) {
      reachedTarget = true;
      return;
    }
    if (node is dom.Text) text.write(node.data);
    for (final child in node.nodes) {
      visit(child);
      if (reachedTarget) return;
    }
  }

  visit(root);
  return reachedTarget && _normalizeVisible(text.toString()).isEmpty;
}

String _visibleText(String html) => html
    .replaceAll(RegExp(r'<[^>]*>'), ' ')
    .replaceAll(RegExp(r'&nbsp;|&#x0*20;', caseSensitive: false), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _withClass(String attributes, String className) {
  final classPattern = RegExp(
    r'''\bclass\s*=\s*(["'])(.*?)\1''',
    caseSensitive: false,
  );
  final match = classPattern.firstMatch(attributes);
  if (match == null) return '$attributes class="$className"';
  final quote = match.group(1)!;
  final classes = match.group(2)!;
  final replacement = 'class=$quote$classes $className$quote';
  return attributes.replaceRange(match.start, match.end, replacement);
}
