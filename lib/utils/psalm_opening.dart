import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' show parseFragment;

final _antiphonLabel = RegExp(
  r'^\s*(?:[1-9]\s*)?ант\.\s*',
  caseSensitive: false,
);
final _verseNumber = RegExp(r'^\s*\d+[.)]\s*');
final _doxology = RegExp(
  r'^(?:Хвала Айцу|Хвала Отцу|Як была спрадвеку)(?:\s|[,.]|$)',
  caseSensitive: false,
);
final _nonWords = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// Display-only: mark where the prayer can resume without hiding the opening.
String formatPsalmOpening(String psalmHtml, String? selectedAntiphonHtml) {
  final antiphon = _words(
    _visibleText(
      parseFragment(selectedAntiphonHtml ?? ''),
    ).replaceFirst(_antiphonLabel, ''),
  );
  if (antiphon.isEmpty) return psalmHtml;

  final root = parseFragment(psalmHtml);
  final strophes = root
      .querySelectorAll('p.psalm-strophe')
      .where(_isPsalmParagraph);
  if (strophes.isEmpty || root.querySelector('.psalm-opening-flexa') != null) {
    return psalmHtml;
  }
  var paragraph = strophes.first;

  // A legacy opening can end at a dagger in a separate paragraph without an
  // asterisk. It still belongs before the first normal strophe.
  var previous = paragraph.previousElementSibling;
  while (previous?.localName == 'p' && _visibleText(previous!).trim().isEmpty) {
    previous = previous.previousElementSibling;
  }
  if (previous != null &&
      _isPsalmParagraph(previous) &&
      _psalmWords(_visibleText(previous)).isNotEmpty &&
      _visibleText(previous).trimRight().endsWith('†') &&
      previous.querySelector('.psalm-marker') != null) {
    paragraph = previous;
  }

  final visible = _visibleText(paragraph).trim();
  final opening = _psalmWords(visible);
  final next = _followingParagraph(paragraph);
  // A source can split a verse at its first cadence into two paragraphs.
  final tail =
      (visible.endsWith('*') || visible.endsWith('†')) &&
          next != null &&
          _isPsalmParagraph(next) &&
          _psalmWords(_visibleText(next)).isNotEmpty &&
          next.querySelector('.psalm-marker') == null
      ? next
      : null;
  final splitOpening = tail == null
      ? ''
      : '$opening ${_psalmWords(_visibleText(tail))}';
  if (antiphon == opening || antiphon == splitOpening) {
    var continuation = tail != null && antiphon != opening
        ? _followingParagraph(tail)
        : next;
    final isolated =
        continuation != null && _visibleText(continuation).trim() == '†'
        ? continuation
        : null;
    if (isolated != null) continuation = _followingParagraph(isolated);
    if (continuation == null ||
        !_isPsalmParagraph(continuation) ||
        _psalmWords(_visibleText(continuation)).isEmpty) {
      return psalmHtml;
    }
    _markParagraphStart(continuation);
    isolated?.remove();
    return root.outerHtml;
  }

  final markers = paragraph.querySelectorAll('.psalm-marker');
  final index = markers.indexWhere(
    (marker) => _psalmWords(_textBefore(paragraph, marker)) == antiphon,
  );
  if (index < 0) return psalmHtml;
  final cadence = markers[index];
  var marker = index + 1 < markers.length ? markers[index + 1] : null;
  if (marker == null ||
      marker.text.trim() != '†' ||
      _psalmWords(_textBefore(paragraph, marker)) != antiphon) {
    marker = _newMarker();
    final siblings = cadence.parentNode!.nodes;
    siblings.insertAll(siblings.indexOf(cadence) + 1, [dom.Text(' '), marker]);
  }
  _attachFollowingWord(paragraph, marker);
  return root.outerHtml;
}

bool _isPsalmParagraph(dom.Element paragraph) {
  final text = _visibleText(paragraph).trim();
  return paragraph.localName == 'p' &&
      !paragraph.classes.contains('liturgical-heading') &&
      !paragraph.classes.contains('liturgical-subheading') &&
      !_antiphonLabel.hasMatch(text) &&
      !_doxology.hasMatch(text);
}

dom.Element? _followingParagraph(dom.Element paragraph) {
  var element = paragraph.nextElementSibling;
  while (element?.localName == 'p' && _visibleText(element!).trim().isEmpty) {
    element = element.nextElementSibling;
  }
  return element;
}

dom.Element _newMarker() => dom.Element.tag('span')
  ..classes.add('psalm-marker')
  ..nodes.add(dom.Text('†'));

void _markParagraphStart(dom.Element paragraph) {
  var marker = paragraph.querySelector('.psalm-marker');
  if (marker == null || !isLeadingPsalmDagger(paragraph, marker)) {
    _trimLeadingSpace(paragraph.nodes.toList());
    marker = _newMarker();
    paragraph.nodes.insert(0, marker);
  }
  _attachFollowingWord(paragraph, marker);
}

/// An existing dagger at the start of a strophe belongs to its next word.
bool isLeadingPsalmDagger(dom.Node strophe, dom.Element marker) =>
    marker.text.trim() == '†' && _textBefore(strophe, marker).trim().isEmpty;

bool _trimLeadingSpace(List<dom.Node> nodes) {
  for (final node in nodes) {
    if (node is dom.Text) {
      node.data = node.data.replaceFirst(RegExp(r'^[\s\u00a0]+'), '');
      if (node.data.isNotEmpty) return true;
    } else if (node is dom.Element &&
        node.localName != 'br' &&
        _trimLeadingSpace(node.nodes.toList())) {
      return true;
    }
    node.remove();
  }
  return false;
}

void _attachFollowingWord(dom.Element paragraph, dom.Element marker) {
  marker.classes.add('psalm-opening-flexa');
  for (
    dom.Node node = marker;
    !identical(node, paragraph);
    node = node.parentNode!
  ) {
    final siblings = node.parentNode!.nodes;
    if (_trimLeadingSpace(siblings.skip(siblings.indexOf(node) + 1).toList())) {
      break;
    }
  }
  final siblings = marker.parentNode!.nodes;
  siblings.insert(siblings.indexOf(marker) + 1, dom.Text('\u00a0'));
}

String _words(String text) => text
    .replaceAll(RegExp(r'[\u00ad\u2060]'), '')
    .replaceAll(_nonWords, ' ')
    .trim()
    .toLowerCase();

String _psalmWords(String text) => _words(text.replaceFirst(_verseNumber, ''));

String _visibleText(dom.Node node) {
  if (node is dom.Text) return node.data;
  if (node is dom.Element && node.localName == 'br') return ' ';
  final text = node.nodes.map(_visibleText).join();
  return node is dom.Element && node.localName == 'p' ? '$text ' : text;
}

String _textBefore(dom.Node paragraph, dom.Element marker) {
  var text = '';
  for (
    dom.Node node = marker;
    !identical(node, paragraph);
    node = node.parentNode!
  ) {
    final siblings = node.parentNode!.nodes;
    text =
        siblings.take(siblings.indexOf(node)).map(_visibleText).join() + text;
  }
  return text;
}

String addOpeningAntiphonFlexa(String html) {
  if (html.isEmpty) return html;
  final root = parseFragment(html);
  final paragraphs = root
      .querySelectorAll('p')
      .where((p) => _visibleText(p).trim().isNotEmpty);
  final dom.Node target = paragraphs.isEmpty ? root : paragraphs.last;
  final visible = _visibleText(target).trim();
  if (visible.isEmpty || visible.endsWith('†')) return html;
  target.nodes.add(dom.Text(' '));
  target.nodes.add(
    dom.Element.tag('span')
      ..classes.add('psalm-antiphon-flexa')
      ..nodes.add(dom.Text('†')),
  );
  return root.outerHtml;
}
