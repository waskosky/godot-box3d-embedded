# Contributor and Agent Guidance

## Downstream baseline

- `main` is this fork's reviewed downstream baseline; `integration/next` carries advancing experiments. Promote validated snapshots without rewriting shared history and carry baseline fixes/documentation into the integration feed.
- Keep the fork README explicit about upstream attribution, static embedding, worker-main motivation, host responsibilities, and the limits of the recorded validation.
- Validate a new static host module/template with the existing browser physics smoke scene. Archive-only checks and ordinary dynamic-extension CI do not qualify the static profile.
- Use the manual static Web workflow for the embedded profile. Keep its build receipt and actual browser results together; compare page responsiveness and physics worker counts independently when investigating performance.
- Keep the example host module generic. Private consumer code, identifiers, and deployment configuration do not belong in public changes.
- Native engine work belongs in `https://github.com/waskosky/box3d.git`. Keep `.gitmodules`, `dependencies.lock`, validation and package receipts on that fork with a tested immutable commit. `erincatto/box3d` is an attribution/sync source, not the production dependency or a release gate; do not revert this policy without explicit user direction.
- Maintain and validate needed native fixes in the engine fork without waiting for upstream acceptance. Review upstream updates deliberately and preserve downstream fixes. CMake and SCons compile the same pinned native source directly; do not reintroduce adapter-side source overlays.
- Keep the CCD response regression in the native fork and reuse it here. Never drop the correction during a dependency update or qualify an old static template as fixed; relink and test matching artifacts.

## Efficient development and validation

- Start each batch with a bounded defect, missing behavior or measured bottleneck and a clear completion condition. Use a small alternating before/after comparison; stop when it supports the decision. If shared-host noise obscures the result, record uncertainty and defer rather than extending the benchmark matrix.
- During iteration, build incrementally and run affected regressions plus nearby lifecycle checks. Use `scripts/run_headless_tests.sh NAME_test.gd ...`; add `--ccd` when native CCD is relevant. No arguments retain the full suite and native CCD controls. Never bypass the backend activation gate or use stale binaries.
- Review ownership transitions (removal, transfer and destruction), then run the combined physics smoke before expensive qualification. Keep commits focused locally, but push the settled batch together and qualify one candidate instead of launching broad matrices after each edit. Use sanitizers when memory ownership or callback lifetime warrants them; retain broader platform/browser qualification at integration and release checkpoints.
- Rebuild only when runtime or build inputs change. Reuse a matching static archive for browser/harness-only checks with the manual workflow's `reuse_run_id` input. Documentation-only changes do not need engine tests. A changed static binary still requires matching browser validation.
- Validate these workflow helpers with `python3 -m unittest discover -s scripts/tests` plus shell/workflow syntax checks; they do not need an engine build. Use one narrow archive replay when changing hosted browser wiring.
- For environment-specific failures, first compare exact tool/browser versions and test the unchanged artifact. Retry only the relevant failed checks; after one runner-capacity retry, record the gap and defer. Preserve deliberate manual/cache-producing runs; ordinary superseded branch/PR runs may be cancelled. Avoid competing compilation during timing measurements.
- Keep one concise qualification record linking source, artifact identity, environment, results and remaining limits. Do not duplicate historical evidence or treat old artifacts as qualification for new runtime code. Device testing may remain explicitly deferred.
- Prefer the existing clean integration checkout and build/test commands over a new worktree or helper per experiment. Keep `main` and `integration/next` as the long-lived branches. After promotion, retire incorporated task branches with no open PR, preserving a recoverable ref inventory/bundle; do not merge diagnostic or stale experiments just to clean up the branch list. Preserve dirty worktrees, evidence and useful build caches.

## Upstream pull requests

- Base every upstream pull request directly on the current `bearlikelion/godot-box3d` `main` branch. Do not use `integration/next` as an upstream pull request base.
- Keep each pull request independent and focused on one coherent physics behavior, platform capability, or supporting infrastructure change.
- Include focused regression coverage for the behavior being changed. Avoid unrelated test expansion and keep validation proportional to the change.
- Default to at most 10 simultaneously open pull requests authored by us (`waskosky`) against `bearlikelion/godot-box3d`, counting drafts. Check the live count before publishing; do not open another when 10 or more are already open without a new explicit user exception. This replaces earlier blanket permission to exceed numeric caps. Leave existing over-cap PRs intact; do not close useful work just to meet the limit.
- Upstream PR work is paused at the user's request as of 2026-12-05. Do not prepare, refresh, publish or comment on PRs until the user explicitly resumes the relevant work. Falling below the cap does not automatically resume work.
- Record possible future contributions, existing evidence and blockers in [the upstream PR backlog](docs/upstream-pr-backlog.md). A backlog entry is not authorization to implement or submit it; keep downstream development and qualification separate from upstream submission work.
- Deliver larger efforts as a small sequence of independently reviewable changes instead of one broad combined diff.
- Treat `integration/next` as the downstream experiment and validation feed. It may combine validated work, but its unrelated history must not leak into upstream pull requests.
- Before publishing, start from the latest upstream `main`, inspect the complete diff, and run the most relevant local checks.
- Ordinary upstream Web support should use official Godot templates and the existing CMake build where practical.
- Keep static embedding, host patches, custom template production, and extended browser qualification downstream unless the maintainer requests them.
- Do not identify private consumers or expose their code, repository names, deployment details, or links in public changes and discussions.
