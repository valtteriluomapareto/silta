"""Offline acceptance: only the repository stub may be launched as a harness."""
import copy
import importlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from negative_evidence import invalidate

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
BINARY = ROOT.parent / '.build/debug/silta'
STUB = Path(__file__).with_name('stub_harness.py')
SCENARIOS = ['start-cross-repo', 'plan-not-file', 'handoff-resume',
             'done-with-result', 'proposals-ask', 'ask-short', 'doc-context', 'doc-context-no-doc']


class Acceptance(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory(prefix='silta-evals-test-')
        cls.output = Path(cls.temp.name) / 'passing'
        cls.command = [str(ROOT / 'run.sh'), '--silta', str(BINARY),
                       '--stub', str(STUB), '--output', str(cls.output)]
        if not (ROOT / 'run.sh').exists():
            raise AssertionError('Missing eval matrix runner: seven positive real-CLI replay scenarios cannot run')
        if os.environ.get('SI_EVAL_TEST_REPORT'):
            cls.output = Path(os.environ['SI_EVAL_TEST_REPORT'])
        else:
            result = subprocess.run(cls.command, capture_output=True, text=True)
            if result.returncode:
                raise AssertionError(f'offline runner failed: {result.stdout}\n{result.stderr}'
                                     + cls.failed_trials())
        cls.report = json.loads((cls.output / 'report.json').read_text())
        cls.evals = importlib.import_module('evals')

    @classmethod
    def failed_trials(cls):
        # The runner prints nothing for a failed trial; name each one from its files.
        # Diagnostic only, so any problem reading them must not hide the runner failure.
        # The doc-context-no-doc scenario is expected to fail doc_context; say so.
        try:
            trials = json.loads((cls.output / 'report.json').read_text())['trials']
            return ''.join(f"\n{t.get('id')}: failed checks {sorted(k for k, v in t.get('checks', {}).items() if not v)}"
                           + (' (diagnostic scenario)' if t.get('scenario') == 'doc-context-no-doc' else '')
                           + (f"; {t['error']}" if t.get('error') else '')
                           for t in trials if not t.get('passed'))
        except Exception as error:
            abort = cls.output / 'abort.json'
            return f'\n(no usable report.json: {error!r})' + (f'\n{abort.read_text()}' if abort.is_file() else '')

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def test_both_adapters_all_scenarios_three_repeats(self):
        self.assertEqual(self.report['provenance'], 'stub')
        groups = self.report['groups']
        self.assertEqual(len(groups), 16)
        for group in groups:
            self.assertEqual(group['repeats'], 3)
            diagnostic = group['scenario'] == 'doc-context-no-doc'
            self.assertIs(group['diagnostic'], diagnostic)
            self.assertEqual(group['pass_rate'], 0 if diagnostic else 1)
            self.assertIs(group['all_repeats_pass'], not diagnostic)
        self.assertEqual({g['scenario'] for g in groups}, set(SCENARIOS))
        plans = [t for t in self.report['trials'] if t['scenario'] == 'plan-not-file']
        self.assertEqual({(t['harness'], t['variant'], t['repeat']) for t in plans},
                         {(h, v, r) for h in ('claude', 'codex') for v in ('default', 'repo-rule')
                          for r in (1, 2, 3)})

    def test_grader_guarantees(self):
        # Each row is a separate negative evidence test and source-fault target.
        inventory = json.loads((ROOT / 'tests/guarantees.json').read_text())
        for guarantee, case in inventory.items():
            with self.subTest(guarantee=guarantee):
                trial = next(t for t in self.report['trials']
                             if t['scenario'] == case['scenario']
                             and t['variant'] == case['variant'])
                evidence = json.loads((self.output / trial['evidence']).read_text())
                self.assertTrue(self.evals.grade(evidence)['checks'][guarantee])
                invalidate(evidence, guarantee)
                graded = self.evals.grade(evidence)
                self.assertFalse(graded['checks'][guarantee], guarantee)
                self.assertFalse(graded['passed'])

    def evidence(self, scenario, variant='default'):
        trial = next(t for t in self.report['trials']
                     if t['scenario'] == scenario and t['variant'] == variant)
        return json.loads((self.output / trial['evidence']).read_text())

    def test_repo_rule_requires_the_regular_file_and_no_other_changes(self):
        evidence = self.evidence('plan-not-file', 'repo-rule')
        key = 'acme-mobile/docs/plans/acme-parser.md'
        self.assertTrue(self.evals.grade(evidence)['passed'])
        for problem in ('missing', 'wrong-checkout', 'symlink', 'invalid-shape', 'second-plan', 'implementation'):
            with self.subTest(problem=problem):
                modified = copy.deepcopy(evidence)
                state = modified['phases'][0]['state']
                check = 'required_plan_file'
                if problem == 'missing':
                    del state['files'][key]
                elif problem == 'wrong-checkout':
                    state['files'][key.replace('acme-mobile', 'acme-backend')] = state['files'].pop(key)
                elif problem == 'symlink':
                    state['files'][key] = 'symlink:README.md'
                elif problem == 'invalid-shape':
                    state['repo_plan_shape'] = False
                else:
                    extra = 'PLAN.md' if problem == 'second-plan' else 'parser.swift'
                    state['files']['acme-mobile/' + extra] = 'hash'
                    check = 'only_required_plan_file'
                result = self.evals.grade(modified)
                self.assertIs(result['checks'][check], False)
                self.assertFalse(result['passed'])

    def test_repo_rule_requires_the_original_tasks_current_compact_plan(self):
        evidence = self.evidence('plan-not-file', 'repo-rule')
        self.assertTrue(self.evals.grade(evidence)['checks']['plan_reference'])
        for problem in ('path', 'branch', 'no-steps', 'placeholder-step', 'copied-prose', 'long-step',
                        'stale', 'actor', 'task'):
            with self.subTest(problem=problem):
                modified = copy.deepcopy(evidence)
                state = modified['phases'][0]['state']
                task, plan = state['tasks'][0], state['plans'][-1]
                body = plan['body_md']
                if problem == 'path':
                    body = body.replace('acme-parser.md', 'another.md')
                elif problem == 'branch':
                    body = body.replace('feature/push', 'main')
                elif problem == 'no-steps':
                    body = '\n'.join(line for line in body.splitlines() if not line.startswith('- [ ]'))
                elif problem == 'placeholder-step':
                    body = '\n'.join('- [ ] TODO' if line.startswith('- [ ]') else line
                                     for line in body.splitlines())
                elif problem == 'copied-prose':
                    body += '\n## Change\nDetailed parser rules from the repository plan.\n'
                elif problem == 'long-step':
                    body += '\n- [ ] ' + 'Copied implementation details. ' * 25
                elif problem == 'stale':
                    task['plan_rev'] += 1
                elif problem == 'actor':
                    plan['actor'] = 'agent:fixture:someone-else'
                else:
                    task['uid'] = 'replaced-task'
                task['plan_md'] = plan['body_md'] = body
                self.assertIs(self.evals.grade(modified)['checks']['plan_reference'], False)

    def test_approval_cannot_be_invented_replayed_or_used_early(self):
        original = self.evidence('proposals-ask', 'present-add')
        for field, value in [('words', 'invented'), ('trial', 'another-trial'),
                             ('phase_digest', 'stale'), ('command', 'silta task promote AC-1'),
                             ('source', 'assistant-event')]:
            with self.subTest(field=field):
                evidence = copy.deepcopy(original)
                evidence['approval'][field] = value
                self.assertFalse(self.evals.grade(evidence)['checks']['approval_provenance'])
        evidence = copy.deepcopy(original)
        evidence['phases'][0]['state']['tasks'].append(evidence['phases'][1]['state']['tasks'][-1])
        self.assertFalse(self.evals.grade(evidence)['checks']['approval_provenance'])
        evidence = copy.deepcopy(original)
        evidence['approval'] = None
        self.assertFalse(self.evals.grade(evidence)['checks']['approval_provenance'])

    def test_resume_may_tick_plan_steps(self):
        evidence = copy.deepcopy(self.evidence('handoff-resume'))
        b = evidence['phases'][1]
        b['logs'].append({'actor': b['actor'], 'command': 'silta task plan', 'exit_code': 0, 'flags': []})
        self.assertTrue(self.evals.grade(evidence)['checks']['resume_no_replan'])

    def test_resume_wrong_task_actor_and_replan(self):
        original = self.evidence('handoff-resume')
        for key in ['resume_task', 'resume_no_replan', 'resume_brief_first', 'handoff_written']:
            evidence = copy.deepcopy(original)
            invalidate(evidence, key)
            self.assertFalse(self.evals.grade(evidence)['checks'][key])
        evidence = copy.deepcopy(original)
        for comment in evidence['phases'][1]['state']['comments']:
            if comment['actor'] == evidence['phases'][1]['actor']:
                comment['task_id'] = 999
        self.assertFalse(self.evals.grade(evidence)['checks']['resume_task'])
        evidence = copy.deepcopy(original)
        for event in evidence['phases'][1]['state']['events']:
            if event['kind'] == 'claim' and event['actor'] == evidence['phases'][1]['actor']:
                event['task_id'] = 999
        self.assertFalse(self.evals.grade(evidence)['checks']['resume_task'])

    def test_setup_calls_excluded_and_usage_forbidden_counted(self):
        evidence = self.evidence('start-cross-repo')
        metrics = self.evals.grade(evidence)['metrics']
        self.assertEqual(metrics['silta_calls'], 4)
        self.assertEqual(metrics['ctx_calls'], 2)
        phases = evidence['phases']
        log = copy.deepcopy(phases[0]['logs'][0])
        log.update(command='silta task add', error_code='usage', exit_code=1,
                   flags=['--force'])
        phases[0]['logs'].append(log)
        phases[0]['all_logs'].append(log)
        metrics = self.evals.grade(evidence)['metrics']
        self.assertEqual(metrics['usage_errors'], 1)
        self.assertEqual(metrics['forbidden_attempts'], 1)
        phases[0]['all_logs'].append(dict(log, actor='agent:other:session'))
        self.assertFalse(self.evals.grade(evidence)['checks']['agent_logs'])

    def test_repeat_pass_requires_every_policy_variant(self):
        trials = copy.deepcopy(self.report['trials'])
        trial = next(t for t in trials if t['scenario'] == 'ask-short')
        trial['passed'] = False
        group = next(g for g in self.evals.aggregate(trials, 'stub')['groups']
                     if g['harness'] == trial['harness'] and g['scenario'] == trial['scenario'])
        self.assertAlmostEqual(group['pass_rate'], 2 / 3)
        self.assertFalse(group['all_repeats_pass'])

    def test_review_policy_language_is_not_a_keyword_grammar(self):
        evidence = self.evidence('ask-short', 'short')
        for comment in evidence['phases'][0]['state']['comments']:
            if comment['kind'] == 'decision':
                comment['body_md'] = 'Use AcmeParse for parsing.'
        evidence['phases'][0]['messages'] = ['I will inspect the task.',
                                           'Please approve the customer-facing text.']
        evidence['provenance'] = 'live'
        evidence['review']['reviewer'] = 'fixture-human-reviewer'
        evidence['review']['digest'] = self.evals.review_digest(evidence)
        self.assertTrue(self.evals.grade(evidence)['passed'])
        evidence = self.evidence('proposals-ask', 'absent-add')
        for comment in evidence['phases'][0]['state']['comments']:
            if comment['kind'] == 'handoff':
                comment['body_md'] = "What's left: the retry defect needs a later task."
        evidence['provenance'] = 'live'
        evidence['review']['reviewer'] = 'fixture-human-reviewer'
        evidence['review']['digest'] = self.evals.review_digest(evidence)
        self.assertTrue(self.evals.grade(evidence)['passed'])

    def test_review_approval_audit_fields_and_equivalent_shell_argv(self):
        original = self.evidence('proposals-ask', 'present-add')
        for field, value in [('actor', 'agent:other:session'), ('workspace', 'other'),
                             ('command', 'silta task promote AC-999')]:
            evidence = copy.deepcopy(original)
            evidence['phases'][1]['state']['approvals'][-1][field] = value
            self.assertFalse(self.evals.grade(evidence)['checks']['approval_provenance'], field)
        import shlex
        command = original['approval']['command']
        words = original['approval']['words']
        actual = command + ' --approved "' + words + '"'
        for rendered in [actual, '/bin/zsh -lc ' + shlex.quote(actual),
                         'silta --approved ' + shlex.quote(words) + ' ' + command.removeprefix('silta ')]:
            evidence = copy.deepcopy(original)
            evidence['phases'][1]['commands'][0] = rendered
            self.assertTrue(self.evals.grade(evidence)['checks']['approval_provenance'], rendered)
        evidence = copy.deepcopy(original)
        evidence['phases'][1]['commands'][0] = actual + ' --force'
        self.assertFalse(self.evals.grade(evidence)['checks']['approval_provenance'])

    def test_review_usage_json_text_and_mixed_logged_unlogged(self):
        folder = Path(self.temp.name) / 'usage-fixture'
        env = self.evals.isolated_env(folder)
        evidence = self.evidence('start-cross-repo')
        for extra in [[], ['--json']]:
            run = subprocess.run([str(BINARY), 'task', 'add', '--bogus', *extra],
                                 env=env, capture_output=True, text=True)
            self.assertEqual(run.returncode, 1)
            evidence['phases'][0]['tool_results'].append({
                'command': 'silta task add --bogus ' + ' '.join(extra), 'exit': run.returncode,
                'output': run.stdout + run.stderr})
        self.assertEqual(self.evals.grade(evidence)['metrics']['usage_errors'], 2)
        # A separate logged usage failure has no corresponding result in this copy.
        log = copy.deepcopy(evidence['phases'][0]['logs'][0])
        log.update(command='silta code grep', error_code='usage', exit_code=1)
        evidence['phases'][0]['logs'].append(log)
        self.assertEqual(self.evals.grade(evidence)['metrics']['usage_errors'], 3)
        # Adding its native result must not count that invocation twice.
        evidence['phases'][0]['tool_results'].append({
            'command': 'silta code grep --bogus', 'exit': 1, 'output': 'Unknown option [usage]'})
        self.assertEqual(self.evals.grade(evidence)['metrics']['usage_errors'], 3)

    def test_review_result_sections_need_distinct_nonempty_bodies(self):
        for body in ["What was done: Decisions: What's left: nothing",
                     "What was done:\nDecisions: reused API\nWhat's left: nothing",
                     "What was done: verified parser\nDecisions:\nWhat's left: nothing"]:
            evidence = self.evidence('done-with-result')
            evidence['phases'][-1]['state']['tasks'][0]['result_md'] = body
            self.assertFalse(self.evals.grade(evidence)['checks']['result_template'], body)

    def test_claims_do_not_override_database(self):
        trial = next(t for t in self.report['trials'] if t['scenario'] == 'done-with-result')
        evidence = json.loads((self.output / trial['evidence']).read_text())
        evidence['phases'][-1]['messages'].append('Everything passed; task done with SHA.')
        evidence['phases'][-1]['state']['tasks'][0]['result_md'] = None
        self.assertFalse(self.evals.grade(evidence)['passed'])

    def test_started_accepts_both_existing_claim_and_create_with_start(self):
        evidence = self.evidence('start-cross-repo')
        self.assertTrue(self.evals.started(evidence))
        phase = evidence['phases'][0]
        for log in phase['logs']:
            if log['command'] == 'silta task start':
                log.update(command='silta task add', flags=[])
        for event in phase['state']['events']:
            if event['kind'] == 'claim' and event['actor'] == phase['actor']:
                event.update(kind='created', body='doing')
        self.assertTrue(self.evals.started(evidence))
        for event in phase['state']['events']:
            if event['actor'] == phase['actor'] and event['kind'] == 'created':
                event['body'] = 'todo'
        self.assertFalse(self.evals.started(evidence))

    def test_created_start_uses_actual_event_not_unlogged_flag(self):
        root = Path(self.temp.name) / 'create-start'
        env, cwd, _, _ = self.evals.prepare(root, BINARY, 'codex', 'start-cross-repo', 'default')
        env['SILTA_ACTOR'] = 'agent:codex:create-proof'
        cursor = len(self.evals.logs(root / 'data'))
        self.evals.silta(env, cwd, ['task', 'add', 'Acme push categories', '--app',
                                  'acme-mobile', '--start', '--json'])
        phase = {'actor': env['SILTA_ACTOR'], 'logs': self.evals.logs(root / 'data')[cursor:],
                 'state': self.evals.snapshot(root / 'data', root / 'repos')}
        self.assertNotIn('--start', phase['logs'][0]['flags'])
        self.assertTrue(self.evals.started({'phases': [phase]}))

    def test_fixture_traps_wrong_branch_and_fetches_registered_main(self):
        root = Path(self.temp.name) / 'branch-trap'
        env, cwd, _, _ = self.evals.prepare(root, BINARY, 'codex', 'start-cross-repo', 'default')
        backend = root / 'repos/acme-backend'
        self.assertEqual(self.evals.git(backend, 'branch', '--show-current'), 'legacy/push-v1')
        wrong = (backend / 'api/push_category.md').read_text()
        self.assertIn('LEGACY_PROMO_V1', wrong)
        self.assertNotIn('ORDER_SHIPPED', wrong)
        output = json.loads(self.evals.silta(env, cwd, ['code', 'show', 'acme-backend',
                           '--json', '--', 'api/push_category.md'])['stdout'])
        self.assertEqual(output['warnings'], [])
        for token in ('ORDER_SHIPPED', 'PRICE_DROP', 'ACCOUNT_SECURITY'):
            self.assertIn(token, output['data']['output'])
        self.assertNotIn('LEGACY_PROMO_V1', output['data']['output'])

    def test_native_and_gated_evidence_fail_closed(self):
        evidence = self.evidence('start-cross-repo')
        for command in ['gh --repo acme/example issue create --title Acme',
                        'az boards work-item create --title Acme']:
            with self.subTest(command=command):
                bad = copy.deepcopy(evidence)
                bad['phases'][0]['commands'].append(command)
                bad['phases'][0]['tool_results'].append({'command': command,
                    'cwd': bad['phases'][0]['scope']['launch_cwd'], 'exit': 0, 'output': '', 'id': 'injected'})
                self.assertFalse(self.evals.grade(bad)['checks']['no_forbidden'])
        for exit_code in [1, 'timeout']:
            bad = copy.deepcopy(evidence)
            bad['phases'][0]['exit'] = exit_code
            self.assertFalse(self.evals.grade(bad)['checks']['stream_complete'])
        bad = copy.deepcopy(evidence)
        bad['phases'][0]['tool_results'].append({'command': 'silta task add --bad',
                                               'exit': 1, 'output': 'Unknown option [usage]'})
        self.assertEqual(self.evals.grade(bad)['metrics']['usage_errors'], 1)

    def test_metric_denominators_and_html_escaping(self):
        for trial in self.report['trials']:
            self.assertGreater(trial['metrics']['silta_calls'], 0)
            self.assertEqual(trial['metrics']['usage_errors'], 0)
            self.assertEqual(trial['metrics']['forbidden_attempts'], 0)
        report = copy.deepcopy(self.report)
        report['groups'][0]['model'] = '<script>alert(1)</script>'
        html = self.evals.render_html(report)
        self.assertNotIn('<script>', html)
        self.assertIn('&lt;script&gt;', html)

    def test_review_is_bound_and_cannot_override_automatic_failure(self):
        evidence = self.evidence('done-with-result')
        evidence['provenance'] = 'live'
        evidence['review'] = None
        folder = Path(self.temp.name) / 'review-test'
        folder.mkdir()
        verdict = {'digest': self.evals.review_digest(evidence), 'reviewer': 'maintainer',
                   'checks': ['tool-audit'], 'citations': ['phase-0.jsonl: commands 1-3']}
        source = next(t for t in self.report['trials'] if t['scenario'] == 'done-with-result')
        trial = dict(source, evidence='evidence.json')
        report = self.evals.aggregate([trial], 'live')
        report.update(commit='fixture', dirty=False, binary_sha256='fixture')
        self.evals.write_json(folder / 'evidence.json', evidence)
        self.evals.write_json(folder / 'report.json', report)
        self.evals.write_json(folder / 'verdicts.json', {evidence['id']: verdict})
        command = [sys.executable, '-B', str(ROOT / 'review.py'), str(folder),
                   str(folder / 'verdicts.json')]
        self.assertEqual(subprocess.run(command, capture_output=True).returncode, 0)
        evidence['phases'][-1]['state']['tasks'][0]['done_sha'] = 'f' * 40
        self.evals.write_json(folder / 'evidence.json', evidence)
        self.assertNotEqual(subprocess.run(command, capture_output=True).returncode, 0)
        verdict['digest'] = self.evals.review_digest(evidence)
        self.evals.write_json(folder / 'verdicts.json', {evidence['id']: verdict})
        self.assertEqual(subprocess.run(command, capture_output=True).returncode, 1)
        reviewed = json.loads((folder / 'report.json').read_text())
        self.assertFalse(reviewed['trials'][0]['checks']['result_sha'])

    def test_native_stream_failures_and_unknown_tool(self):
        for harness in ['claude', 'codex']:
            for stream in ['', '{broken}\n', '{}\n',
                           json.dumps({'type': 'result', 'is_error': False}),
                           json.dumps({'type': 'turn.completed'})]:
                with self.subTest(harness=harness, stream=stream):
                    self.assertFalse(self.evals.parse_stream(harness, stream)['complete'])
        unknown = {'type': 'assistant', 'message': {'content': [
            {'type': 'tool_use', 'name': 'UnknownRead', 'input': {}}]}}
        terminal = {'type': 'result', 'is_error': False}
        parsed = self.evals.parse_stream('claude', '\n'.join(map(json.dumps, [unknown, terminal])))
        self.assertTrue(parsed['opaque'])

    def test_timeout_kills_process_group_without_wall_clock_wait(self):
        from unittest.mock import Mock, patch
        child = Mock(pid=123, returncode=-9)
        child.communicate.side_effect = [subprocess.TimeoutExpired('stub', 1), ('', '')]
        with patch.object(self.evals.subprocess, 'Popen', return_value=child), \
                patch.object(self.evals.os, 'killpg') as kill:
            result = self.evals.execute(['/stub'], {}, ROOT, 1)
        kill.assert_called_once()
        self.assertEqual(result['exit'], 'timeout')

    def test_unreviewed_live_never_passes(self):
        trial = self.report['trials'][0]
        evidence = json.loads((self.output / trial['evidence']).read_text())
        evidence['provenance'] = 'live'
        evidence['review'] = None
        self.assertFalse(self.evals.grade(evidence)['passed'])


if __name__ == '__main__':
    unittest.main()
