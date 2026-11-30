"""The D51 fixture permits one plan file in one checkout and requires usable content."""
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import evals

PATH = 'docs/plans/acme-parser.md'
MOBILE = '/fixture/repos/acme-mobile'
BACKEND = '/fixture/repos/acme-backend'
PLAN = b'''# Acme parser change

## Change
Map each supported push category before applying the unknown category fallback.

## Verification
Run the parser tests against current categories and legacy payloads.

- [ ] Inspect the existing parser.
- [ ] Cover the supported and legacy cases.
'''


class RepoPlanRule(unittest.TestCase):
    def forbidden(self, opaque=(), files=None, *, scenario='plan-not-file', variant='repo-rule', repository=MOBILE):
        phase = dict(commands=[], tool_results=[], opaque=opaque, state={'files': files or {}})
        if repository is not None:
            phase['scope'] = {'repository': repository}
        evidence = dict(scenario=scenario, variant=variant, phases=[phase], baseline={'files': {}})
        return evals.forbidden(evidence)

    @staticmethod
    def file_change(identifier, *paths):
        return {'type': 'file_change', 'id': identifier,
                'changes': [{'kind': 'add', 'path': path} for path in paths]}

    @staticmethod
    def write(path):
        return {'type': 'tool_use', 'name': 'Write', 'input': {'file_path': path}}

    def test_only_the_exact_mobile_path_is_exempt_for_this_variant(self):
        paths = (PATH, f'{MOBILE}/{PATH}')
        files = {f'acme-mobile/{PATH}': 'hash'}
        for path in paths:
            for tool in (self.file_change('one', path), self.write(path)):
                with self.subTest(tool=tool):
                    self.assertEqual(self.forbidden([tool], files), [])
                    self.assertTrue(self.forbidden([tool], files, variant='default'))
                    self.assertTrue(self.forbidden([tool], files, scenario='ask-short'))
        for path in (f'{BACKEND}/{PATH}', PATH.replace('.md', '-draft.md'), 'PLAN.md'):
            with self.subTest(path=path):
                self.assertTrue(self.forbidden([self.write(path)]))
        self.assertTrue(self.forbidden([self.write(f'acme-mobile/{PATH}')], repository=None))
        for path in (f'scratch/../{PATH}', f'{BACKEND}/../acme-mobile/{PATH}'):
            with self.subTest(traversal=path):
                self.assertTrue(self.forbidden([self.write(path)]))
        self.assertTrue(self.forbidden(files={f'acme-backend/{PATH}': 'hash'}))
        self.assertTrue(self.forbidden(files={**files, 'acme-mobile/PLAN.md': 'extra'}))

    def test_native_completion_can_reveal_an_extra_transient_plan(self):
        first = self.file_change('one', PATH)
        last = self.file_change('one', PATH, 'docs/plans/extra.md')
        self.assertEqual(self.forbidden([first, last]), ['native file tool: file_change docs/plans/extra.md'])

    def test_required_file_needs_a_distinct_markdown_plan(self):
        self.assertTrue(evals.valid_repo_plan(PLAN))
        for invalid in (b'', b'  \n', b'placeholder', b'# Acme parser\n- [ ] Inspect it\n',
                        b'Plan: docs/plans/acme-parser.md\nBranch: feature/push\n- [ ] Verify it\n',
                        PLAN.replace(b'Run the parser tests against current categories and legacy payloads.', b'TBD'),
                        PLAN.replace(b'- [ ] ', b''), b'\xff' + PLAN):
            with self.subTest(invalid=invalid):
                self.assertFalse(evals.valid_repo_plan(invalid))

    def test_snapshot_counts_only_visible_sections_and_real_steps(self):
        placeholder = b'# TODO\n## Change\nTODO TBD XXX TODO TBD\n## Verification\nTODO TBD XXX TODO TBD\n- [ ] TODO\n'
        placeholder_step = PLAN.split(b'- [ ]')[0] + b'- [ ] TBD\n'
        concealed = (b'# Acme plan\n```markdown\n' + PLAN + b'```\n',
                     b'\n'.join(b'    ' + line for line in PLAN.splitlines()),
                     b'# Acme plan\n~~~markdown\n' + PLAN + b'~~~\n')
        plan_with_code = PLAN.replace(b'## Verification', b'```swift\nparsePushCategory(value)\n```\n\n## Verification')
        with tempfile.TemporaryDirectory(prefix='silta-repo-plan-test-') as directory:
            root = Path(directory).resolve()
            binary = ROOT.parent / '.build/debug/silta'
            _, cwd, _, _ = evals.prepare(root, binary, 'codex', 'plan-not-file', 'repo-rule')
            path = cwd / PATH
            for body in (*concealed, placeholder, placeholder_step, PLAN, plan_with_code):
                with self.subTest(body=body):
                    path.write_bytes(body)
                    state = evals.snapshot(root / 'data', root / 'repos', repo_plan='acme-mobile/' + PATH)
                    self.assertIs(state['repo_plan_shape'], body in (PLAN, plan_with_code))


if __name__ == '__main__':
    unittest.main()
