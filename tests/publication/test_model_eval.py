import contextlib
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from publication import model_eval as e


class ModelEvalTests(unittest.TestCase):
    def setUp(self):
        checkout = tempfile.TemporaryDirectory()
        self.addCleanup(checkout.cleanup)
        self.out = Path(checkout.name) / 'eval'
        self.enterContext(patch.dict(os.environ, {
            'OPENAI_API_KEY': 'mock-key', 'MOON_LEDGER_REMOTE': 'true',
        }))
        self.request = self.enterContext(patch('publication.pipeline.urllib.request.urlopen'))

    def read(self, name):
        return json.loads((self.out / name).read_text())

    def run_paid(self, cap='0.10'):
        with contextlib.redirect_stdout(io.StringIO()):
            return e.main(['--spend-usd', cap, '--out', str(self.out)])

    @staticmethod
    def response(output, status='completed'):
        return io.StringIO(json.dumps({
            'status': status, 'model': 'provider-snapshot',
            'usage': {'input_tokens': 100, 'output_tokens': 20},
            'output': [{'content': [{'type': 'output_text', 'text': json.dumps(output)}]}],
        }))

    def test_default_plan_never_calls_provider(self):
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed):
            self.assertEqual(e.main([]), 0)
        self.assertEqual(json.loads(printed.getvalue())['max_spend_usd'], '0')
        self.request.assert_not_called()

    def test_blind_comparison_and_call_telemetry(self):
        draft = {'title': 'Moon', 'paragraphs': [{'text': 'Example', 'sources': []}],
                 'model': 'must stay hidden'}
        grade = {'scores': {label: dict.fromkeys(e.DIMENSIONS, 4) for label in 'AB'},
                 'winner': 'tie', 'reason': 'The drafts explain the same idea.'}
        self.request.side_effect = [self.response(draft), self.response(draft), self.response(grade)]
        self.assertEqual(self.run_paid(), 0)
        self.assertEqual(self.request.call_count, 3)
        bodies = [json.loads(call.args[0].data) for call in self.request.call_args_list]
        self.assertEqual(bodies[0]['input'], bodies[1]['input'])
        self.assertFalse(any(body['store'] for body in bodies))
        self.assertNotIn('must stay hidden', bodies[-1]['input'])
        self.assertNotIn('gpt-6', bodies[-1]['input'])
        self.assertEqual(self.read('judge-score.json'), grade)
        self.assertIsNone(self.read('blind-review.json')['human_calibration']['winner'])
        self.assertEqual(set(self.read('model-key.json').values()), {'gpt-6-luna', 'gpt-6.1-sol'})
        calls = self.read('run.json')['calls']
        self.assertEqual([call['task'] for call in calls], ['eval_writer', 'eval_writer', 'eval_judge'])
        for call in calls:
            self.assertEqual(call['outcome'], 'completed')
            self.assertEqual(call['response_model'], 'provider-snapshot')
            self.assertEqual(call['usage']['output_tokens'], 20)
            self.assertGreaterEqual(call['latency_ms'], 0)
            self.assertGreater(e.money(call['estimated_cost_usd']), 0)

    def test_budget_refuses_before_api_and_output_directory_cannot_be_reused(self):
        self.assertEqual(self.run_paid('0.000001'), 1)
        self.request.assert_not_called()
        self.assertEqual(self.read('ledger.json')['entries'], [])
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            self.run_paid()
        self.request.assert_not_called()

    def test_request_failure_preserves_reservation_without_retry_or_secret(self):
        self.request.side_effect = TimeoutError('mock-key')
        self.assertEqual(self.run_paid(), 1)
        self.request.assert_called_once()
        report = self.read('run.json')
        self.assertEqual(report['calls'][0]['outcome'], 'request_error')
        self.assertNotIn('mock-key', json.dumps(report))
        self.assertEqual(self.read('ledger.json')['entries'][0]['state'], 'reserved')

    def test_judge_schema_rejects_booleans_as_scores(self):
        grade = {'scores': {label: dict.fromkeys(e.DIMENSIONS, True) for label in 'AB'},
                 'winner': 'tie', 'reason': 'Both.'}
        with self.assertRaises(ValueError):
            e.validate_grade(grade)
