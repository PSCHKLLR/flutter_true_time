# Issue workflow

1. Review open issues and pull requests. Take the highest-priority actionable
   issue first, using P0 through P3 in that order. For equal priorities,
   address dependencies and prioritize the issue with the greater user impact.
   Check for an existing PR or active implementation before starting.
2. Read the issue, its implementation plan, and the affected specification
   against current `trunk`. Confirm the acceptance criteria and post review
   findings, plan adjustments, and blockers as comments on the issue.
3. Create a dedicated branch from updated `origin/trunk`, using a clean checkout or
   isolated workspace when local changes are present. Implement and review
   the change, run focused and applicable full tests, and comment on the
   issue with the results and any unverified cases.
4. Open a PR targeting `trunk` with the issue link, scope, and validation.
   Use `Refs #<issue>` and verify the issue status after merging. Closing
   keywords only apply to PRs targeting the default branch.
5. Check the workflows for the current PR commit. If GitHub cancels a run
   because a runner was unavailable or never assigned, or an identified
   infrastructure failure interrupts it, retry the affected job or run and
   record the reason and result on the issue. If cancellation was caused by
   a newer commit, follow the newer run. Diagnose code and test failures and
   push a fix before rechecking. Record persistent infrastructure blockers
   and move on to the next actionable issue while they are unresolved.
6. Merge when all required checks pass on the current commit and branch
   protection and review requirements are satisfied. Verify the merge and
   issue state, and comment on the issue with the PR and final check results.
   Continue with the next actionable issue within the current session budget.

Reserve `main` for releases. Follow the [publishing procedure](PUBLISHING.md)
to include all of `trunk` or selected commits in the next version.
