import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' show parseFragment;

/// Display-only: mark where the prayer can resume without hiding the opening.
/// The legacy name is retained for existing callers.
String omitEchoedPsalmOpening(String psalmHtml, String? selectedAntiphonHtml) {
  if (selectedAntiphonHtml == null || selectedAntiphonHtml.isEmpty) {
    return psalmHtml;
  }
  final root = parseFragment(psalmHtml);
  final paragraph = root.querySelector('p.psalm-strophe');
  final marker = paragraph?.querySelector('.psalm-marker');
  if (paragraph == null || marker == null ||
      (marker.text.trim() != '†' && marker.text.trim() != '*')) {
    return psalmHtml;
  }
  if (root.querySelector('.psalm-opening-flexa') != null) return psalmHtml;
  final antiphon = _words((parseFragment(selectedAntiphonHtml).text ?? '')
      .replaceFirst(RegExp(r'^\s*(?:[1-9]\s*)?ант\.\s*', caseSensitive: false), ''));
  final prefix = _words(_textBefore(paragraph, marker)
      .replaceFirst(RegExp(r'^\s*\d+[.)]\s*'), ''));
  final opening = _words(paragraph.text.replaceFirst(RegExp(r'^\s*\d+[.)]\s*'), ''));
  if (antiphon.isEmpty || prefix.isEmpty) return psalmHtml;

  final paragraphs = root.querySelectorAll('p');
  dom.Element? nextParagraph(dom.Element p) {
    for (final next in paragraphs.skip(paragraphs.indexOf(p) + 1)) {
      if (next.text.trim().isNotEmpty) return next;
    }
    return null;
  }

  bool isBody(dom.Element? p) => p != null &&
      p.classes.contains('psalm-strophe') &&
      !RegExp(r'^(?:Хвала Айцу|Як была спрадвеку)', caseSensitive: false)
          .hasMatch(p.text.trim());

  if (antiphon == opening && opening != prefix) {
    var next = nextParagraph(paragraph);
    final standalone = next?.text.trim() == '†' ? next : null;
    if (standalone != null) next = nextParagraph(standalone);
    if (!isBody(next)) return psalmHtml;
    _markParagraphStart(next!);
    standalone?.remove();
    return root.outerHtml;
  }

  if (antiphon != prefix || opening == prefix) return psalmHtml;
  // Keep the original cadence, even if it is itself a dagger.
  // Reuse a source continuation dagger immediately following it.
  dom.Element? continuation;
  for (final candidate in paragraph.querySelectorAll('.psalm-marker').skip(1)) {
    if (candidate.text.trim() == '†' &&
        _words(_textBefore(paragraph, candidate)) == _words(_textBefore(paragraph, marker))) {
      continuation = candidate;
      break;
    }
  }
  if (continuation == null) {
    continuation = _continuationMarker();
    final parent = marker.parentNode!;
    final index = parent.nodes.indexOf(marker) + 1;
    parent.nodes.insertAll(index, [dom.Text(' '), continuation]);
  }
  continuation.classes.add('psalm-opening-flexa');
  _attachFollowingWord(paragraph, continuation);
  return root.outerHtml;
}

dom.Element _continuationMarker() => dom.Element.tag('span')
  ..classes.addAll(['psalm-marker', 'psalm-opening-flexa'])
  ..nodes.add(dom.Text('†'));

void _markParagraphStart(dom.Element paragraph) {
  final first = paragraph.querySelector('.psalm-marker');
  final dom.Element marker;
  if (first != null && first.text.trim() == '†' &&
      _textBefore(paragraph, first).trim().isEmpty) {
    marker = first;
    marker.classes.add('psalm-opening-flexa');
  } else {
    marker = _continuationMarker();
    paragraph.nodes.insert(0, marker);
  }
  _attachFollowingWord(paragraph, marker);
}

/// Remove a legacy explicit break directly after the continuation marker.
/// Keep inline wrappers around the actual following word.
void _attachFollowingWord(dom.Element paragraph, dom.Element marker) {
  bool trimStart(dom.Node node) {
    if (node is dom.Text) {
      node.data = node.data.replaceFirst(RegExp(r'^[\s\u00a0]+'), '');
      return node.data.isNotEmpty;
    }
    if (node is dom.Element && node.localName == 'br') return false;
    for (final child in node.nodes.toList()) {
      if (trimStart(child)) return true;
      child.remove();
    }
    return false;
  }

  dom.Node cursor = marker;
  while (!identical(cursor, paragraph)) {
    final parent = cursor.parentNode!;
    var found = false;
    for (final node in parent.nodes.skip(parent.nodes.indexOf(cursor) + 1).toList()) {
      if (trimStart(node)) {
        found = true;
        break;
      }
      node.remove();
    }
    if (found) break;
    cursor = parent;
  }
  final parent = marker.parentNode!;
  parent.nodes.insert(parent.nodes.indexOf(marker) + 1, dom.Text('\u00a0'));
}

String _words(String text) => text
    .replaceAll(RegExp(r'[\s.,;:!?…“”«»()\[\]†*–—-]+'), ' ')
    .trim()
    .toLowerCase();

String _textBefore(dom.Element paragraph, dom.Element marker) {
  dom.Node current = marker;
  var result = '';
  while (!identical(current, paragraph)) {
    final parent = current.parentNode;
    if (parent == null) return '';
    result = parent.nodes
        .take(parent.nodes.indexOf(current))
        .map((node) => node.text ?? '')
        .join() + result;
    current = parent;
  }
  return result;
}

String addOpeningAntiphonFlexa(String html) {
  if (html.isEmpty) return html;
  final root = parseFragment(html);
  final paragraphs = root.querySelectorAll('p');
  final dom.Node target = paragraphs.isEmpty ? root : paragraphs.last;
  if ((target.text ?? '').trimRight().endsWith('†')) return html;
  if ((target.text ?? '').trim().isEmpty) return html;
  target.nodes.add(dom.Text(' '));
  target.nodes.add(
    dom.Element.tag('span')
      ..classes.add('psalm-antiphon-flexa')
      ..nodes.add(dom.Text('†')),
  );
  return root.outerHtml;
}
