import os
from pathlib import Path
import unittest

import audit

BASELINE = Path(os.environ.get('BIBLE_BASELINE', audit.ROOT / 'assets'))


class TestBibleAudit(unittest.TestCase):
    def check_chapter(self, ch, gaps=None, numbered=True):
        errors, signals = [], []
        audit.inspect_chapter(ch, 'bel:mk:9', numbered, gaps or [], errors, signals)
        return errors, signals

    def test_baseline(self):
        report = audit.audit(BASELINE, None)
        self.assertEqual(report['corpusSha256'], audit.INDEX)
        self.assertEqual(report['editions']['bel']['gaps'], audit.GAPS)
        self.assertEqual(report['editions']['ru']['gaps'], {})
        self.assertEqual(sum(map(len, audit.GAPS.values())), 16)
        self.assertEqual(report['blockers'], ['ru:ps:114:9: empty',
                                              'bel:ps:119: missing 22 texts',
                                              'bel:dn:3: missing section 24-90'])
        self.assertEqual(len(report['signals']), 13)

    def test_leave_publisher_gaps_untouched(self):
        entries = [{'num': n, 'text': f'Test {n}'} for n in range(1, 49)]
        kept = [v for v in entries if v['num'] not in (44, 46)]
        self.assertEqual(self.check_chapter(kept, [44, 46]), ([], []))
        self.assertTrue(self.check_chapter(entries, [44, 46])[0])
        self.assertTrue(self.check_chapter(kept[1:], [44, 46])[0])

    def test_disordered_duplicate_blank_and_wrong_representation(self):
        for nums in ([1, 1], [2, 1], [1, 3]):
            self.assertTrue(self.check_chapter([dict(num=x, text='Test') for x in nums])[0])
        for bad in ([], ['Test'], [dict(num=True, text='Test')]):
            with self.assertRaises(ValueError):
                self.check_chapter(bad)
        self.assertTrue(self.check_chapter([' ', '\ufffd'], numbered=False)[0])

    def test_wrong_book_inventory(self):
        with self.assertRaises(ValueError):
            audit.scan([{'id': 'gn'}] * 73, 'bel', [], [])

    def test_psalm_parts_partition_ru_once(self):
        visited = []
        for n in range(1, 151):
            for j, a, b in audit.ru_parts('ps', n):
                length = {9: 39, 113: 26}.get(j, 1)
                visited.extend((j, k) for k in range(length)[a:b])
        expected = [(j, k) for j in range(1, 151)
                    for k in range({9: 39, 113: 26}.get(j, 1))]
        self.assertEqual(visited, expected)

    def test_markup_and_printed_number(self):
        errors, signals = self.check_chapter(['(91) Test', '<note>Test</note>'], numbered=False)
        self.assertFalse(errors)
        self.assertEqual(len(signals), 2)


if __name__ == '__main__':
    unittest.main()
