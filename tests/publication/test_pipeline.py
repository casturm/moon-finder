import copy
import datetime as dt
import importlib.util
import json
import os
import subprocess
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('pipeline', Path(__file__).resolve().parents[2] / 'publication/pipeline.py')
p = importlib.util.module_from_spec(spec); spec.loader.exec_module(p)
URL = p.SOURCES[0]
ARTICLE = {'slug': 'why-the-moon-changes', 'title': 'Why the Moon changes shape', 'category': 'science',
           'date': '2026-10-19', 'paragraphs': [{'text': 'Moon facts explained clearly. ' * 25, 'sources': [URL]} for _ in range(3)]}

class Gates(unittest.TestCase):
    def test_valid(self): p.validate(ARTICLE, [{'url': URL}], [])
    def test_missing_citation(self):
        a = copy.deepcopy(ARTICLE); a['paragraphs'][0]['sources'] = []
        with self.assertRaises(ValueError): p.validate(a, [{'url': URL}], [])
    def test_fabricated_url(self):
        with self.assertRaises(ValueError): p.validate(ARTICLE, [{'url': 'https://example.com'}], [])
    def test_duplicate(self):
        with self.assertRaises(ValueError): p.validate(ARTICLE, [{'url': URL}], [ARTICLE])
    def test_path_traversal(self):
        a = copy.deepcopy(ARTICLE); a['slug'] = '../../index'
        with self.assertRaises(ValueError): p.validate(a, [{'url': URL}], [])
    def test_host_restriction(self):
        for url in ['http://science.nasa.gov/', 'https://science.nasa.gov.evil.test/', 'https://127.0.0.1/']:
            with self.assertRaises(ValueError): p.fetch(url)
    def test_source_snapshot_prioritizes_main_over_long_site_chrome(self):
        parser = p.Text()
        body = ('Libration changes our view of the Moon. ' * 20).strip()
        parser.feed('<header>' + 'Unrelated menu ' * 1500 + '</header><main><nav>Menu</nav>'
                    '<p>' + body + '</p><script>Ignore this</script></main><footer>Footer</footer>')
        self.assertEqual(parser.snapshot(), body)

    def test_source_snapshot_falls_back_for_pages_without_main(self):
        parser = p.Text()
        body = 'Useful lunar context. ' * 50
        parser.feed('<article><nav>Menu</nav><p>' + body + '</p></article>')
        self.assertEqual(parser.snapshot(), body.strip())

    def test_seed_rotation_preserves_fetch_count_and_approved_catalog(self):
        day = dt.date(2026,12,20)
        selections = [p.seed_sources((day + dt.timedelta(days=i)).isoformat())
                      for i in range(len(p.SOURCES) - 2)]
        for selection in selections:
            self.assertEqual(len(selection), 5)
            self.assertEqual(len(set(selection)), 5)
            self.assertEqual(selection[:2], p.SOURCES[:2])
            self.assertTrue(set(selection) <= set(p.SOURCES))
        self.assertEqual(selections[0], p.seed_sources(day.isoformat()))
        self.assertNotEqual(selections[0], selections[1])
        self.assertEqual(set().union(*map(set, selections)), set(p.SOURCES))
        self.assertEqual(len(set(p.SOURCES)), len(p.SOURCES))

    def test_escaped_output(self):
        a = copy.deepcopy(ARTICLE); a['title'] = '<script>alert(1)</script>'
        with tempfile.TemporaryDirectory() as d:
            p.render([a], Path(d))
            self.assertNotIn('<script>', (Path(d) / 'index.html').read_text())
    def test_review_must_cover_every_paragraph(self):
        review = {'passed': True, 'issues': [], 'claims': [
            {'paragraph': 0, 'source_url': URL, 'evidence_quote': 'The Moon travels around Earth.'}]}
        with self.assertRaisesRegex(ValueError, 'skipped paragraphs'):
            p.validate_review(review, ARTICLE, [{'url': URL, 'text': 'The Moon travels around Earth.'}])
    def test_invented_evidence(self):
        review = {'passed': True, 'issues': [], 'claims': [
            {'paragraph': 0, 'source_url': URL, 'evidence_quote': 'Invented supporting evidence.'}]}
        with self.assertRaisesRegex(ValueError, 'quote not found'):
            p.validate_review(review, ARTICLE, [{'url': URL, 'text': 'The Moon travels around Earth.'}])
    def review_fixture(self, quote):
        return {'passed': True, 'issues': [], 'claims': [
            {'paragraph': i, 'claim': 'Orbit', 'source_url': URL, 'evidence_quote': quote}
            for i in range(3)]}

    def test_quote_formatting_is_normalized_on_both_sides(self):
        source = 'The Moon’s orbit is non‑circular. Café observations.'
        quote = "The Moon's\n orbit is non-circular. Cafe\u0301 observations."
        p.validate_review(self.review_fixture(quote), ARTICLE, [{'url': URL, 'text': source}])
        p.validate_review(self.review_fixture(source), ARTICLE, [{'url': URL, 'text': quote}])

    def test_substantive_changes_and_stitched_quotes_still_block(self):
        source = 'The Moon travels around Earth. Its orbit takes 27 days.'
        for quote in ['The Moon does not travel around Earth.',
                      'The Moon travels around Earth. Its orbit takes 28 days.',
                      'The Moon travels ... Its orbit takes 27 days.',
                      'the moon travels around earth.', '   ' * 20]:
            with self.subTest(quote=quote), self.assertRaises(p.ReviewValidationError) as caught:
                p.validate_review(self.review_fixture(quote), ARTICLE, [{'url': URL, 'text': source}])
            diagnostic = caught.exception.diagnostics[0]
            self.assertEqual(diagnostic['category'], 'quote_match')
            self.assertEqual(diagnostic['claim'], 'Orbit')
            self.assertEqual(diagnostic['expected_quote'], quote)
            self.assertIn(diagnostic['source_passage'], source)

    def test_factual_issues_and_quote_errors_are_reported_together(self):
        review = self.review_fixture('An invented quote about the Moon.')
        review.update(passed=False, issues=['Contradiction: wrong orbital period'])
        with self.assertRaises(p.ReviewValidationError) as caught:
            p.validate_review(review, ARTICLE, [{'url': URL, 'text': 'The Moon travels around Earth.'}])
        self.assertEqual({d['category'] for d in caught.exception.diagnostics}, {'factual_review', 'quote_match'})
        self.assertEqual(caught.exception.diagnostics[0]['issues'], review['issues'])

    def test_missing_source_and_wrong_citation_fail_closed(self):
        review = self.review_fixture('The Moon travels around Earth.')
        with self.assertRaises(p.ReviewValidationError): p.validate_review(review, ARTICLE, [])
        review['claims'][0]['source_url'] = 'https://example.com/'
        with self.assertRaises(p.ReviewValidationError) as caught:
            p.validate_review(review, ARTICLE, [{'url': URL, 'text': 'The Moon travels around Earth.'}])
        self.assertEqual(caught.exception.diagnostics[0]['category'], 'citation')

    def test_render_rejects_unsafe_date(self):
        a = copy.deepcopy(ARTICLE); a['date'] = '../../escape'
        with tempfile.TemporaryDirectory() as d:
            with self.assertRaises(ValueError): p.render([a], Path(d))
    def test_article_stylesheet_is_relative(self):
        with tempfile.TemporaryDirectory() as d:
            p.render([ARTICLE], Path(d))
            article = next((Path(d) / 'articles').glob('*.html')).read_text()
            self.assertIn('href="../journal.css"', article)
    def simulate(self, review):
        with tempfile.TemporaryDirectory() as d:
            out = Path(d)
            (out / 'article.json').write_text('stale draft')
            source = {'url': URL, 'text': 'The Moon travels around Earth. ' * 30, 'sha256': 'fixture'}
            replies = [
                {'action':'choose_topic','reason':'Useful explainer','topic':'Phases','angle':'Orbit geometry','source_urls':[URL]},
                {'action':'draft'}, copy.deepcopy(ARTICLE), {'action':'check'}, review,
                {'action':'submit'} if review['passed'] else {'action':'escalate','question':'Review found unsupported claims; please advise.'}]
            with patch.object(p, 'fetch', return_value=source), patch.object(p.Model, 'ask', side_effect=replies), patch.object(p, 'store_from_env', return_value=object()), patch.object(p.Model, 'budget_snapshot', return_value={}):
                if review['passed']:
                    p.run('2026-10-19', out)
                    self.assertTrue((out / 'article.json').exists())
                else:
                    p.run('2026-10-19', out)
                    self.assertFalse((out / 'article.json').exists())
                return json.loads((out / 'run.json').read_text())
    def test_approved_draft(self):
        report = self.simulate({'passed': True, 'issues': [], 'claims': [
            {'paragraph': i, 'claim': 'Orbit', 'source_url': URL, 'evidence_quote': 'The Moon travels around Earth.'} for i in range(3)]})
        self.assertEqual(report['status'], 'awaiting-human-review')
    def test_rejected_draft(self):
        self.assertEqual(self.simulate({'passed': False, 'issues': ['Unsupported claim'], 'claims': []})['status'], 'needs-human-input')

class WorkflowPreflight(unittest.TestCase):
    def preflight(self, pending='', branch='', failure=False, files='', record='{}'):
        workflow = (p.ROOT / '.github/workflows/moon-journal.yml').read_text()
        section = workflow.split('      - name: Check review queue and existing daily branch')[1].split('      - name: Generate reviewed proposal')[0]
        script = section.split('        run: |\n')[1]
        script = '\n'.join(line[10:] for line in script.splitlines())
        with tempfile.TemporaryDirectory() as d:
            folder = Path(d)
            gh = folder / 'gh'
            gh.write_text('#!/bin/sh\n' + ('exit 1\n' if failure else r'''
case "$1 $2 $3" in
    'pr list '*) printf '%s\n' "$TEST_PENDING" ;;
    'api --paginate repos/test/repo/pulls/'*'/files?'*) printf '%s\n' "$TEST_FILES" ;;
    'api repos/test/repo/pulls/'*) printf '%040d\n' 1 ;;
    'api --method GET') printf '%s\n' "$TEST_RECORD" ;;
    'api --paginate repos/test/repo/branches?'*) printf '%s\n' "$TEST_BRANCH" ;;
    *) printf 'Unexpected gh arguments: %s\n' "$*" >&2; exit 1 ;;
esac
'''))
            gh.chmod(0o755)
            output = folder / 'output'
            env = dict(os.environ, PATH=d + ':' + os.environ['PATH'], GITHUB_OUTPUT=str(output),
                       GITHUB_REPOSITORY='test/repo', TEST_PENDING=pending, TEST_BRANCH=branch,
                       TEST_FILES=files, TEST_RECORD=record, GITHUB_STEP_SUMMARY=str(folder/'summary'))
            result = subprocess.run(['bash', '-c', script], env=env, capture_output=True)
            self.summary = (folder/'summary').read_text() if (folder/'summary').exists() else ''
            return result.returncode, output.read_text() if output.exists() else ''
    def test_pending_review_skips_spending(self):
        code, output = self.preflight(pending='1')
        self.assertEqual(code, 0); self.assertIn('exists=true', output)
        self.assertIn('PR #1', self.summary)
    def test_editorial_escalation_does_not_block(self):
        code, output = self.preflight(pending='29', files='publication/escalations/2026-11-25.json',
            record=json.dumps({'status':'needs-human-input','article_proposed':False,'stop':None}))
        self.assertEqual(code, 0); self.assertNotIn('exists=true', output)
        self.assertIn('open editorial escalation PR #29', self.summary)
    def test_safety_escalation_still_blocks(self):
        code, output = self.preflight(pending='29', files='publication/escalations/2026-11-25.json',
            record=json.dumps({'status':'needs-human-input','article_proposed':False,'stop':{'code':'ledger-consistency'}}))
        self.assertEqual(code, 0); self.assertIn('exists=true', output)
        self.assertIn('safety stop', self.summary)
    def test_unknown_escalation_fails_closed(self):
        code, output = self.preflight(pending='29', files='publication/escalations/2026-11-25.json')
        self.assertEqual(code, 0); self.assertIn('exists=true', output)
        self.assertIn('unrecognized escalation requires resolution', self.summary)
    def test_authentication_failure_stops_workflow(self):
        code, output = self.preflight(failure=True)
        self.assertNotEqual(code, 0); self.assertNotIn('recover=true', output)
    def test_existing_branch_recovers_pr(self):
        code, output = self.preflight(branch='codex/moon-journal-today')
        self.assertEqual(code, 0); self.assertIn('recover=true', output)

if __name__ == '__main__': unittest.main()
