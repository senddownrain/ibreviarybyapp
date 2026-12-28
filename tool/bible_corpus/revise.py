"""Build the revised Bible assets from the baseline and an approved supplement.

Offline. The supplement is a private JSON file prepared by the editor:
{"source": {"edition": "...", "reference": "...", "approvedBy": "..."},
 "bel:ps:119": {"1": "...", ...}, "bel:dn:3": {"24": "...", ...}}
Only the missing verses are accepted. Every old verse keeps its words and the
number that personal saves use for it.
"""
import argparse
import gzip
import json
from pathlib import Path
import re
import sys

import audit

ADDED = {'bel:ps:119': audit.PS119, 'bel:dn:3': list(range(24, 91))}
NEW_ID = 1000  # Above every verse number of the old text.
RU_SPLIT = ' Буду ходить '  # Synodal Ps 114:9 starts here, the words are kept.


def compact(value):
    return json.dumps(value, ensure_ascii=False, separators=(',', ':'))


def check_supplement(data):
    if not isinstance(data, dict) or set(data) != {'source', *ADDED}:
        raise ValueError('supplement: expected source and two chapters only')
    source = data['source']
    if not isinstance(source, dict) or any(
            not isinstance(source.get(k), str) or not source[k].strip()
            for k in ('edition', 'reference', 'approvedBy')):
        raise ValueError('supplement: edition, reference and approvedBy are required')
    for key, numbers in ADDED.items():
        rows = data[key]
        if not isinstance(rows, dict) or sorted(rows) != sorted(map(str, numbers)):
            raise ValueError(f'{key}: supplement must contain exactly the missing verses')
        for number, text in rows.items():
            if (not isinstance(text, str) or text != ' '.join(text.split())
                    or not any(c.isalpha() for c in text)
                    or re.search(r'[<>\x00-\x1f\ufffd]|^\(?\d', text)):
                raise ValueError(f'{key}:{number}: invalid text')


def restore(chapter, rows):
    """Insert the supplement between the old verses, which stay in order.

    Every row gets its printed number. An old verse keeps the number that saves
    already use as `id`; a new verse gets an id no save can have.
    """
    old = iter(enumerate(chapter, 1))
    result = []
    for number in range(1, len(chapter) + len(rows) + 1):
        if str(number) in rows:
            row = dict(num=number, id=NEW_ID + number, text=rows[str(number)])
        else:
            saved, text = next(old)
            # The edition's own second number, e.g. «(91)», is now the real one.
            text = text.removeprefix(f'({number}) ')
            row = dict(num=number, id=saved, text=text)
        if row['id'] == number:
            del row['id']
        result.append(row)
    return result


def split_russian(chapter):
    if len(chapter) != 9 or chapter[8] or chapter[7].count(RU_SPLIT) != 1:
        raise ValueError('ru:ps:114: unexpected baseline')
    head, tail = chapter[7].split(RU_SPLIT)
    return [*chapter[:7], head, RU_SPLIT.strip() + ' ' + tail]


def revise(folder, supplement):
    check_supplement(supplement)
    seeds, changes = {}, {}
    for lang in audit.BASE:
        raw = (folder / f'bible_seed_{lang}.json.gz').read_bytes()
        if audit.sha(raw) != audit.BASE[lang]:
            raise ValueError(f'{lang}: the baseline has changed')
        seeds[lang] = json.loads(gzip.decompress(raw))
    for key in [*ADDED, 'ru:ps:114']:
        lang, book, number = key.split(':')
        chapters = next(b for b in seeds[lang]['books'] if b['id'] == book)['chapters']
        old = chapters[int(number) - 1]
        new = restore(old, supplement[key]) if key in ADDED else split_russian(old)
        chapters[int(number) - 1] = new
        changes[key] = (old, new)
    packed, index, errors, signals = {}, {}, [], []
    for lang, seed in seeds.items():
        packed[lang] = gzip.compress(compact(seed).encode(), 9, mtime=0)
        _, books, _, _ = audit.scan(seed['books'], lang, errors, signals)
        index[lang] = dict(seedSha256=audit.sha(packed[lang]), books=books)
    if errors:
        raise ValueError('; '.join(errors))
    corpus = audit.sha(audit.canonical(index))
    report = dict(
        baselineCorpusSha256=audit.INDEX, corpusSha256=corpus,
        seedSha256={k: v['seedSha256'] for k, v in index.items()},
        supplementSha256=audit.sha(audit.canonical(supplement)),
        source=supplement['source'], signals=signals,
        # All other chapters are byte-identical and keep their verse numbers.
        chapters={k: dict(oldVerses=len(old), newVerses=len(new))
                  for k, (old, new) in changes.items()})
    return packed, report


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('supplement', type=Path)
    parser.add_argument('output', type=Path, help='new directory outside assets/')
    parser.add_argument('--assets', type=Path, default=audit.ROOT / 'assets')
    args = parser.parse_args()
    try:
        packed, report = revise(args.assets, json.loads(args.supplement.read_bytes()))
        args.output.mkdir(parents=True)
    except (OSError, StopIteration, ValueError) as exc:
        sys.exit(f'Not built: {exc}')
    for lang, raw in packed.items():
        (args.output / f'bible_seed_{lang}.json.gz').write_bytes(raw)
    text = json.dumps(report, indent=2, ensure_ascii=False)
    (args.output / 'report.json').write_text(text + '\n', encoding='utf-8')
    print(text)
