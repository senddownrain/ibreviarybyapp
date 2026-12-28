"""Read-only, offline audit of the Bible assets before the 02C transition."""
import argparse
import collections
import gzip
import hashlib
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
CANON = """gn:50 ex:40 lv:27 nm:36 dt:34 js:24 jdg:21 rt:4 1sm:31 2sm:24
1kgs:22 2kgs:25 1ch:29 2ch:36 ezr:10 ne:13 tob:14 jdt:16 et:10 1mac:16
2mac:15 job:42 ps:150 prv:31 ec:12 so:8 wis:19 sir:51 is:66 jr:52 lm:5
bar:6 ez:48 dn:14 ho:14 jl:3 am:9 ob:1 jon:4 mi:7 na:3 hk:3 zp:3 hg:2
zc:14 ml:4 mt:28 mk:16 lk:24 jn:21 acts:28 rom:16 1co:16 2co:13 gal:6
eph:6 php:4 col:4 1th:5 2th:3 1ti:6 2ti:4 tit:3 phm:1 heb:13 jas:5
1pe:5 2pe:3 1jn:5 2jn:1 3jn:1 jud:1 rev:22"""
BOOKS = {k: int(n) for k, n in (s.split(':') for s in CANON.split())}
RU = dict(zip('jdg jon jn acts rom gal php col 1th 2th 1ti 2ti tit heb jas 1jn 2jn 3jn jud rev'.split(),
              'jud jn jo act rm gl ph cl 1ts 2ts 1tm 2tm tt hb jm 1jo 2jo 3jo jd re'.split(), strict=True))
GAPS = {
    'mt:17': [21], 'mt:18': [11], 'mt:23': [14], 'mk:7': [16],
    'mk:9': [44, 46], 'mk:11': [26], 'mk:15': [28], 'lk:17': [36],
    'lk:23': [17], 'jn:5': [4], 'acts:8': [37], 'acts:15': [34],
    'acts:24': [7], 'acts:28': [29], 'rom:16': [24],
}
BASE = {
    'bel': '881fa3099031322b0083113446959c5b10680ef856bb7d481c7015c87ffa0b4b',
    'ru': '2d22792001d78b06a6c5794e035def93faae940b8447be96d8c4e2c05ed8f956',
}
INDEX = 'a78e56f9baf1f819775ad350821879b582111ecf45c84adcf7ccbed3b4b8af00'
# Evidence describes the baseline only. Never apply this as a user anchor map.
PS119 = [1, 9, 17, 25, 33, 41, 49, 57, 65, 75, 81, 89, 97, 105, 113,
         121, 129, 137, 145, 153, 161, 169]


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def canonical(obj):
    return json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode()


def inspect_chapter(ch, key, numbered, expected_gaps, errors, signals):
    nums, empty, lengths = [], [], []
    previous = None
    if not isinstance(ch, list) or not ch:
        raise ValueError(f'{key}: expected a non-empty chapter')
    for pos, entry in enumerate(ch, 1):
        if numbered or isinstance(entry, dict):
            if not isinstance(entry, dict):
                raise ValueError(f'{key} position {pos}: missing explicit number')
            n, text = entry.get('num'), entry.get('text')
        else:
            n, text = pos, entry
        if type(n) is not int or n < 1 or n > 10000 or not isinstance(text, str):
            raise ValueError(f'{key} position {pos}: invalid verse')
        ref = f'{key}:{n}'
        if nums and n <= nums[-1]:
            errors.append(f'{ref}: duplicate or out of order')
        nums.append(n)
        letters = ''.join(c for c in text.lower() if c.isalpha())
        lengths.append(len(letters))
        if not text.strip():
            empty.append(n)
            errors.append(f'{ref}: empty')
        elif not letters or re.search(r'[\x00-\x08\x0b\x0c\x0e-\x1f\ufffd]', text):
            errors.append(f'{ref}: invalid content')
        if len(letters) > 20 and letters == previous:
            signals.append(f'{ref}: repeats previous text')
        previous = letters
        if re.search(r'<[a-zA-Z/][^>]*>', text):
            signals.append(f'{ref}: XML')
        label = re.match(r'\s*\((\d+)\)', text)
        if label and int(label[1]) != n:
            signals.append(f'{ref}: printed ({label[1]})')
    gaps = sorted(set(range(1, max(nums) + 1)) - set(nums))
    if gaps != expected_gaps:
        errors.append(f'{key}: gaps {gaps}, expected {expected_gaps}')
    return {'numbers': nums, 'empty': empty}, lengths, gaps


def scan(books, language, errors, signals):
    ids = list(BOOKS) if language == 'bel' else [RU.get(k, k) for k in BOOKS]
    if [b['id'] for b in books] != ids or len(set(ids)) != 73:
        raise ValueError(f'{language}: invalid book IDs or order')
    inventory, index, sizes, gaps = [], {}, {}, {}
    for i, (book, (bid, count)) in enumerate(zip(books, BOOKS.items(), strict=True), 1):
        k, chapters = book['id'], book['chapters']
        if book['order'] != i or not book['name'].strip():
            errors.append(f'{language}:{k}: metadata')
        if len(chapters) != count + int(language == 'ru' and k == 'ps'):
            errors.append(f'{language}:{k}: chapter count')
        index[k], sizes[bid], seen = [], [], set()
        for n, ch in enumerate(chapters, 1):
            ref = f'{k}:{n}'
            key = f'{language}:{ref}'
            data, lengths, missing = inspect_chapter(
                ch, key, language == 'bel' and i > 46,
                GAPS.get(ref, []) if language == 'bel' else [], errors, signals)
            if missing:
                gaps[ref] = missing
            index[k].append(data)
            sizes[bid].append(lengths)
            h = sha(canonical(ch))
            if h in seen:
                errors.append(f'{key}: duplicate chapter')
            seen.add(h)
        inventory.append(dict(id=k, chapters=len(chapters),
                              positions=sum(map(len, chapters)),
                              empty=sum(len(x['empty']) for x in index[k]),
                              sha256=sha(canonical(chapters))))
    return inventory, index, sizes, gaps


def ru_parts(bid, n):
    # Numbering of psalms in the two editions, never infer a verse substitution.
    if bid != 'ps' or n <= 8 or n >= 148:
        return [(n, 0, None)]
    split = {9: [(9, 0, 21)], 10: [(9, 21, None)],
             114: [(113, 0, 8)], 115: [(113, 8, None)],
             116: [(114, 0, None), (115, 0, None)],
             147: [(146, 0, None), (147, 0, None)]}
    return split.get(n, [(n - 1, 0, None)])


def outliers(bel, ru):
    result = []
    for bid, chapters in bel.items():
        for n, left in enumerate(chapters, 1):
            right = [v for j, a, b in ru_parts(bid, n) for v in ru[bid][j-1][a:b]]
            ratio = sum(left) / max(1, sum(right))
            if abs(len(left) - len(right)) >= 6 or not 0.78 <= ratio <= 1.30:
                result.append(dict(bel=f'{bid}:{n}', counts=[len(left), len(right)],
                                   letterRatio=round(ratio, 3)))
    return result


def compare_web(folder, language, raw, books, errors):
    f = 'bel_mixed' if language == 'bel' else 'ru'
    if raw != (folder / f'bible_seed_{f}.json.gz').read_bytes():
        errors.append(f'{language}: Web seed differs')
    if language == 'bel':
        def load(label):
            with gzip.open(folder / f'bible_seed_bel_{label}.json.gz') as stream:
                return json.load(stream)['books']
        src = load('charniauski')[:46] + load('nt')
    else:
        src = json.loads((folder / 'bible_seed_ru.json').read_bytes())['books']
    for actual, ref in zip(books, src, strict=True):
        if actual['id'] != ref['id']:
            errors.append(f"{language}:{actual['id']}: reference ID")
        for n, (ch, other) in enumerate(zip(actual['chapters'], ref['chapters'], strict=True), 1):
            if ch != other:
                errors.append(f"{language}:{actual['id']}:{n}: source differs")


def audit(folder, web):
    errors, signals, index, metrics, editions = [], [], {}, {}, {}
    for lang in BASE:
        raw = (folder / f'bible_seed_{lang}.json.gz').read_bytes()
        books = json.loads(gzip.decompress(raw))['books']
        if sha(raw) != BASE[lang]:
            errors.append(f'{lang}: different baseline')
        if web:
            compare_web(web, lang, raw, books, errors)
        rows, ix, metrics[lang], gaps = scan(books, lang, errors, signals)
        index[lang] = dict(seedSha256=sha(raw), books=ix)
        totals = {k: sum(row[k] for row in rows) for k in ['chapters', 'positions', 'empty']}
        editions[lang] = dict(books=len(rows), **totals, seedSha256=sha(raw),
                              gaps=gaps, inventory=rows)
    corpus = sha(canonical(index))
    if corpus != INDEX:
        errors.append('unreviewed corpus index')
    else:
        errors.extend(['bel:ps:119: missing 22 texts', 'bel:dn:3: missing section 24-90'])
    return dict(corpusSha256=corpus, comparedWeb=bool(web), editions=editions,
                baselineEvidence={'bel:ps:119': PS119, 'bel:dn:3': [24, 90]} if corpus == INDEX else {},
                blockers=errors, signals=signals,
                reviewOnly=outliers(metrics['bel'], metrics['ru']))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--assets', type=Path, default=ROOT / 'assets')
    parser.add_argument('--web', type=Path, help='local scripts/bible directory')
    args = parser.parse_args()
    try:
        report = audit(args.assets, args.web)
    except (OSError, EOFError, IndexError, KeyError, TypeError, ValueError) as exc:
        sys.exit(f'Incomplete audit: {exc}')
    print(json.dumps(report, indent=2))
    sys.exit(2 if report['blockers'] else 0)
