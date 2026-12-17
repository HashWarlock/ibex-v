"""Run with python3 -B -m unittest bench.test_compare from the project root."""
import csv
import json
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory
import unittest

if __package__:
    from . import compare
else:
    import compare

FIXTURE = Path(__file__).parent / 'results-0.4.0'


class ComparisonTests(unittest.TestCase):
    def setUp(self):
        scratch = TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.path = Path(scratch.name)
        for name in ('samples.csv', 'summary.csv', 'sessions.json', 'environment.json'):
            shutil.copyfile(FIXTURE / name, self.path / name)

    def rewrite_csv(self, filename, change):
        file = self.path / filename
        rows = list(compare.read_csv(file))
        change(rows)
        with file.open('w', newline='') as stream:
            writer = csv.DictWriter(stream, fieldnames=rows[0].keys())
            writer.writeheader()
            writer.writerows(rows)

    def test_checked_release_and_round_alignment(self):
        # Reorder the files independently. Only sample IDs determine the pairs.
        self.rewrite_csv('samples.csv', lambda rows: rows.sort(
            key=lambda r: int(r['sample']) * (-1 if r['mode'].startswith('expo.') else 1)))
        result = compare.compare(self.path)
        self.assertEqual(len(result['cli']), 55)
        totals = {row['mode']: row for row in result['by_mode']}
        self.assertEqual(totals['v.source']['paired']['wall'], dict(wins=173, ties=0, losses=27))
        self.assertEqual(totals['v.vib']['workload_outcomes']['p95_ms']['losses'], 5)
        self.assertEqual(totals['expo.ibc']['workload_outcomes']['median_peak_mib']['ties'], 1)
        for mode in totals.values():
            self.assertEqual(sum(item['rounds'] for item in mode['wall_round_distribution']), 40)
        rows = {(row['work'], row['mode']): row for row in result['cli']}
        source = rows['json', 'v.source']
        self.assertEqual(source['reference'], 'expo.pipeline')
        self.assertEqual(rows['json', 'v.vib']['reference'], 'expo.direct')
        self.assertEqual(source['paired']['wall'], dict(wins=20, ties=0, losses=20))
        self.assertAlmostEqual(source['delta_pct']['median_ms'], -0.9952538492)
        self.assertEqual(source['median_cpu_ms'], 4.287)
        self.assertEqual(source['median_peak_mib'], 5.63671875)
        embedded = {row['mode']: row for row in result['embedded']}
        self.assertAlmostEqual(embedded['v.no-memo']['median_ns'], 2563.295)
        self.assertNotIn('paired', embedded['v'])
        workers = {row['mode']: row for row in result['workers']}
        self.assertEqual(workers['vCli']['medianNs'], 21562)
        self.assertEqual(workers['vCli']['samples'], 4000)
        self.assertEqual(workers['vCli']['paired'], dict(wins=39, ties=0, losses=1))
        self.assertEqual(workers['vHit']['reference'], 'expoHit')
        self.assertIn('v.no-memo', compare.markdown(result))
        self.assertEqual(json.loads(json.dumps(result, allow_nan=False)), result)

    def test_worker_rounds_are_independent(self):
        # Duplicating all CLI and embedded rounds preserves the percentiles
        # here because 40 and 80 both have integer nearest-rank p95 positions.
        def duplicate(rows):
            rows.extend([dict(row, sample=int(row['sample']) + 40) for row in rows])

        self.rewrite_csv('samples.csv', duplicate)
        self.rewrite_csv('summary.csv', lambda rows: [row.update(n=80) for row in rows])
        env_path = self.path / 'environment.json'
        env = json.loads(env_path.read_text())
        env['rounds'] = 80
        env_path.write_text(json.dumps(env))
        result = compare.compare(self.path)
        self.assertEqual(result['by_mode'][0]['paired']['wall']['wins'], 346)
        self.assertEqual(result['worker_environment']['rounds'], 40)
        self.assertIn('400 embedded batches', compare.markdown(result))

    def test_percentile_and_strict_ties(self):
        self.assertEqual(compare.p95(range(40, 0, -1)), 38)
        self.assertEqual(compare.p95([9, 8]), 9)
        self.assertEqual(compare.paired([1, 2, 3], [2, 2, 2]), dict(wins=1, ties=1, losses=1))
        with self.assertRaises(ValueError):
            compare.paired([1, 2], [1])

    def test_missing_pair_or_duplicate_round_fails(self):
        self.rewrite_csv('samples.csv', lambda rows: rows.append(rows[0]))
        with self.assertRaisesRegex(ValueError, 'duplicate round'):
            compare.compare(self.path)
        self.rewrite_csv('samples.csv', lambda rows: rows.__delitem__(slice(-2, None)))
        with self.assertRaisesRegex(ValueError, 'Missing rounds'):
            compare.compare(self.path)

    def test_stale_summary_fails(self):
        self.rewrite_csv('summary.csv', lambda rows: rows[0].update(p95_ms='0'))
        with self.assertRaisesRegex(ValueError, 'p95_ms mismatch'):
            compare.compare(self.path)

    def test_mixed_or_incomplete_worker_data_fails(self):
        file = self.path / 'sessions.json'
        original = file.read_text()
        for expected, edit in [
            ('binary hash', lambda data: data['sha256'].update({'bin/ibex-v': 'other'})),
            ('checksum', lambda data: data['measurements']['vCli']['checksums'].pop()),
            ('sample count', lambda data: data['measurements']['vMcp']['elapsedNs'][1].pop()),
            ('medianNs', lambda data: data['summary']['vHit'].update(medianNs=0)),
        ]:
            data = json.loads(original)
            edit(data)
            file.write_text(json.dumps(data))
            with self.subTest(problem=expected), self.assertRaisesRegex(ValueError, expected):
                compare.compare(self.path)


if __name__ == '__main__':
    unittest.main()
