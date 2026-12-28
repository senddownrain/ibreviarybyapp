import copy
import gzip
import json
import os
from pathlib import Path
import unittest

import audit
import revise

ASSETS = Path(os.environ.get('BIBLE_BASELINE', audit.ROOT / 'assets'))  # The seeds before the correction.


def fixture():
    data = {'source': dict(edition='Fixture', reference='none', approvedBy='test')}
    for key, numbers in revise.ADDED.items():
        data[key] = {str(n): f'fixture {n}' for n in numbers}
    return data


def books(raw):
    return {b['id']: b['chapters'] for b in json.loads(gzip.decompress(raw))['books']}


class TestRevise(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.packed, cls.report = revise.revise(ASSETS, fixture())
        cls.old = {k: books((ASSETS / f'bible_seed_{k}.json.gz').read_bytes())
                   for k in audit.BASE}
        cls.new = {k: books(raw) for k, raw in cls.packed.items()}

    def test_only_three_chapters_change_and_old_verses_stay_verbatim(self):
        changed = [f'{lang}:{book}:{n}' for lang in audit.BASE
                   for book, chapters in self.old[lang].items()
                   for n, ch in enumerate(chapters, 1)
                   if ch != self.new[lang][book][n - 1]]
        self.assertEqual(sorted(changed), sorted(self.report['chapters']))
        for key, numbers in revise.ADDED.items():
            _, book, n = key.split(':')
            old, new = (s['bel'][book][int(n) - 1] for s in (self.old, self.new))
            self.assertEqual([v['num'] for v in new], list(range(1, len(new) + 1)))
            by_id = {v.get('id', v['num']): v for v in new}
            self.assertEqual(len(by_id), len(new))
            for i, text in enumerate(old, 1):
                row = by_id[i]
                self.assertEqual(
                    row['text'], text.removeprefix(f"({row['num']}) "))
            self.assertEqual(
                [v['num'] for v in new if v.get('id', 0) > revise.NEW_ID], numbers)
        psalm = self.new['bel']['ps'][118]
        self.assertEqual([psalm[i].get('id') for i in (72, 73, 75)], [64, 65, 66])
        self.assertEqual(self.new['bel']['dn'][2][90]['id'], 24)

    def test_russian_split_adds_and_loses_no_words(self):
        old, new = (s['ru']['ps'][113] for s in (self.old, self.new))
        self.assertEqual(old[:7], new[:7])
        self.assertEqual(' '.join(new[7:]), old[7])
        self.assertTrue(all(new))

    def test_result_is_reproducible_and_new(self):
        again, report = revise.revise(ASSETS, fixture())
        self.assertEqual(again, self.packed)
        self.assertEqual(report, self.report)
        self.assertNotEqual(report['corpusSha256'], audit.INDEX)

    def test_unapproved_or_wrong_supplement_is_refused(self):
        def broken(change):
            data = copy.deepcopy(fixture())
            change(data)
            return data
        for change in (
                lambda d: d['source'].pop('approvedBy'),
                lambda d: d['bel:ps:119'].pop('75'),
                lambda d: d['bel:ps:119'].update({'74': 'extra'}),
                lambda d: d.update({'bel:ps:140': {'14': 'extra'}}),
                lambda d: d['bel:dn:3'].update({'24': ' '}),
                lambda d: d['bel:dn:3'].update({'24': '<sup>24</sup> x'}),
                lambda d: d['bel:dn:3'].update({'24': '24 x'})):
            with self.assertRaises(ValueError):
                revise.revise(ASSETS, broken(change))


if __name__ == '__main__':
    unittest.main()
