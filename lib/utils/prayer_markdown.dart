import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' show parseFragment;
import 'package:markdown/markdown.dart' as md;
import 'package:mybrev_flutter/utils/prayer_html.dart';
import 'package:mybrev_flutter/utils/prayer_legacy.dart';

const prayerSpeakers = {
  'К.': 'cantor',
  'С.': 'priest',
  'Н.': 'people',
  'Д.': 'deacon',
  'Л.': 'reader',
  'Ц.': 'celebrant',
  'V.': 'versicle',
  'R.': 'response',
};

/// CommonMark prayer reader, MyBrev interpretation contract 1.1. All legacy
/// projection is in memory. Quotes admit only bare abbreviated labels; Mass
/// opts out of the generic compatibility rules entirely.
String prayerMarkdownToHtml(
  String source, {
  bool recognizeSpeakers = true,
  String documentTitle = '',
  bool verse = false,
}) {
  if (source.trim().isEmpty) return '';
  final document = md.Document(
    extensionSet: md.ExtensionSet.none,
    withDefaultBlockSyntaxes: false,
    blockSyntaxes: [
      _RubricSyntax(),
      const md.EmptyBlockSyntax(),
      const md.FencedCodeBlockSyntax(),
      const md.SetextHeaderSyntax(),
      const md.HeaderSyntax(),
      const md.CodeBlockSyntax(),
      const md.BlockquoteSyntax(),
      const md.HorizontalRuleSyntax(),
      const md.UnorderedListSyntax(),
      const md.OrderedListSyntax(),
      const md.LinkReferenceDefinitionSyntax(),
      const md.ParagraphSyntax(),
    ],
    inlineSyntaxes: [_ReadingBreakSyntax()],
  );
  // Keep physical lines until eligibility is decided; collect references before
  // parsing inlines. Raw HTML block/inline syntaxes are deliberately disabled.
  final nodes = md.BlockParser(
    source
        .replaceAll(RegExp(r'\r\n?'), '\n')
        .split('\n')
        .map(md.Line.new)
        .toList(),
    document,
  ).parseLines();
  _parseInlines(nodes, document, recognizeSpeakers: recognizeSpeakers);
  _omitRepeatedHeading(nodes, documentTitle);
  final html = sanitizePrayerHtml(md.renderToHtml(nodes));
  if (!recognizeSpeakers) return html;
  final fragment = parseFragment(html);
  for (final paragraph
      in fragment.children.where((e) => e.localName == 'p').toList()) {
    _markPrayerTextRoles(paragraph, verse: verse);
  }
  return fragment.outerHtml;
}

final _joinedPrayerTurns = RegExp(
  r'^\*([КСНДЛЦУVR]\.:?)[ \t]+([^*]+[,.!?])\*\*(Усе:)[ \t]+([^*]+[.!?])\*$',
  multiLine: true,
);
final _stationHeading = RegExp(r'^Стацыя\s+[IVXLCDMІ0-9]+[.:]\s+\S');

final _invitation = RegExp(r'^\s*(Мол[іi]мся|Памол[іi]мся)([.:]?)(?=\s|$)');
final _prayerHeading = RegExp(r'^\s*(Малітва[.:]?)\s*$');

// A name slot is established by an explicit instruction or a confirmed
// liturgical formula in the local corpus.
final _nameSlot = RegExp(
  r'(?<![\p{L}\p{N}.])N\.(?![\p{L}\p{N}])',
  unicode: true,
);
final _nameHint = RegExp(
  r'^\s*\((?:імя|называецца імя|апякун памерлага|маю дачку)',
  caseSensitive: false,
);
final _nameFormula = RegExp(
  r'(?:да[её]м імя|ад імя|слуг[а-яіўё]* (?:Тва[а-яіўё]+(?: \(Тва[а-яіўё]+\))?)|(?:тва[а-яіўё]+|сва[а-яіўё]+) слуг[а-яіўё]*|(?:сына|дачку|біскупа|мітрапаліта|папам нашым|біскупам нашым|душу|паводле|secundum|Papa nostro|Episcopo nostro))\s+$',
  caseSensitive: false,
);
final _initialFollower = RegExp(r'^\s+\p{Lu}', unicode: true);

Iterable<RegExpMatch> _nameSlots(String line) =>
    _nameSlot.allMatches(line).where((m) {
      final after = line.substring(m.end);
      return _nameHint.hasMatch(after) ||
          (_nameFormula.hasMatch(line.substring(0, m.start)) &&
              !_initialFollower.hasMatch(after));
    });

final _blessingCross = RegExp('✠');
final _blessingWordBefore = RegExp(
  r'(?:^|[\s\p{P}])благасла[ўв][а-яіўё]*[\s,;:]*$',
  caseSensitive: false,
  unicode: true,
);
final _fatherAndSonBefore = RegExp(
  r'(?:айца\s+і\s+сына|айцец,?\s+і\s+сын)[\s,]*$',
  caseSensitive: false,
);
final _spiritAfter = RegExp(
  r'^\s+і (?:духа святога|дух святы)(?=[\s\p{P}]|$)',
  caseSensitive: false,
  unicode: true,
);
final _scapularBefore = RegExp(r'гэты шкаплер\s*$', caseSensitive: false);
final _scapularAfter = RegExp(r'^\s+у гонар\s', caseSensitive: false);
final _prayerBookBefore = RegExp(
  r'гэтага малітоўніка\s*$',
  caseSensitive: false,
);
final _prayerBookAfter = RegExp(r'^\s+будзе ўзносіць\s', caseSensitive: false);

Iterable<RegExpMatch> _blessingCrosses(
  String line,
) => _blessingCross.allMatches(line).where((cross) {
  final before = line.substring(0, cross.start);
  final after = line.substring(cross.end);
  return _blessingWordBefore.hasMatch(before) ||
      (_fatherAndSonBefore.hasMatch(before) && _spiritAfter.hasMatch(after)) ||
      (_scapularBefore.hasMatch(before) && _scapularAfter.hasMatch(after)) ||
      (_prayerBookBefore.hasMatch(before) && _prayerBookAfter.hasMatch(after));
});

/// Read visible text across emphasis boundaries, then place each span inside
/// the original run. Links, quotations and code keep their original meaning.
void _markPrayerTextRoles(dom.Element paragraph, {required bool verse}) {
  final runs = <({dom.Text node, int offset})>[];
  var line = StringBuffer();
  var lineCount = 1;
  var hasTextRole = false;
  final hasSpeaker = paragraph.querySelector('.prayer-speaker') != null;
  void finishLine() {
    final text = line.toString();
    final invite = _invitation.firstMatch(text);
    final heading = _prayerHeading.firstMatch(text);
    final role = heading != null
        ? 'prayer-section-heading'
        : invite != null &&
              (invite[2]!.isNotEmpty ||
                  text.substring(invite.end).trim().isEmpty)
        ? 'prayer-invitation'
        : null;
    final ranges = <({int start, int end, String role})>[];
    if (role != null) {
      final match = heading ?? invite!;
      final start = text.indexOf(match[1]!);
      ranges.add((
        start: start,
        end: heading == null ? match.end : start + match[1]!.length,
        role: role,
      ));
      hasTextRole = true;
    }
    for (final m in _nameSlots(text)) {
      ranges.add((start: m.start, end: m.end, role: 'prayer-name-slot'));
    }
    for (final m in _blessingCrosses(text)) {
      ranges.add((start: m.start, end: m.end, role: 'prayer-blessing-cross'));
    }
    ranges.sort((left, right) => left.start.compareTo(right.start));
    for (final run in runs) {
      final value = run.node.data;
      final parent = run.node.parentNode!;
      var written = 0;
      for (final range in ranges) {
        final from = (range.start - run.offset).clamp(0, value.length);
        final to = (range.end - run.offset).clamp(0, value.length);
        if (from >= to) continue;
        parent.insertBefore(dom.Text(value.substring(written, from)), run.node);
        parent.insertBefore(
          dom.Element.tag('span')
            ..classes.add(range.role)
            ..text = value.substring(from, to),
          run.node,
        );
        written = to;
      }
      if (written > 0) {
        parent.insertBefore(dom.Text(value.substring(written)), run.node);
        run.node.remove();
      }
    }
    runs.clear();
    line = StringBuffer();
  }

  void visit(dom.Node node) {
    if (node is dom.Text) {
      runs.add((node: node, offset: line.length));
      line.write(node.data);
    } else if (node is dom.Element) {
      if (node.localName == 'br') {
        finishLine();
        lineCount++;
      } else if (node.classes.contains('prayer-line-indent') ||
          (line.toString().trim().isEmpty &&
              node.classes.contains('prayer-speaker'))) {
        return;
      } else if ({'em', 'strong'}.contains(node.localName)) {
        for (final child in node.nodes.toList()) {
          visit(child);
        }
      } else {
        line.write('\uffff');
      }
    }
  }

  for (final child in paragraph.nodes.toList()) {
    visit(child);
  }
  final station =
      paragraph.children.length == 1 &&
      paragraph.children.single.localName == 'strong' &&
      _stationHeading.hasMatch(paragraph.text.trim());
  final standaloneHeading =
      lineCount == 1 && !hasSpeaker && _prayerHeading.hasMatch(line.toString());
  finishLine();
  if (standaloneHeading || station) {
    final heading = dom.Element.tag('h2')
      ..nodes.addAll(paragraph.nodes.toList());
    paragraph.replaceWith(heading);
  } else if (verse && lineCount > 1 && !hasSpeaker && !hasTextRole) {
    paragraph.classes.add('prayer-strophe');
  }
}

/// Only a real leading heading can duplicate the document title. The first
/// line of a paragraph can be an incipit, even if it matches the title exactly.
void _omitRepeatedHeading(List<md.Node> nodes, String title) {
  if (title.trim().isEmpty || nodes.length < 2) return;
  final heading = nodes.first;
  if (heading is! md.Element || !RegExp(r'^h[1-6]$').hasMatch(heading.tag)) {
    return;
  }

  bool isTextOrEmphasis(md.Node node) =>
      node is md.Text ||
      node is md.Element &&
          (node.tag == 'em' || node.tag == 'strong') &&
          node.children!.every(isTextOrEmphasis);

  String comparable(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  if (heading.children!.every(isTextOrEmphasis) &&
      comparable(heading.textContent) == comparable(title) &&
      nodes.skip(1).any((node) => node.textContent.trim().isNotEmpty)) {
    nodes.removeAt(0);
  }
}

final _lineIndent = RegExp(r'^(?:[ \t\u00a0]|&nbsp;|&#160;|&#x[aA]0;)+');

/// Keep authored whitespace in paragraph lines through flutter_html's
/// whitespace processing. Lists, code and other block syntax have already
/// been parsed, so their structural indentation remains with CommonMark.
void _preserveLineIndent(List<md.Node> nodes) {
  var atStart = true;
  void visit(List<md.Node> children) {
    for (var index = 0; index < children.length; index++) {
      final node = children[index];
      if (node is md.Element && node.tag == 'br') {
        atStart = true;
      } else if (node is md.Element &&
          {'em', 'strong', 'a'}.contains(node.tag)) {
        visit(node.children!);
      } else if (node is md.Text && atStart && node.text.isNotEmpty) {
        final indent = _lineIndent.firstMatch(node.text);
        if (indent != null) {
          final spaces = indent[0]!
              .replaceAll(RegExp(r'&nbsp;|&#160;|&#x[aA]0;'), ' ')
              .replaceAll(' ', ' ')
              .replaceAll('	', '    ');
          final rest = node.text.substring(indent.end);
          children.replaceRange(index, index + 1, [
            md.Element.text('span', spaces)
              ..attributes['class'] = 'prayer-line-indent',
            if (rest.isNotEmpty) md.Text(rest),
          ]);
          if (rest.isNotEmpty) index++;
        }
        atStart = false;
      } else if (node.textContent.isNotEmpty || node is md.Element) {
        atStart = false;
      }
    }
  }

  visit(nodes);
}

void _parseInlines(
  List<md.Node> nodes,
  md.Document document, {
  required bool recognizeSpeakers,
  bool paragraph = false,
  bool excluded = false,
  bool quoted = false,
}) {
  for (var i = 0; i < nodes.length; i++) {
    final node = nodes[i];
    if (node is md.UnparsedContent) {
      var source = node.textContent;
      Map<int, String>? labels;
      if (recognizeSpeakers && paragraph && !excluded && !quoted) {
        source = source.replaceAllMapped(
          _joinedPrayerTurns,
          (match) => '${match[1]} _${match[2]}_\n${match[3]} _${match[4]}_',
        );
        final projection = projectPrayerParagraph(source, document);
        source = projection.source;
        labels = projection.labels;
      }
      final inlines = document.parseInline(source);
      if (recognizeSpeakers && paragraph && !excluded) {
        _markSpeakers(inlines, source.split('\n'), labels: labels);
      }
      if (recognizeSpeakers && paragraph && !excluded) {
        _preserveLineIndent(inlines);
      }
      nodes.replaceRange(i, i + 1, inlines);
      i += inlines.length - 1;
    } else if (node is md.Element && node.children != null) {
      if (recognizeSpeakers &&
          !excluded &&
          !quoted &&
          node.tag == 'p' &&
          node.children!.length == 1 &&
          node.children!.first is md.UnparsedContent) {
        final source = node.children!.first.textContent;
        if (!source.contains('\n') &&
            prayerDirections.contains(
              prayerInlineText(document.parseInline(source)).trim(),
            )) {
          nodes[i] = md.Element('aside', [node])
            ..attributes['class'] = 'prayer-rubric';
          _parseInlines(node.children!, document, recognizeSpeakers: false);
          continue;
        }
      }
      _parseInlines(
        node.children!,
        document,
        recognizeSpeakers: recognizeSpeakers,
        paragraph: node.tag == 'p',
        excluded: excluded || {'aside', 'li', 'pre', 'code'}.contains(node.tag),
        quoted: quoted || node.tag == 'blockquote',
      );
    }
  }
}

void _markSpeakers(
  List<md.Node> nodes,
  List<String> lines, {
  Map<int, String>? labels,
}) {
  var line = 0;
  var start = true;
  // Match the web's flat inline token stream. Opening/closing emphasis disables
  // a prefix at that position, but a physical break inside emphasis starts a
  // new reply. Author formatting remains on the words surrounding the label.
  void visit(List<md.Node> children) {
    for (var i = 0; i < children.length; i++) {
      final node = children[i];
      if (start && node is md.Text && line < lines.length) {
        final label = labels != null ? labels[line] : prayerPrefix(lines[line]);
        if (label != null &&
            (labels != null || RegExp(r'^[КСНДЛЦУVR]\.').hasMatch(label))) {
          final indent = RegExp(r'^ {0,3}').firstMatch(lines[line])![0]!;
          if (node.text.startsWith('$indent$label')) {
            final span = md.Element.text('span', label)
              ..attributes['class'] = 'prayer-speaker'
              ..attributes['data-role'] =
                  prayerRoles[label.replaceFirst(RegExp(r'\.:$'), '.')]!;
            final replacement = <md.Node>[
              if (indent.isNotEmpty) md.Text(indent),
              span,
              md.Text(node.text.substring(indent.length + label.length)),
            ];
            children.replaceRange(i, i + 1, replacement);
            i += replacement.length - 1;
          }
        }
      }
      if (node is md.Element && node.tag == 'br') {
        line++;
        start = true;
      } else {
        start = false;
        if (node is md.Element && {'em', 'strong', 'a'}.contains(node.tag)) {
          visit(node.children ?? []);
          start = false;
        }
      }
    }
  }

  visit(nodes);
}

class _ReadingBreakSyntax extends md.InlineSyntax {
  _ReadingBreakSyntax() : super(r'(?:\\| {2,})?\n');
  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(md.Element.empty('br'));
    return true;
  }
}

class _RubricSyntax extends md.BlockSyntax {
  // Cache once per block parser, including nested quote/list parsers, to avoid
  // quadratic lookahead when an imported source contains many unclosed fences.
  final _closed = Expando<Map<md.Line, bool>>();
  @override
  RegExp get pattern => RegExp(r'^ {0,3}:::rubric\s*$');
  @override
  bool canParse(md.BlockParser parser) {
    if (!super.canParse(parser)) return false;
    var closed = _closed[parser];
    if (closed == null) {
      closed = <md.Line, bool>{};
      var found = false;
      for (final line in parser.lines.reversed) {
        closed[line] = found;
        if (line.content.trim() == ':::') found = true;
      }
      _closed[parser] = closed;
    }
    return closed[parser.current] ?? false;
  }

  @override
  md.Node parse(md.BlockParser parser) {
    parser.advance();
    final lines = <md.Line>[];
    while (!parser.isDone && parser.current.content.trim() != ':::') {
      lines.add(parser.current);
      parser.advance();
    }
    if (!parser.isDone) parser.advance();
    return md.Element(
      'aside',
      md.BlockParser(lines, parser.document).parseLines(),
    )..attributes['class'] = 'prayer-rubric';
  }
}
