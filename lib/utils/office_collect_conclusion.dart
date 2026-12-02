import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' show parseFragment;

/// Display-only conclusion of the concluding prayer, chosen by the Hour:
/// full — Office of Readings, Lauds, Vespers; short — daytime Hours, Compline.
/// One stored prayer serves several Hours, so the data are never rewritten.
/// Every formula is the approved Belarusian text already used in the corpus.
/// Twin: mybrev src/utils/officeCollectConclusion.js.
enum CollectConclusion { full, short }

const fullOfficeCollectConclusion =
    'Праз Пана нашага Езуса Хрыста, Твайго Сына, які з Табою жыве і '
    'валадарыць у еднасці Духа Святога, Бог, праз усе вякі вечныя. Амэн.';

// Prayer to the Father; the Son named at the end; prayer to the Son.
const _father = (
  full: fullOfficeCollectConclusion,
  short: 'Праз Хрыста, Пана нашага. Амэн.',
);
const _son = (
  full:
      'Які з Табою жыве і валадарыць у еднасці Духа Святога, Бог, '
      'праз усе вякі вечныя. Амэн.',
  short: 'Які жыве і валадарыць праз усе вякі вечныя. Амэн.',
);
const _toSon = (
  full:
      'Які жывеш і валадарыш з Богам Айцом у еднасці Духа Святога, Бог, '
      'праз усе вякі вечныя. Амэн.',
  short: 'Які жывеш і валадарыш праз усе вякі вечныя. Амэн.',
);

// Case matters: a lowercase «які з Табою…» is part of the prayer's sentence.
RegExp _pattern(String text) => RegExp('${text.replaceAll(' ', r'\s+')}\\s*\$');
const _amen = r'(?:\s+Амэн\.?)?';
const _forever = '(?:(?:праз усе )?(?:на )?(?:вякі|векі) вечныя)';
const _both = {CollectConclusion.full, CollectConclusion.short};
const _shortOnly = {CollectConclusion.short};
const _fullOnly = {CollectConclusion.full};

final _rules = [
  // Stored short forms (one with the doubled word that occurs in a source).
  (_father, _both, _pattern(r'Праз Пана нашага(?: нашага)?\.?')),
  (_son, _both, _pattern(r'Які з Табою жыве(?: і валадарыць)?\.?')),
  // Stored full forms: shortened only where the Hour takes the short one.
  (
    _father,
    _shortOnly,
    _pattern(
      'Праз Пана нашага Езуса Хрыста, Твайго Сына, які з Табою жыве і '
      'валадарыць у еднасці Духа Святога, Бог, праз усе вякі вечныя\\.?'
      '$_amen',
    ),
  ),
  (
    _son,
    _shortOnly,
    _pattern(
      'Які з Табою жыве і валадарыць у еднасці Духа Святога, Бог, '
      'праз усе вякі вечныя\\.?$_amen',
    ),
  ),
  (
    _toSon,
    _shortOnly,
    _pattern(
      'Які жывеш і валадарыш з Богам Айцом у еднасці Духа Святога, Бог, '
      'праз усе вякі вечныя\\.?$_amen',
    ),
  ),
  // The short form of a prayer to the Son, stored for the daytime.
  (_toSon, _fullOnly, _pattern('Які жывеш і валадарыш $_forever\\.?$_amen')),
];

/// Letters typed in the sources as Latin look-alikes; same length.
String _lookalikes(String text) =>
    text.replaceAll('i', 'і').replaceAll('I', 'І');

/// [text] with the conclusion at its end replaced, or null.
String? _concluded(String text, CollectConclusion form) {
  final matched = _lookalikes(text);
  for (final (kind, forms, pattern) in _rules) {
    if (!forms.contains(form)) continue;
    final match = pattern.firstMatch(matched);
    if (match == null) continue;
    return text.substring(0, match.start) +
        (form == CollectConclusion.full ? kind.full : kind.short);
  }
  return null;
}

const _boundaries = {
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

String formatOfficeCollectConclusion(String source, CollectConclusion form) {
  if (!RegExp('Праз|Які').hasMatch(_lookalikes(source))) return source;
  if (!source.contains('<')) {
    return source
        .split('\n')
        .map((line) => _concluded(line, form) ?? line)
        .join('\n');
  }
  final root = parseFragment(source);
  final run = <dom.Text>[];
  var changed = false;
  // A formula split by inline markup is left as stored.
  void flush() {
    final last = run.reversed.where((n) => n.data.trim().isNotEmpty);
    final node = last.isEmpty ? null : last.first;
    run.clear();
    if (node == null) return;
    final next = _concluded(node.data, form);
    if (next == null) return;
    node.data = next;
    changed = true;
  }

  void visit(dom.Node node) {
    if (node is dom.Text) {
      run.add(node);
      return;
    }
    final boundary =
        node is dom.Element && _boundaries.contains(node.localName);
    if (boundary) flush();
    for (final child in node.nodes) {
      visit(child);
    }
    if (boundary) flush();
  }

  visit(root);
  flush();
  return changed ? root.outerHtml : source;
}

/// The long conclusion (Office of Readings, Lauds, Vespers).
String expandOfficeCollectConclusion(String source) =>
    formatOfficeCollectConclusion(source, CollectConclusion.full);
