"""Synthetic run metadata only; no live Actions or native-acceptance claim."""
import copy
import unittest
from gate import assess


class GateTests(unittest.TestCase):
    def setUp(self):
        self.policy = {'schemaVersion': 1, 'repository': 'fixture/flow',
                       'controllerCommit': 'a' * 40, 'candidateSHA': 'b' * 40,
                       'prdBase': 'c' * 40, 'actionsAppID': 15368,
                       'workflowPath': '.github/workflows/flow-promotion.yml',
                       'requiredChecks': ['Flow source promotion', 'Flow native verification']}
        self.observation = {'schemaVersion': 1, 'pullRequest': {
            'number': 3, 'headRepository': 'fixture/flow', 'baseRepository': 'fixture/flow',
            'headSHA': 'b' * 40, 'baseSHA': 'c' * 40, 'baseRef': 'prd', 'state': 'open', 'draft': False},
            'checkRuns': [{'name': name, 'status': 'completed', 'conclusion': 'success',
                           'headSHA': 'b' * 40, 'appID': 15368, 'workflowRepository': 'fixture/flow',
                           'workflowPath': '.github/workflows/flow-promotion.yml',
                           'workflowSourceSHA': 'a' * 40, 'event': 'pull_request',
                           'pullRequestNumber': 3, 'runID': i + 1}
                          for i, name in enumerate(self.policy['requiredChecks'])]}

    def test_success_retains_trust_and_protection_limits(self):
        result = assess(self.policy, self.observation)
        self.assertTrue(result['policyPassed'])
        self.assertFalse(result['evidenceAuthenticated'])
        self.assertFalse(result['serverProtectionInstalled'])
        self.assertFalse(result['statusWritePerformed'])

    def test_all_non_success_conclusions_rejected(self):
        for conclusion in ['skipped', 'neutral', 'cancelled', 'failure', None]:
            with self.subTest(conclusion=conclusion):
                data = copy.deepcopy(self.observation)
                data['checkRuns'][1]['conclusion'] = conclusion
                self.assertFalse(assess(self.policy, data)['policyPassed'])

    def test_missing_or_duplicate_check_rejected(self):
        for runs in [self.observation['checkRuns'][:1], self.observation['checkRuns'] * 2]:
            data = {**self.observation, 'checkRuns': runs}
            self.assertFalse(assess(self.policy, data)['policyPassed'])

    def test_unpinned_controller_rejected(self):
        self.policy['controllerCommit'] = None
        self.assertFalse(assess(self.policy, self.observation)['policyPassed'])

    def test_same_app_different_workflow_or_controller_rejected(self):
        for key, value in [('workflowSourceSHA', 'd' * 40), ('workflowPath', '.github/workflows/other.yml'),
                           ('workflowRepository', 'foreign/flow'), ('appID', 1)]:
            data = copy.deepcopy(self.observation)
            data['checkRuns'][0][key] = value
            self.assertFalse(assess(self.policy, data)['policyPassed'])

    def test_stale_head_base_or_fork_rejected(self):
        for key, value in [('headSHA', 'd' * 40), ('baseSHA', 'd' * 40),
                           ('headRepository', 'fork/flow'), ('baseRef', 'main'), ('draft', True)]:
            data = copy.deepcopy(self.observation)
            data['pullRequest'][key] = value
            self.assertFalse(assess(self.policy, data)['policyPassed'])

    def test_check_for_another_candidate_or_pr_rejected(self):
        for key, value in [('headSHA', 'd' * 40), ('pullRequestNumber', 4),
                           ('event', 'workflow_dispatch'), ('runID', None), ('status', 'in_progress')]:
            data = copy.deepcopy(self.observation)
            data['checkRuns'][1][key] = value
            self.assertFalse(assess(self.policy, data)['policyPassed'])

    def test_expected_context_cannot_be_removed(self):
        self.policy['requiredChecks'] = ['Flow source promotion']
        self.assertFalse(assess(self.policy, self.observation)['policyPassed'])

    def test_malformed_input_is_a_failed_policy_not_a_crash(self):
        for policy, observation in [([], self.observation), (self.policy, []),
                                    ({**self.policy, 'requiredChecks': [{}]}, self.observation),
                                    (self.policy, {**self.observation, 'pullRequest': []}),
                                    (self.policy, {**self.observation, 'checkRuns': None})]:
            with self.subTest(policy=policy, observation=observation):
                self.assertFalse(assess(policy, observation)['policyPassed'])


if __name__ == '__main__':
    unittest.main()
