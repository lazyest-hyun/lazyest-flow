"""Local release preparation. No network, pushes, deployment, or source-ref writes.

Receipts and plans are operator-supplied evidence, not authorization or protection.
Only new, isolated output directories may be written.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import subprocess


def require(ok, message):
    if not ok:
        raise ValueError(message)


def git(repo, *args, binary=False, data=None):
    result = subprocess.run(
        ['git', '--no-replace-objects', '-c', 'core.hooksPath=/dev/null', '-c', 'protocol.file.allow=always',
         '-C', str(repo), *args], input=data, stdout=subprocess.PIPE,
        stderr=subprocess.PIPE, check=True,
        env={k: v for k, v in os.environ.items() if not k.startswith('GIT_')})
    return result.stdout if binary else result.stdout.decode().strip()


def digest(data):
    return hashlib.sha256(data).hexdigest()


def exact_sha(value):
    return isinstance(value, str) and re.fullmatch('[0-9a-f]{40}', value) is not None


def commit(repo, ref):
    require(isinstance(ref, str) and not ref.startswith('-'), 'Invalid Git reference')
    return git(repo, 'rev-parse', '--verify', ref + '^{commit}')


def tree(repo, sha):
    return git(repo, 'rev-parse', sha + '^{tree}')


def ancestor(repo, first, last):
    return git(repo, 'merge-base', first, last) == first


def safe_path(value):
    require(isinstance(value, str) and value and '\\' not in value and '\x00' not in value,
            'Invalid file path')
    path = PurePosixPath(value)
    require(not path.is_absolute() and all(x not in ('', '.', '..') for x in value.split('/')),
            'Unsafe file path')
    require(all(x.casefold() != '.git' for x in path.parts), 'Git metadata is excluded')
    return value


def read_regular(root, name):
    name = safe_path(name)
    root = Path(root).resolve()
    current = root
    for part in PurePosixPath(name).parts:
        current = current / part
        require(not current.is_symlink(), 'Symlink evidence/artifact rejected')
    require(current.is_file(), 'Missing file: ' + name)
    return current.read_bytes()


def new_output(output, protected):
    output = Path(output).absolute()
    require(not output.exists(), 'Output already exists; never overwrite a prior candidate')
    for root in protected:
        require(not output.resolve().is_relative_to(Path(root).resolve()),
                'Output must be outside source/evidence/artifact directories')
    return output


def validate(repo, plan, receipt, evidence_root, artifact_root):
    require(plan.get('schemaVersion') == 2 and receipt.get('schemaVersion') == 2,
            'Expected schemaVersion 2')
    for key in ('devCommit', 'prdBase'):
        require(exact_sha(plan.get(key)), 'Exact SHA required: ' + key)
        require(receipt.get(key) == plan[key], 'Receipt SHA mismatch: ' + key)
    # refs are read locally only: freshness against GitHub is a separate preflight.
    require(plan.get('devRef', '').startswith('refs/') and plan.get('prdRef', '').startswith('refs/'),
            'Use full local or remote-tracking refs')
    require(commit(repo, plan['prdRef']) == plan['prdBase'], 'prd advanced; rebuild candidate')
    require(ancestor(repo, plan['devCommit'], commit(repo, plan['devRef'])),
            'Reviewed commit is outside dev')
    require(receipt.get('devTree') == tree(repo, plan['devCommit']), 'Reviewed tree mismatch')
    require(receipt.get('product') == plan.get('product') and plan.get('product') in
            ('flow', 'cleaner', 'setup', 'work', 'site', 'desk', 'workspace', 'yoyak'),
            'Unknown or mismatched product')
    features = plan.get('features')
    require(isinstance(features, list) and features, 'Feature checkpoints required')
    previous = None
    for feature in features:
        sha, message = feature.get('devCheckpoint'), feature.get('message')
        require(exact_sha(sha) and ancestor(repo, sha, plan['devCommit']),
                'Feature checkpoint must be on reviewed dev history')
        require(isinstance(message, str) and message.strip() and '\x00' not in message,
                'Feature commit message required')
        if previous:
            require(previous != sha and ancestor(repo, previous, sha), 'Feature checkpoints out of order')
        previous = sha
    require(previous == plan['devCommit'], 'Last feature must end at reviewed dev SHA')
    for key in ('holdsPreserved', 'privateContentPreserved', 'singleWriterConfirmed', 'schedulesPreserved'):
        require(receipt.get(key) is True, 'Preservation evidence missing: ' + key)
    require(receipt.get('observation') == 'actual', 'Fixture or simulated receipt is not release evidence')
    kind = receipt.get('kind')
    require(kind in ('native', 'web'), 'Unknown evidence kind')
    require(kind == ('web' if plan['product'] in ('site', 'desk') else 'native'),
            'Product requires matching native/web evidence')
    required = ['source', 'build', 'tests'] + (
        ['servedBytes', 'browser', 'analyticsExcluded'] if kind == 'web' else
        ['signing', 'installation', 'functionalRun'])
    for role in required:
        evidence = receipt.get('evidence', {}).get(role, {})
        require(evidence.get('result') == 'pass', 'Missing passing evidence: ' + role)
        require(digest(read_regular(evidence_root, evidence.get('path'))) == evidence.get('sha256'),
                'Evidence bytes changed: ' + role)
    manifest = receipt.get('artifacts')
    require(isinstance(manifest, list) and manifest, 'Artifact manifest required')
    seen = set()
    for artifact in manifest:
        path = safe_path(artifact.get('path'))
        require(path not in seen, 'Duplicate artifact path')
        seen.add(path)
        require(digest(read_regular(artifact_root, path)) == artifact.get('sha256'),
                'Artifact bytes changed: ' + path)
    actual_files = set()
    for path in Path(artifact_root).resolve().rglob('*'):
        require(not path.is_symlink(), 'Symlink in artifact directory rejected')
        if path.is_file():
            actual_files.add(path.relative_to(Path(artifact_root).resolve()).as_posix())
    require(actual_files == seen, 'Artifact manifest is not the complete file set')
    return {'devTree': tree(repo, plan['devCommit']),
            'localDevTip': commit(repo, plan['devRef']), 'localPrdTip': commit(repo, plan['prdRef'])}


def prepare(repo, plan, receipt, evidence_root, artifact_root, output):
    baseline = validate(repo, plan, receipt, evidence_root, artifact_root)
    output = new_output(output, [repo, evidence_root, artifact_root])
    # mkdir owns this directory. A failed candidate is preserved for diagnosis.
    output.mkdir(parents=False, mode=0o700)
    target = output / 'candidate.git'
    git(output, 'init', '--bare', str(target))
    for sha in dict.fromkeys([plan['prdBase'], plan['devCommit']]):
        git(target, 'fetch', '--no-tags', '--no-write-fetch-head', str(Path(repo).resolve()), sha)
    parent = plan['prdBase']
    commits = []
    for feature in plan['features']:
        feature_tree = tree(target, feature['devCheckpoint'])
        require(feature_tree != tree(target, parent), 'Feature produces an empty commit')
        parent = git(target, '-c', 'user.name=Lazyest local promotion', '-c',
                     'user.email=local-promotion@example.invalid', 'commit-tree', feature_tree,
                     '-p', parent, data=(feature['message'].strip() + '\n').encode())
        commits.append({'commit': parent, 'devCheckpoint': feature['devCheckpoint'],
                        'message': feature['message']})
    require(tree(target, parent) == baseline['devTree'], 'Candidate tree differs from reviewed dev')
    # Detect concurrent source ref advancement before returning even a local candidate.
    again = validate(repo, plan, receipt, evidence_root, artifact_root)
    require(again == baseline, 'Source refs changed during preparation; retry after reconciliation')
    git(target, 'update-ref', 'refs/heads/candidate', parent)
    result = {'schemaVersion': 2, 'product': plan['product'], 'candidate': parent,
              'devCommit': plan['devCommit'], 'prdBase': plan['prdBase'],
              'candidateTree': baseline['devTree'], 'featureCommits': commits,
              'planSHA256': digest(json.dumps(plan, sort_keys=True).encode()),
              'receiptSHA256': digest(json.dumps(receipt, sort_keys=True).encode()),
              'localRefsOnly': True, 'remoteFreshnessVerified': False,
              'evidenceAuthenticated': False, 'serverProtectionInstalled': False,
              'deploymentPerformed': False, 'sourceRefsChanged': False}
    (output / 'result.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
    return result


def export_public(repo, sha, allowlist, output):
    require(exact_sha(sha) and commit(repo, sha) == sha, 'Exact export commit required')
    require(isinstance(allowlist, list) and allowlist, 'Exact public file allowlist required')
    require(len(allowlist) == len(set(allowlist)), 'Duplicate public path')
    entries = {}
    for entry in git(repo, 'ls-tree', '-rz', sha, binary=True).split(b'\0'):
        if not entry:
            continue
        meta, path = entry.split(b'\t', 1)
        mode, kind, oid = meta.decode().split()
        entries[path.decode()] = (mode, kind, oid)
    chosen = []
    for name in allowlist:
        safe_path(name)
        require(name in entries, 'Public path missing from commit: ' + name)
        mode, kind, oid = entries[name]
        require(kind == 'blob' and mode in ('100644', '100755'), 'Symlink/submodule export rejected')
        chosen.append((name, mode, git(repo, 'cat-file', 'blob', oid, binary=True)))
    require(len({p.casefold() for p in allowlist}) == len(allowlist), 'Case-colliding public paths')
    output = new_output(output, [repo])
    output.mkdir(parents=False, mode=0o700)
    records = []
    for name, mode, data in chosen:
        path = output / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        path.chmod(0o755 if mode == '100755' else 0o644)
        records.append({'path': name, 'gitMode': mode, 'sha256': digest(data)})
    # Manifest is returned to stdout, not inserted into the public directory.
    return {'sourceCommit': sha, 'sourceTree': tree(repo, sha), 'files': records,
            'approvalVerified': False, 'historyExported': False, 'pushPerformed': False}


def verify_prepared(repo, plan, receipt, evidence_root, artifact_root, output):
    baseline = validate(repo, plan, receipt, evidence_root, artifact_root)
    target = Path(output) / 'candidate.git'
    result = json.loads((Path(output) / 'result.json').read_text())
    candidate = commit(target, 'refs/heads/candidate')
    require(candidate == result['candidate'], 'Prepared candidate ref changed')
    require(result['planSHA256'] == digest(json.dumps(plan, sort_keys=True).encode()), 'Plan changed')
    require(result['receiptSHA256'] == digest(json.dumps(receipt, sort_keys=True).encode()), 'Receipt changed')
    require(tree(target, candidate) == baseline['devTree'], 'Candidate tree changed')
    chain = git(target, 'rev-list', '--reverse', '--first-parent', plan['prdBase'] + '..' + candidate).splitlines()
    require(len(chain) == len(plan['features']), 'Feature commit count mismatch')
    previous = plan['prdBase']
    for sha, feature in zip(chain, plan['features']):
        require(git(target, 'show', '-s', '--format=%P', sha) == previous, 'Candidate parent mismatch')
        require(tree(target, sha) == tree(repo, feature['devCheckpoint']), 'Feature tree mismatch')
        require(git(target, 'show', '-s', '--format=%B', sha) == feature['message'].strip(),
                'Feature message mismatch')
        previous = sha
    return {'verifiedLocalCandidate': candidate, 'featureCommits': len(chain),
            'remoteFreshnessVerified': False, 'evidenceAuthenticated': False,
            'serverProtectionInstalled': False, 'deploymentPerformed': False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=['validate', 'prepare', 'verify', 'export'])
    parser.add_argument('--repo', required=True)
    parser.add_argument('--plan')
    parser.add_argument('--receipt')
    parser.add_argument('--evidence-root')
    parser.add_argument('--artifact-root')
    parser.add_argument('--output')
    parser.add_argument('--commit')
    parser.add_argument('--allowlist')
    args = parser.parse_args()
    if args.command == 'export':
        require(args.commit and args.allowlist and args.output, 'Export needs commit, allowlist, output')
        result = export_public(args.repo, args.commit, json.loads(Path(args.allowlist).read_text()), args.output)
    else:
        require(all([args.plan, args.receipt, args.evidence_root, args.artifact_root]),
                'Validation needs plan, receipt, evidence-root, artifact-root')
        values = [args.repo, json.loads(Path(args.plan).read_text()),
                  json.loads(Path(args.receipt).read_text()), args.evidence_root, args.artifact_root]
        if args.command in ('prepare', 'verify'):
            require(args.output, 'Prepare/verify needs output directory')
            result = (prepare if args.command == 'prepare' else verify_prepared)(*values, args.output)
        else:
            result = validate(*values)
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error))
