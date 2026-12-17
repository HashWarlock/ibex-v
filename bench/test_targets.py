"""The strict gate must reject occasional losses even with a median lead."""
import unittest
from .targets import score


class StrictTargetTests(unittest.TestCase):
    def test_equal_is_enough(self):
        item = score({('v.vib','quote','wall'): [[12, 18, 8], [12, 18, 8]]})
        self.assertTrue(item['strict'])
        self.assertEqual(item['paired'][0]['losses'], 0)
        self.assertEqual(item['met'], item['total'])

    def test_reject_a_single_outrun(self):
        # Exactly equal distributions, but the second native launch lost.
        item = score({('v.vib','quote','wall'): [[2, 3, 1], [3, 2, 1]]})
        self.assertFalse(item['strict'])
        self.assertEqual(item['paired'][0]['losses'], 1)
        self.assertEqual(item['met'], item['total'])
        self.assertEqual(item['distribution_met'], item['distribution_total'])

    def test_reject_missing_samples(self):
        with self.assertRaises(ValueError):
            score({('v.source','json','wall'): [[1, 2], [4]]})

    def test_do_not_hide_p95_and_other_resource_losses(self):
        item = score({('v.vib','batch','wall'): [[1]*18+[6]*2, [4]*20],
                      ('v.vib','batch','rss'): [[20]*20, [15]*20],
                      ('v.vib','batch','cpu'): [[3]*20, [3]*20]})
        self.assertFalse(item['strict'])
        self.assertEqual(item['met'], 2)
        self.assertEqual(item['total'], 4)
        self.assertEqual([m['metric'] for m in item['metrics']
                          if not m['met'] and m['metric'] in ('median','p95')], ['p95','median'])

    def test_report_tail_index_and_ties_even_for_independent_hosts(self):
        item = score({('varying','first','wall'): [[1, 4, 6], [1, 2, 3]]})
        pair = item['paired'][0]
        self.assertEqual((pair['losses'], pair['ties']), (2, 1))
        self.assertEqual((pair['worst_delta'], pair['worst_index']), (3, 2))
        with self.assertRaises(ValueError):
            score({('embedded','v','wall'): [[5, 7], [2]]})
