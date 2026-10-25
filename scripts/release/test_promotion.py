import json
from pathlib import Path
import subprocess
import tempfile
import unittest

from promotion import commit, digest, export_public, git, prepare, tree, validate, verify_prepared


class PromotionTests(unittest.TestCase):
    """Synthetic repositories and logs only. These are NOT real release receipts."""

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='lzy040-test-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.repo = self.root / 'source'
        self.repo.mkdir()
        git(self.repo, 'init', '-b', 'main')
        (self.repo / 'public.txt').write_text('baseline')
        self.base = self.save('baseline')
        git(self.repo, 'branch', 'prd')
        git(self.repo, 'switch', '-c', 'dev')
        (self.repo / 'public.txt').write_text('quick edit')
        self.save('dev quick edit')
        (self.repo / 'public.txt').write_text('first feature')
        self.first = self.save('dev correction')
        (self.repo / 'private.txt').write_text('private test fixture')
        self.dev = self.save('next feature')
        self.evidence = self.root / 'evidence'
        self.artifact = self.root / 'artifact'
        self.evidence.mkdir()
        self.artifact.mkdir()
        (self.artifact / 'app.zip').write_bytes(b'synthetic app bytes')
        self.plan = {'schemaVersion': 2, 'product': 'flow', 'devRef': 'refs/heads/dev',
                     'prdRef': 'refs/heads/prd', 'devCommit': self.dev, 'prdBase': self.base,
                     'features': [{'devCheckpoint': self.first, 'message': 'Feature one'},
                                  {'devCheckpoint': self.dev, 'message': 'Feature two'}]}
        roles = ['source', 'build', 'tests', 'signing', 'installation', 'functionalRun']
        evidence = {}
        for role in roles:
            data = ('SYNTHETIC TEST EVIDENCE ' + role).encode()
            (self.evidence / (role + '.log')).write_bytes(data)
            evidence[role] = {'path': role + '.log', 'sha256': digest(data), 'result': 'pass'}
        self.receipt = {'schemaVersion': 2, 'product': 'flow', 'devCommit': self.dev,
                        'prdBase': self.base, 'devTree': tree(self.repo, self.dev),
                        'kind': 'native', 'observation': 'actual', 'evidence': evidence,
                        'holdsPreserved': True, 'privateContentPreserved': True,
                        'singleWriterConfirmed': True, 'schedulesPreserved': True,
                        'artifacts': [{'path': 'app.zip', 'sha256': digest(b'synthetic app bytes')}]}
        self.output = self.root / 'candidate-output'

    def save(self, message):
        git(self.repo, 'add', '.')
        git(self.repo, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid',
            'commit', '-m', message)
        return commit(self.repo, 'HEAD')

    def args(self):
        return self.repo, self.plan, self.receipt, self.evidence, self.artifact

    def test_curated_two_feature_commits_and_source_untouched(self):
        before = git(self.repo, 'show-ref')
        head = commit(self.repo, 'HEAD')
        result = prepare(*self.args(), self.output)
        self.assertEqual(git(self.repo, 'show-ref'), before)
        self.assertEqual(commit(self.repo, 'HEAD'), head)
        self.assertEqual(git(self.repo, 'status', '--porcelain'), '')
        self.assertEqual(len(result['featureCommits']), 2)
        self.assertNotEqual(result['candidate'], self.dev)
        self.assertEqual(result['candidateTree'], tree(self.repo, self.dev))
        self.assertFalse(result['deploymentPerformed'])
        self.assertFalse(result['serverProtectionInstalled'])
        self.assertEqual(verify_prepared(*self.args(), self.output)['featureCommits'], 2)

    def test_prd_advanced(self):
        git(self.repo, 'update-ref', 'refs/heads/prd', self.first)
        with self.assertRaisesRegex(ValueError, 'prd advanced'):
            prepare(*self.args(), self.output)
        self.assertFalse(self.output.exists())

    def test_later_dev_work_is_allowed_after_review(self):
        (self.repo / 'unfinished.txt').write_text('next unpublished feature')
        self.save('later dev')
        prepare(*self.args(), self.output)
        self.assertEqual(verify_prepared(*self.args(), self.output)['featureCommits'], 2)

    def test_checkpoint_outside_dev(self):
        self.plan['features'][0]['devCheckpoint'] = 'f' * 40
        with self.assertRaises((ValueError, subprocess.CalledProcessError)):
            prepare(*self.args(), self.output)

    def test_incomplete_feature_plan(self):
        self.plan['features'] = self.plan['features'][:1]
        with self.assertRaisesRegex(ValueError, 'Last feature'):
            prepare(*self.args(), self.output)

    def test_checkpoint_order(self):
        self.plan['features'] = list(reversed(self.plan['features']))
        with self.assertRaisesRegex(ValueError, 'out of order'):
            prepare(*self.args(), self.output)

    def test_artifact_change(self):
        (self.artifact / 'app.zip').write_bytes(b'different')
        with self.assertRaisesRegex(ValueError, 'Artifact bytes changed'):
            prepare(*self.args(), self.output)

    def test_unlisted_artifact_rejected(self):
        (self.artifact / 'unexpected.zip').write_bytes(b'unreviewed')
        with self.assertRaisesRegex(ValueError, 'complete file set'):
            prepare(*self.args(), self.output)

    def test_evidence_change(self):
        (self.evidence / 'installation.log').write_bytes(b'changed')
        with self.assertRaisesRegex(ValueError, 'Evidence bytes changed'):
            prepare(*self.args(), self.output)

    def test_web_evidence_cannot_replace_native(self):
        self.receipt['kind'] = 'web'
        with self.assertRaisesRegex(ValueError, 'native/web'):
            prepare(*self.args(), self.output)

    def test_native_installation_evidence_required(self):
        del self.receipt['evidence']['installation']
        with self.assertRaisesRegex(ValueError, 'passing evidence: installation'):
            prepare(*self.args(), self.output)

    def test_preservation_checks(self):
        for key in ['holdsPreserved', 'singleWriterConfirmed', 'privateContentPreserved', 'schedulesPreserved']:
            with self.subTest(key=key):
                self.receipt[key] = False
                with self.assertRaisesRegex(ValueError, 'Preservation evidence'):
                    validate(*self.args())
                self.receipt[key] = True

    def test_simulation_receipt(self):
        self.receipt['observation'] = 'simulation'
        with self.assertRaisesRegex(ValueError, 'simulated'):
            prepare(*self.args(), self.output)

    def test_existing_output_preserved(self):
        self.output.mkdir()
        (self.output / 'keep').write_text('preserve')
        with self.assertRaisesRegex(ValueError, 'already exists'):
            prepare(*self.args(), self.output)
        self.assertEqual((self.output / 'keep').read_text(), 'preserve')

    def test_source_output_rejected(self):
        with self.assertRaisesRegex(ValueError, 'outside source'):
            prepare(*self.args(), self.repo / 'new-output')

    def test_web_requires_browser_and_served_bytes(self):
        self.plan['product'] = self.receipt['product'] = 'site'
        self.receipt['kind'] = 'web'
        with self.assertRaisesRegex(ValueError, 'passing evidence: servedBytes'):
            validate(*self.args())
        for role in ['servedBytes', 'browser', 'analyticsExcluded']:
            data = ('SYNTHETIC ' + role).encode()
            (self.evidence / (role + '.log')).write_bytes(data)
            self.receipt['evidence'][role] = {'path': role + '.log', 'sha256': digest(data), 'result': 'pass'}
        validate(*self.args())

    def test_symlink_artifact_rejected(self):
        (self.artifact / 'app.zip').unlink()
        (self.artifact / 'app.zip').symlink_to(self.evidence / 'source.log')
        with self.assertRaisesRegex(ValueError, 'Symlink'):
            prepare(*self.args(), self.output)

    def test_candidate_ref_tampering_rejected(self):
        prepare(*self.args(), self.output)
        git(self.output / 'candidate.git', 'update-ref', 'refs/heads/candidate', self.base)
        with self.assertRaisesRegex(ValueError, 'ref changed'):
            verify_prepared(*self.args(), self.output)

    def test_plan_change_rejected_after_prepare(self):
        prepare(*self.args(), self.output)
        self.plan['features'][0]['message'] = 'changed'
        with self.assertRaisesRegex(ValueError, 'Plan changed'):
            verify_prepared(*self.args(), self.output)

    def test_public_export_exact_allowlist_without_history(self):
        dest = self.root / 'public-export'
        result = export_public(self.repo, self.dev, ['public.txt'], dest)
        self.assertEqual([p.name for p in dest.iterdir()], ['public.txt'])
        self.assertEqual((dest / 'public.txt').read_text(), 'first feature')
        self.assertFalse(result['historyExported'])
        self.assertFalse(result['pushPerformed'])

    def test_export_path_traversal_and_git_metadata_rejected(self):
        for path in ['../private.txt', '/tmp/file', '.git/config', 'a/../b', './public.txt']:
            with self.subTest(path=path), self.assertRaises(ValueError):
                export_public(self.repo, self.dev, [path], self.root / 'bad-export')

    def test_export_symlink_rejected(self):
        (self.repo / 'link').symlink_to('private.txt')
        sha = self.save('symlink fixture')
        with self.assertRaisesRegex(ValueError, 'Symlink/submodule'):
            export_public(self.repo, sha, ['link'], self.root / 'bad-export')

    def test_cli_validation(self):
        plan = self.root / 'plan.json'
        receipt = self.root / 'receipt.json'
        plan.write_text(json.dumps(self.plan))
        receipt.write_text(json.dumps(self.receipt))
        process = subprocess.run(['python3', str(Path(__file__).with_name('promotion.py')), 'prepare',
                                  '--repo', str(self.repo), '--plan', str(plan), '--receipt', str(receipt),
                                  '--evidence-root', str(self.evidence), '--artifact-root', str(self.artifact),
                                  '--output', str(self.output)], capture_output=True, text=True)
        self.assertEqual(process.returncode, 0, process.stderr)
        self.assertFalse(json.loads(process.stdout)['deploymentPerformed'])


if __name__ == '__main__':
    unittest.main()
