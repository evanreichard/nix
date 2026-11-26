---
name: pr-review
description: Review a proposed diff for merge blockers or verify an accepted fix. Use for a read-only code or PR review, including delegated reviews.
---

# PR Review

Decide whether the proposed change is fit to merge for its stated purpose. A clean review is a complete result. Work read-only.

1. Read the brief and applicable project guidance. Identify the relevant contracts and who owns them. A blind review is independent of prior verdicts, not independent of requirements.
   **Compatibility Baseline:** Review the PR as one change against its merge target. Block compatibility code whose sole purpose is upgrading from an unsupported intermediate PR state; revise the branch-only change in place. When claiming compatibility is required, name the supported contract, release, or designated deployment that needs it. Report breaks to that baseline; an explicitly accepted break is not a blocker.
2. For each candidate blocker, answer three questions:
   - **What expectation is broken, and why does it apply?** Cite a requirement, supported public contract, or correctness or security invariant. A preference, test fixture, or possible enhancement alone is not a contract.
   - **How does this change break it?** Identify a realistic trigger, the relevant lines, and the failing path. A focused reproduction or a clear trace through the code is sufficient. Distinguish what you observed from what you inferred.
   - **Why hold the merge?** Name the consequence for a user, operator, or system. Reproducing a behavior proves it exists, not that it is wrong or costly enough to block release.
3. Check the strongest alternative explanation: is this intentional, outside the supported baseline, or policy owned by another component? If a missing decision would change the verdict, ask the one question that resolves it. State the defect separately from any suggested fix; sometimes the right fix is to remove code.

**Verdict:** `Approve - no blockers found`, `Request changes` with only the findings that meet the bar above, or `Needs clarification` with the decision needed. State the scope reviewed and any material verification gap. Offer polish or design alternatives only when requested, separately from the verdict.

**Fix verification:** A returning reviewer checks accepted fixes against the original failure and looks for regressions introduced by the fix. Report which fixes were verified; this is not final approval.

**Final approval:** Only a fresh blind reviewer's first verdict on the entire current diff can grant final approval. Report the verdict and revision as reviewed. An approval reached after clarification or fix verification is not final approval; a non-approval is a result to act on, not a reason to poll new reviewers for a passing vote.
