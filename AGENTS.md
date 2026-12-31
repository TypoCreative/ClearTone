# ClearTone

Use [GitHub Issues](https://github.com/TypoCreative/ClearTone/issues) as the
source of truth for this project's backlog and status. Keep work in the current
chat. The checklists in `docs/plan/` provide historical context.

## Before starting a fix

- Check the open issues in `TypoCreative/ClearTone`. If the user names an issue,
  read it and its comments first. Otherwise search by symptom and component,
  including closed issues, to find previous fixes and avoid duplicates.
- Reuse the matching issue. If the requested work has no issue, create one
  before editing with the observed behavior, evidence, and acceptance criteria.
  Keep private data and credentials out of this public repository.
- Work on the requested scope. When asked to pick work, choose from open
  GitHub issues and prioritize user impact.

## Commits and issue updates

- Verify and commit each issue's fix separately as it is finished. Include only
  relevant paths, preserving unrelated staged changes. Use `Refs #N` for partial
  work and `Fixes #N` for a complete fix.
- After each commit, update every linked GitHub issue with the commit SHA,
  what changed, checks run, and any remaining work. Identify local-only commits
  clearly. Do not push or publish a release without authorization.
- Once the work is verified and committed, post the outcome and any testing
  limits, then close the GitHub issue as completed immediately, even when the
  commit is local. Do not wait for a push or merge. Combine the outcome with
  the final commit update when possible. Keep incomplete or blocked issues
  open and document what remains. Verify the issue state on GitHub and link
  the issue in the handoff.
- If GitHub is unavailable, report which checks or updates are pending and
  reconcile them when access returns. Do not claim an update succeeded without
  checking it.
