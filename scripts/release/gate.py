#!/usr/bin/env python3
"""Offline promotion evidence policy; never emits statuses or changes GitHub.

Inputs must be independently captured through the existing authenticated reader.
Passing this policy does not authenticate operator-supplied JSON or install branch
protection. It deliberately rejects an unpinned controller, missing jobs and skips.
"""
import argparse
import json
from pathlib import Path
import re


def exact_sha(value):
    return isinstance(value, str) and re.fullmatch(r'[0-9a-f]{40}', value) is not None


def assess(policy, observation):
    failures = []

    def check(ok, reason):
        if not ok:
            failures.append(reason)

    if not isinstance(policy, dict) or not isinstance(observation, dict):
        return {'policyPassed': False, 'failures': ['input-object-required'],
                'evidenceAuthenticated': False, 'serverProtectionInstalled': False,
                'nativeAcceptanceVerified': False, 'statusWritePerformed': False,
                'deploymentPerformed': False}

    check(policy.get('schemaVersion') == 1 and observation.get('schemaVersion') == 1, 'schema-version')
    repo = policy.get('repository')
    check(isinstance(repo, str) and re.fullmatch(r'[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+', repo) is not None, 'repository')
    control = policy.get('controllerCommit')
    check(exact_sha(control), 'controller-not-pinned')
    check(isinstance(policy.get('workflowPath'), str) and policy['workflowPath'].startswith('.github/workflows/'), 'workflow-path')
    app = policy.get('actionsAppID')
    check(type(app) is int and app > 0, 'expected-check-app')
    head, base = policy.get('candidateSHA'), policy.get('prdBase')
    check(exact_sha(head) and exact_sha(base), 'candidate-base-not-pinned')
    pr = observation.get('pullRequest', {})
    if not isinstance(pr, dict):
        failures.append('pull-request-object-required')
        pr = {}
    check(type(pr.get('number')) is int and pr['number'] > 0, 'pull-request-number')
    check(pr.get('headRepository') == repo and pr.get('baseRepository') == repo, 'foreign-repository')
    check(pr.get('baseRef') == 'prd', 'wrong-base-branch')
    check(pr.get('headSHA') == head and pr.get('baseSHA') == base, 'stale-pr-head-or-base')
    check(pr.get('state') == 'open' and pr.get('draft') is False, 'pr-not-ready')
    required = policy.get('requiredChecks')
    valid_required = isinstance(required, list) and all(isinstance(v, str) for v in required)
    check(valid_required and len(required) == 2
          and set(required) == {'Flow source promotion', 'Flow native verification'}, 'required-check-set')
    runs = observation.get('checkRuns', [])
    check(isinstance(runs, list), 'check-runs')
    if valid_required and isinstance(runs, list):
        for name in required:
            matches = [r for r in runs if isinstance(r, dict) and r.get('name') == name]
            check(len(matches) == 1, 'missing-or-duplicate-check:' + str(name))
            if len(matches) != 1:
                continue
            run = matches[0]
            check(run.get('status') == 'completed' and run.get('conclusion') == 'success', 'non-success:' + name)
            check(run.get('headSHA') == head, 'wrong-check-head:' + name)
            check(run.get('appID') == app, 'wrong-check-app:' + name)
            # Same Actions App and check name alone do not bind the workflow.
            check(run.get('workflowRepository') == repo, 'wrong-workflow-repository:' + name)
            check(run.get('workflowPath') == policy.get('workflowPath'), 'wrong-workflow-path:' + name)
            check(run.get('workflowSourceSHA') == control and exact_sha(run.get('workflowSourceSHA')),
                  'wrong-controller-source:' + name)
            check(run.get('event') == 'pull_request' and run.get('pullRequestNumber') == pr.get('number'),
                  'wrong-event-or-pr:' + name)
            check(type(run.get('runID')) is int and run['runID'] > 0, 'missing-run-id:' + name)
    return {'policyPassed': not failures, 'failures': failures, 'evidenceAuthenticated': False,
            'serverProtectionInstalled': False, 'nativeAcceptanceVerified': False,
            'statusWritePerformed': False, 'deploymentPerformed': False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--policy', type=Path, required=True)
    parser.add_argument('--observation', type=Path, required=True)
    args = parser.parse_args()
    result = assess(json.loads(args.policy.read_text()), json.loads(args.observation.read_text()))
    print(json.dumps(result, indent=2))
    raise SystemExit(0 if result['policyPassed'] else 1)


if __name__ == '__main__':
    main()
