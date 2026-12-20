import copy
import json
from pathlib import Path
import tempfile
import unittest

from publication.editor import Editor, source_view, PREVIEW_WINDOW, PREVIEW_COUNT
from publication.spending import BudgetStop, config
from publication.pipeline import SOURCES, validate, validate_review

URL = SOURCES[0]
SOURCE = {'url': URL, 'text': 'The Moon travels around Earth.', 'sha256': 'fixture'}
ARTICLE = {'title': 'How the Moon travels around Earth', 'slug': 'lunar-orbit', 'category': 'science',
           'paragraphs': [{'text': 'The Moon travels around Earth. '*18, 'sources': [URL]} for _ in range(3)]}
REVIEW = {'passed': True, 'issues': [], 'claims': [
    {'paragraph': i, 'claim': 'Lunar orbit', 'source_url': URL,
     'evidence_quote': 'The Moon travels around Earth.'} for i in range(3)]}
TOPIC = {'action': 'choose_topic', 'topic': 'Lunar orbit', 'angle': 'Geometry', 'source_urls': [URL]}

class FakeModel:
    def __init__(self, replies, stop=None):
        self.replies = iter(copy.deepcopy(replies)); self.report = {'calls': []}
        self.settings = config(); self.inputs = []; self.stop = stop
    def ask(self, prompt, payload):
        if self.stop is not None and len(self.inputs) >= self.stop: raise BudgetStop('Test call budget exhausted')
        self.inputs.append(payload); self.report['calls'].append({'state':'settled'})
        return next(self.replies)

class EditorTests(unittest.TestCase):
    def make(self, replies, limits=None, fetch=None, stop=None):
        temp = tempfile.TemporaryDirectory(); self.addCleanup(temp.cleanup)
        model = FakeModel(replies, stop)
        editor = Editor(model, '2026-10-22', Path(temp.name), [], [SOURCE], SOURCES,
            fetch or (lambda url: dict(SOURCE,url=url)), validate, validate_review,
            limits or config()['editor'])
        return editor
    def test_preview_is_bounded_and_represents_more_than_the_head(self):
        content = 'A' * 6000 + 'B' * 6000 + 'C' * 6000
        view = source_view(dict(SOURCE, text=content))
        self.assertFalse(view['complete'])
        self.assertEqual(view['snapshot_chars'], len(content))
        self.assertEqual(len(view['passages']), PREVIEW_COUNT)
        self.assertEqual(view['passages'][0]['offset'], 0)
        self.assertEqual(view['passages'][-1]['offset'], len(content)-PREVIEW_WINDOW)
        for passage in view['passages']:
            offset = passage['offset']
            self.assertEqual(passage['text'], content[offset:offset+PREVIEW_WINDOW])
        self.assertNotIn('text', view)

    def test_pr42_topic_retrieves_libration_passage_beyond_first_1000_chars(self):
        content = ('Background about observing the Moon. ' * 300 +
                   'Libration is an apparent wobble of the Moon. Its orbital motion changes the view. ' +
                   ' More background. ' * 150)[:18000]
        phrase = 'Libration is an apparent wobble of the Moon.'
        self.assertGreater(content.index(phrase), 1000)
        view = source_view(dict(SOURCE, text=content),
                           {'topic': 'Lunar libration', 'angle': 'Explain apparent wobble'})
        self.assertTrue(any(phrase in passage['text'] for passage in view['passages']))

    def test_inspect_reads_complete_saved_snapshot_without_fetch(self):
        content = 'Background. ' * 1100 + SOURCE['text']
        e = self.make([{'action': 'inspect', 'source_url': URL}, TOPIC, {'action':'draft'},
                       ARTICLE, {'action':'check'}, REVIEW, {'action':'submit'}],
                      fetch=lambda _: self.fail('Inspect must not fetch'))
        e.sources[0] = dict(SOURCE, text=content)
        self.assertIsNotNone(e.run())
        self.assertFalse(e.model.inputs[0]['sources'][0]['complete'])
        after_inspect = e.model.inputs[1]['sources'][0]
        self.assertTrue(after_inspect['complete'])
        self.assertEqual(after_inspect['passages'], [{'offset':0, 'text':content}])
        self.assertEqual(e.researches, 0)
        self.assertEqual(e.model.inputs[3]['sources'][0]['text'], content)
        self.assertEqual(e.model.inputs[5]['sources'][0]['text'], content)

    def test_inspect_rejects_unretrieved_sources_and_does_not_authorize_submission(self):
        e = self.make([TOPIC, {'action':'inspect','source_url': SOURCES[5]}, {'action':'submit'},
                       {'action':'escalate','question':'No reviewed draft'}],
                      fetch=lambda _: self.fail('Inspect must not fetch'))
        self.assertIsNone(e.run())
        self.assertIn('already retrieved', e.history[1]['feedback'][0])
        self.assertIn('passing check', e.history[2]['feedback'][0])
        self.assertEqual(e.researches, 0)

    def test_research_focuses_new_snapshot_and_demotes_old_focus(self):
        new_url = SOURCES[5]
        content = 'Evidence about lunar science. ' * 500
        e = self.make([TOPIC, {'action':'research','source_urls':[new_url]},
                       {'action':'escalate','question':'Test stop'}],
                      fetch=lambda url: dict(SOURCE, url=url, text=content))
        e.sources[0] = dict(SOURCE, text=content)
        self.assertIsNone(e.run())
        self.assertTrue(e.model.inputs[1]['sources'][0]['complete'])
        self.assertFalse(e.model.inputs[2]['sources'][0]['complete'])
        self.assertEqual(e.model.inputs[2]['sources'][1]['passages'], [{'offset':0,'text':content}])
        self.assertTrue(e.model.inputs[2]['sources'][1]['complete'])
        self.assertEqual(e.researches, 1)

    def test_editor_context_bounds_source_text_at_max_retrieval_count(self):
        e = self.make([])
        e.sources = [dict(SOURCE, url=url, text='A'*18000) for url in SOURCES[:9]]
        e.focused_source = e.sources[0]['url']
        context = e.context(0)
        visible = sum(len(passage['text']) for source in context['sources'] for passage in source['passages'])
        self.assertLessEqual(visible, 18000 + 8 * PREVIEW_COUNT * PREVIEW_WINDOW)
        self.assertEqual(sum(source['complete'] for source in context['sources']), 1)
        self.assertLess(len(json.dumps(context)), 128000)

    def test_successful_article_requires_check_then_submit(self):
        e=self.make([TOPIC,{'action':'draft'},ARTICLE,{'action':'check'},REVIEW,{'action':'submit'}])
        self.assertEqual(e.run()['slug'],'lunar-orbit')
        self.assertEqual([x['action'] for x in e.history],['choose_topic','draft','check','submit'])
    def test_quote_repair_rechecks_unchanged_draft_without_revision(self):
        bad = copy.deepcopy(REVIEW)
        bad['claims'][0]['evidence_quote'] = 'The Moon does not travel around Earth.'
        repair = {'repairs': [{'claim_index': 0, 'supported': True, 'reason': 'The source supports the claim.',
                               'source_url': URL, 'first_passage': 0, 'last_passage': 0}]}
        e = self.make([TOPIC, {'action': 'draft'}, ARTICLE, {'action': 'check'}, bad,
                       {'action': 'check'}, repair, {'action': 'submit'}])
        self.assertIsNotNone(e.run())
        self.assertEqual(e.revisions, 0)
        self.assertEqual(e.model.inputs[6]['claims'][0]['paragraph'], ARTICLE['paragraphs'][0])
        detail = e.model.inputs[6]['diagnostics'][0]
        self.assertEqual(detail['expected_quote'], bad['claims'][0]['evidence_quote'])
        self.assertEqual(detail['source_passage'], SOURCE['text'])
        self.assertEqual(e.history[2]['review_diagnostics'][0], detail)
        self.assertFalse(json.loads((e.out/'review-validation-03.json').read_text())['valid'])
        self.assertTrue(json.loads((e.out/'review-validation.json').read_text())['valid'])
        self.assertEqual(json.loads((e.out/'review-03.json').read_text()), bad)
        self.assertEqual(json.loads((e.out/'review-04.json').read_text()), REVIEW)

    def test_pr35_repair_copies_original_dash_and_whitespace(self):
        passage = ('Equipment on the Moon ― like a lunar base ― must withstand impact debris.\n'
                   'Debris can move as fast as 500 meters per second.')
        review = copy.deepcopy(REVIEW)
        review['claims'][0].update(claim='Impact debris is a hazard to lunar equipment.',
                                   evidence_quote=passage.replace('―', '—'))
        repair = {'repairs': [{'claim_index': 0, 'supported': True, 'reason': 'The source describes the hazard.',
                               'source_url': URL, 'first_passage': 1, 'last_passage': 2}]}
        e = self.make([TOPIC, {'action': 'draft'}, ARTICLE, {'action': 'check'}, review,
                       {'action': 'check'}, repair, {'action': 'submit'}])
        e.sources[0] = dict(SOURCE, text=SOURCE['text'] + ' ' + passage)

        self.assertIsNotNone(e.run())
        self.assertEqual(e.history[2]['review_diagnostics'][0]['category'], 'quote_match')
        self.assertEqual(e.review['claims'][0]['evidence_quote'], passage)
        self.assertEqual(e.revisions, 0)

    def test_pr24_targeted_repair_rejects_unsupported_inference(self):
        bad = copy.deepcopy(REVIEW)
        bad['claims'][0].update(claim='The exosphere protects the Moon from impacts.',
                                evidence_quote='LADEE detects these water molecules as they enter the tenuous lunar atmosphere.')
        repair = {'repairs': [{'claim_index': 0, 'supported': False, 'reason': 'Protection is not established.'}]}
        e = self.make([TOPIC, {'action':'draft'}, ARTICLE, {'action':'check'}, bad,
                       {'action':'check'}, repair, {'action':'submit'},
                       {'action':'escalate', 'question':'Unsupported inference'}])
        self.assertIsNone(e.run())
        self.assertIn('Unsupported claim', e.history[3]['feedback'][-1])

    def test_noncontiguous_repair_still_blocks_and_retry_is_bounded(self):
        bad = copy.deepcopy(REVIEW)
        bad['claims'][0]['evidence_quote'] = 'LADEE detects these water molecules as they enter the tenuous lunar atmosphere.'
        repair = {'repairs': [{'claim_index': 0, 'supported': True, 'reason': 'Supported',
                               'source_url': URL, 'first_passage': [0, 2], 'last_passage': 2}]}
        e = self.make([TOPIC, {'action':'draft'}, ARTICLE, {'action':'check'}, bad,
                       {'action':'check'}, repair, {'action':'check'}])
        e.sources[0] = dict(SOURCE, text=SOURCE['text'] + ' The Moon rotates. The orbit is elliptical.')
        self.assertIsNone(e.run())
        self.assertIn('one contiguous passage range', e.history[3]['feedback'][0])
        self.assertIn('Check limit reached', json.loads((e.out/'escalation.json').read_text())['question'])
        self.assertEqual(len(e.model.inputs), 8)

    def test_pr24_sofia_quote_and_wrong_paragraph_citation_are_reassessed(self):
        source_text = ('In October 2020, SOFIA confirmed water on the sunlit Moon. '
                       'SOFIA detected water molecules in Clavius Crater.')
        bad = copy.deepcopy(REVIEW)
        bad['claims'][0].update(claim='In 2020 SOFIA confirmed water in Clavius Crater.',
            evidence_quote='In October 2020, SOFIA confirmed water on the sunlit Moon. '
                           'SOFIA detected water molecules in Clavius Crater.', source_url=SOURCES[5])
        repaired = {'repairs': [{'claim_index': 0, 'supported': True, 'reason': 'The source supports the paraphrase.',
            'source_url': URL, 'first_passage': 0, 'last_passage': 1}]}
        e = self.make([])
        e.sources[0] = dict(SOURCE, text=source_text)
        article = copy.deepcopy(ARTICLE)
        review = copy.deepcopy(bad)
        for claim in review['claims'][1:]: claim['evidence_quote'] = source_text
        e.model.replies = iter([TOPIC, {'action':'draft'}, article, {'action':'check'}, review,
                                {'action':'check'}, repaired, {'action':'submit'}])
        self.assertIsNotNone(e.run())
        self.assertEqual(e.history[2]['review_diagnostics'][0]['category'], 'citation')

    def test_pr24_mismatched_sofia_and_ladee_quotes_are_not_accepted(self):
        from publication.pipeline import ReviewValidationError
        text = ('In October 2020, SOFIA confirmed water on the sunlit Moon. '
                'SOFIA detected water molecules in Clavius Crater. '
                'The LADEE spacecraft detects these water molecules as they enter the tenuous lunar atmosphere.')
        review = copy.deepcopy(REVIEW)
        review['claims'][0]['evidence_quote'] = 'SOFIA confirmed water on the sunlit Moon. SOFIA detected water in Clavius Crater.'
        review['claims'][1]['evidence_quote'] = 'LADEE detects these water molecules as they enter the tenuous lunar atmosphere.'
        review['claims'][2]['evidence_quote'] = 'SOFIA detected water molecules in Clavius Crater.'
        with self.assertRaises(ReviewValidationError) as error:
            validate_review(review, ARTICLE, [dict(SOURCE, text=text)])
        self.assertEqual([d['category'] for d in error.exception.diagnostics], ['quote_match', 'quote_match'])

    def test_reject_revise_recheck_submit(self):
        bad={'passed':False,'issues':['Remove unsupported rain claim'],'claims':[]}
        revised = copy.deepcopy(ARTICLE)
        revised['paragraphs'][0]['text'] += ' The orbit is observable.'
        e=self.make([TOPIC,{'action':'draft'},ARTICLE,{'action':'check'},bad,
            {'action':'revise','instructions':'Remove rain claim'},revised,
            {'action':'check'},REVIEW,{'action':'submit'}])
        self.assertIsNotNone(e.run());self.assertEqual(e.revisions,1)
        self.assertIn('Remove unsupported rain claim',e.model.inputs[6]['feedback'])
    def test_factual_failure_cannot_spend_on_unchanged_recheck(self):
        bad = {'passed': False, 'issues': ['Unsupported erosion mechanism'], 'claims': []}
        e = self.make([TOPIC, {'action':'draft'}, ARTICLE, {'action':'check'}, bad,
                       {'action':'check'}, {'action':'escalate','question':'Need evidence'}])
        self.assertIsNone(e.run())
        self.assertEqual(len(e.model.inputs), 7)
        self.assertIn('instead of rechecking', e.history[3]['feedback'][0])
        self.assertTrue(e.model.inputs[5]['factual_failure_on_current_draft'])
        self.assertEqual(e.model.inputs[5]['history'][2]['factual_issues'], bad['issues'])

    def test_pr29_research_then_revise_with_new_citation(self):
        url = 'https://science.nasa.gov/moon/lunar-craters/'
        self.assertIn(url, SOURCES)
        bad = {'passed':False, 'issues':['Unsupported crater preservation mechanism'], 'claims':[]}
        revised = copy.deepcopy(ARTICLE)
        revised['paragraphs'][0]['sources'].append(url)
        revised['paragraphs'][0]['text'] += ' Limited erosion preserves craters.'
        review = copy.deepcopy(REVIEW)
        review['claims'].append({'paragraph':0,'claim':'Limited erosion preserves craters.',
                                 'source_url':url,'evidence_quote':'Limited erosion preserves craters.'})
        e = self.make([TOPIC, {'action':'draft'}, ARTICLE, {'action':'check'}, bad,
                       {'action':'research','source_urls':[url]}, {'action':'revise'}, revised,
                       {'action':'check'}, review, {'action':'submit'}],
                      fetch=lambda u: dict(SOURCE, url=u, text='Limited erosion preserves craters.'))
        self.assertIsNotNone(e.run())
        self.assertEqual(e.researches, 1)
        self.assertEqual(e.revisions, 1)
        self.assertIn(url, e.draft['paragraphs'][0]['sources'])
        self.assertEqual(e.model.inputs[7]['sources'][-1]['url'], url)

    def test_style_only_at_revision_limit_submits_with_notes(self):
        style = dict(REVIEW, style_suggestions=['Paragraph 4 repeats an explanation.'])
        e = self.make([TOPIC, {'action':'draft'}, ARTICLE, {'action':'check'}, style,
            {'action':'revise'}, ARTICLE, {'action':'check'}, style],
            limits=dict(config()['editor'], max_revisions=1))
        result = e.run()
        self.assertEqual(result['editorial_notes'], style['style_suggestions'])
        self.assertEqual(e.revisions, 1)
        self.assertFalse((e.out/'escalation.json').exists())

    def test_factual_failure_at_revision_limit_still_blocks(self):
        bad = {'passed':False, 'issues':['Unsupported claim'], 'claims':[],
               'style_suggestions':['Shorten introduction']}
        e = self.make([TOPIC, {'action':'draft'}, ARTICLE, {'action':'check'}, bad,
            {'action':'escalate','question':'Unsupported claim remains'}],
            limits=dict(config()['editor'], max_revisions=0))
        self.assertIsNone(e.run())

    def test_repeated_revision_requires_fresh_check(self):
        e = self.make([TOPIC, {'action':'draft'}, ARTICLE, {'action':'revise'},
            {'action':'escalate','question':'Need a check'}])
        self.assertIsNone(e.run())
        self.assertEqual(e.revisions, 0)
        self.assertIn('Check the current draft', e.history[2]['feedback'][0])

    def test_style_only_cannot_bypass_bad_evidence(self):
        bad = copy.deepcopy(REVIEW)
        bad['style_suggestions'] = ['Use shorter sentences']
        bad['claims'][0]['evidence_quote'] = 'Invented supporting quote'
        e = self.make([TOPIC, {'action':'draft'}, ARTICLE, {'action':'check'}, bad,
            {'action':'escalate','question':'Evidence invalid'}],
            limits=dict(config()['editor'], max_revisions=0))
        self.assertIsNone(e.run())

    def test_decision_limit_preserves_fact_checked_style_draft(self):
        style = dict(REVIEW, style_suggestions=['Shorten introduction'])
        e = self.make([TOPIC, {'action':'draft'}, ARTICLE, {'action':'check'}, style],
            limits=dict(config()['editor'], max_decisions=3))
        self.assertEqual(e.run()['editorial_notes'], style['style_suggestions'])

    def test_readable_draft_survives_rejected_review(self):
        bad = {'passed':False, 'issues':['Unsupported claim'], 'claims':[]}
        e = self.make([TOPIC, {'action':'draft'}, ARTICLE, {'action':'check'}, bad,
                      {'action':'escalate', 'question':'Check supporting evidence'}])
        self.assertIsNone(e.run())
        preview = (e.out/'draft.html').read_text()
        self.assertIn('Unapproved draft', preview)
        self.assertIn(ARTICLE['title'], preview)
        self.assertIn('href="'+URL+'"', preview)
        self.assertTrue((e.out/'draft-02.html').exists())

    def test_revision_updates_readable_draft(self):
        revised = dict(ARTICLE, title='A revised explanation of the lunar orbit')
        e = self.make([TOPIC, {'action':'draft'}, ARTICLE, {'action':'check'}, REVIEW,
                      {'action':'revise'}, revised,
                      {'action':'escalate','question':'Needs a fresh check'}])
        self.assertIsNone(e.run())
        self.assertIn(revised['title'], (e.out/'draft.html').read_text())
        self.assertIn(ARTICLE['title'], (e.out/'draft-02.html').read_text())

    def test_preview_escapes_content_and_restricts_links_before_validation(self):
        from publication.draft_preview import render_draft
        malformed = {'title':'<script>bad()</script>', 'paragraphs':[
            {'text':'<img src=x onerror=bad()>', 'sources':['javascript:bad()', URL]},
            None]}
        preview = render_draft(malformed, [SOURCE])
        self.assertNotIn('<script>', preview)
        self.assertNotIn('<img', preview)
        self.assertNotIn('javascript:', preview)
        self.assertIn('&lt;script&gt;', preview)
        self.assertIn('href="'+URL+'"', preview)

    def test_cannot_submit_unchecked_draft(self):
        e=self.make([TOPIC,{'action':'draft'},ARTICLE,{'action':'submit'},
            {'action':'escalate','question':'Need an independent check.'}])
        self.assertIsNone(e.run());self.assertIn('passing check',e.history[2]['feedback'][0])
    def test_revision_invalidates_passing_check(self):
        e=self.make([TOPIC,{'action':'draft'},ARTICLE,{'action':'check'},REVIEW,
            {'action':'revise','instructions':'Change wording'},ARTICLE,{'action':'submit'},
            {'action':'escalate','question':'New draft needs rechecking.'}])
        self.assertIsNone(e.run());self.assertIn('passing check',e.history[4]['feedback'][0])
    def test_research_invalidates_passing_check(self):
        e=self.make([TOPIC,{'action':'draft'},ARTICLE,{'action':'check'},REVIEW,
            {'action':'research','source_urls':[SOURCES[5]]},{'action':'submit'},
            {'action':'escalate','question':'Please check new evidence.'}])
        self.assertIsNone(e.run());self.assertIn('passing check',e.history[4]['feedback'][0])
    def test_unapproved_research_url_never_fetched(self):
        fetched=[]
        e=self.make([{'action':'research','source_urls':['https://evil.example/']},
            {'action':'escalate','question':'No approved source.'}],fetch=lambda u:fetched.append(u))
        self.assertIsNone(e.run());self.assertEqual(fetched,[])
    def test_research_then_topic_choice(self):
        e=self.make([{'action':'research','source_urls':[SOURCES[5]]},
            dict(TOPIC,source_urls=[SOURCES[5]]),{'action':'escalate','question':'Sources conflict on the chosen topic.'}])
        self.assertIsNone(e.run());self.assertEqual(e.topic['source_urls'],[SOURCES[5]])
    def test_decision_limit_escalates(self):
        e=self.make([{'action':'submit'}]*2,limits=dict(config()['editor'],max_decisions=2))
        self.assertIsNone(e.run());self.assertEqual(len(e.model.inputs),2)
        self.assertTrue((e.out/'escalation.json').exists())
    def test_budget_stop_creates_escalation_without_extra_calls(self):
        e=self.make([TOPIC],stop=1)
        self.assertIsNone(e.run());self.assertEqual(len(e.model.inputs),1)
        escalation = json.loads((e.out/'escalation.json').read_text())
        self.assertIn('Spending safety control', escalation['question'])
        self.assertEqual(escalation['stop']['code'], 'budget-limit')
        self.assertFalse(escalation['article_proposed'])
        self.assertFalse(escalation['factual_review_complete'])
    def test_stale_read_escalation_keeps_evidence_and_specific_recovery(self):
        from unittest.mock import patch
        e = self.make([])
        error = BudgetStop('Known superseded version', code='ledger-consistency',
                           observed_file_sha='old-file', acknowledged_write={'file_sha': 'new-file'})
        with patch.object(e.model, 'ask', side_effect=error) as ask:
            self.assertIsNone(e.run())
        self.assertEqual(ask.call_count, 1)
        result = json.loads((e.out/'escalation.json').read_text())
        self.assertEqual(result['stop']['observed_file_sha'], 'old-file')
        self.assertEqual(result['stop']['acknowledged_write']['file_sha'], 'new-file')
        self.assertIn('Do not reconcile solely', result['next_action'])
        self.assertFalse(result['article_proposed'])

    def test_editor_can_escalate_directly(self):
        e=self.make([{'action':'escalate','question':'Which audience should this serve?'}])
        self.assertIsNone(e.run());self.assertEqual(len(e.model.inputs),1)
    def test_bad_quote_prevents_submission(self):
        review=copy.deepcopy(REVIEW);review['claims'][0]['evidence_quote']='Fabricated evidence passage.'
        e=self.make([TOPIC,{'action':'draft'},ARTICLE,{'action':'check'},review,
            {'action':'submit'},{'action':'escalate','question':'Evidence quote failed.'}])
        self.assertIsNone(e.run());self.assertIn('quote not found',e.history[2]['feedback'][0])
    def test_model_cannot_edit_decision_limits(self):
        e=self.make([{'action':'set_budget','daily_usd':100},{'action':'escalate','question':'Need budget guidance.'}])
        self.assertIsNone(e.run());self.assertIn('Unknown',e.history[0]['feedback'][0])
    def test_malformed_decision_is_bounded_feedback(self):
        e=self.make(['not a decision',{'action':'escalate','question':'Cannot prepare a valid plan.'}])
        self.assertIsNone(e.run());self.assertEqual(len(e.history),2)

    def test_topic_change_requires_new_draft_and_check(self):
        e=self.make([TOPIC,{'action':'draft'},ARTICLE,{'action':'check'},REVIEW,
            dict(TOPIC,topic='A different lunar question'),{'action':'submit'},
            {'action':'escalate','question':'New topic needs drafting.'}])
        self.assertIsNone(e.run());self.assertIsNone(e.draft)
    def test_budget_stop_during_writing_is_escalated(self):
        e=self.make([TOPIC,{'action':'draft'}],stop=2)
        self.assertIsNone(e.run());self.assertEqual(len(e.model.inputs),2)
        self.assertIsNone(e.draft)
    def test_research_limit_prevents_fetch(self):
        fetched=[]
        e=self.make([{'action':'research','source_urls':[SOURCES[5]]},
            {'action':'escalate','question':'Research quota is zero.'}],
            limits=dict(config()['editor'],max_research_fetches=0),fetch=lambda u:fetched.append(u))
        self.assertIsNone(e.run());self.assertEqual(fetched,[])
    def test_unsettled_api_error_is_not_retried(self):
        e=self.make([TOPIC,{'action':'draft'}])
        original=e.model.ask
        def request(prompt,payload):
            if prompt.startswith('Write or revise'):
                e.model.report['calls'].append({'state':'reserved'})
                raise ValueError('OpenAI HTTP 400: rejected')
            return original(prompt,payload)
        e.model.ask=request
        with self.assertRaisesRegex(ValueError,'HTTP 400'):e.run()
        self.assertEqual(len(e.model.inputs),2)

class EscalationWorkflowTests(unittest.TestCase):
    def test_escalation_pr_never_builds_or_stages_article_pages(self):
        import os
        import subprocess
        workflow=(Path(__file__).resolve().parents[2]/'.github/workflows/moon-journal.yml').read_text()
        section=workflow.split('      - name: Propose one article for human approval')[1]
        script=section.split('        run: |\n')[1]
        script='\n'.join(line[10:] for line in script.splitlines())
        script=script.replace('${{ steps.daily.outputs.date }}','2026-10-22').replace('${{ steps.daily.outputs.recover }}','false').replace('${{ github.event.repository.default_branch }}','main')
        with tempfile.TemporaryDirectory() as d:
            root=Path(d);(root/'.publication-run').mkdir()
            (root/'.publication-run/escalation.json').write_text('{"question":"Sources disagree"}')
            log=root/'commands'
            for name, body in [('git','echo "git $*" >> "$TEST_LOG"\n'),
                               ('gh','echo "gh $*" >> "$TEST_LOG"\nif test "$2" = list; then echo 0; fi\n'),
                               ('python','echo "unexpected model/build command" >> "$TEST_LOG"\nexit 1\n')]:
                file=root/name;file.write_text('#!/bin/sh\n'+body);file.chmod(0o755)
            env=dict(os.environ,PATH=str(root)+':'+os.environ['PATH'],TEST_LOG=str(log))
            subprocess.run(['bash','-c',script],cwd=root,env=env,check=True,capture_output=True)
            self.assertTrue((root/'publication/escalations/2026-10-22.json').exists())
            trace=log.read_text();self.assertIn('gh pr create --draft',trace)
            self.assertNotIn('unexpected',trace);self.assertNotIn('git add publication/articles',trace)
    def test_editor_budget_settings_preserve_dollar_limits(self):
        settings=json.loads((Path(__file__).resolve().parents[2]/'publication/spending.json').read_text())
        self.assertEqual(settings['limits']['total_usd'],'5.00')
        self.assertEqual(settings['limits']['daily_usd'],'0.20')
        self.assertEqual(settings['limits']['run_usd'],'0.20')
        self.assertEqual(settings['editor']['max_decisions'],12)
