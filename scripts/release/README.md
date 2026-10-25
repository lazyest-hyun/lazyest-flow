# Offline Flow release checks

These tools prepare and check local promotion candidates. They do not install an
app, change macOS settings, contact GitHub, emit check statuses, change protection,
push refs, or deploy. No credential or runner setup is required.

Run from the repository root:

```sh
python3 -B -m unittest discover -s scripts/release -p 'test_*.py' -v
```

`promotion.py` preserves the existing local release tool's schemaVersion 2.
Use `validate`, `prepare`, then `verify` with an exact dev commit, current prd base,
ordered feature checkpoints, actual native evidence, and a complete artifact
manifest. Each prepared feature commit has its checkpoint tree; the last tree
must equal the reviewed dev tree. Source refs and work files remain unchanged.
Use a fresh output directory. `export` copies only explicitly reviewed paths and
never exports private Git history. See `python3 scripts/release/promotion.py --help`
for its arguments.

`gate.py` checks independently collected PR and check-run metadata. It binds the
candidate and base SHA, repository, PR number, exact success conclusions, check
App, workflow path, controller source SHA, event and run identity. Missing,
duplicate, skipped, neutral, stale or differently sourced checks fail. An App ID
and a familiar check name alone do not identify a trusted controller.

```sh
python3 scripts/release/gate.py --policy /absolute/policy.json \
  --observation /absolute/independently-read-metadata.json
```

The normalized observation has `schemaVersion: 1`, a `pullRequest` object and
`checkRuns` array. The exact field names are shown in `test_gate.py`; its data are
synthetic fixtures, not release receipts. A policy must pin `controllerCommit`,
`candidateSHA` and `prdBase`; missing pins are rejected. The controller workflow
and authenticated metadata adapter are separate work and are not installed by
these scripts. Passing operator-supplied JSON does not authenticate that JSON.
Outputs retain `evidenceAuthenticated: false`, `serverProtectionInstalled: false`
and `nativeAcceptanceVerified: false`.

The final live readiness job must run even after a dependency fails and accept
only explicit success from every prerequisite. Configuring a status-check name
does not install this logic. Administrator enforcement and the public/private
repository choice require their own actual configuration and readback. Local
tests do not replace mandatory native security confirmation or actual app usage.
