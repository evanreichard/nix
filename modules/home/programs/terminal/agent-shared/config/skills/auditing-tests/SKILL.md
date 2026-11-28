---
name: auditing-tests
description: Use to trim an existing suite, evaluate failing tests after a redesign, or investigate tests that pass without catching bugs. Identify what each test uniquely protects before changing it.
---

# Auditing tests

**If this test disappeared, what realistic regression could ship undetected?** Audit one workflow across layers, not one directory in isolation. For a review-only request, report the proposed changes without editing.

1. **Establish what must still hold.** Use supported behavior, incidents and the intended design as evidence. An old assertion is not itself a requirement. Start with a workflow that is slow, flaky, expensive to update, or heavy on fixtures. Size is a way to prioritize inspection, not grounds for deletion.
2. **Compare failure modes.** For each candidate, identify the trigger, the outcome it actually observes, and where else that outcome is tested. Include passing tests. Distinguish duplicate assertions from distinct promises: an error response is not proof that a write rolled back. Flakiness alone says nothing about a test's value.
3. **Decide its disposition.** **Preserve** unique protection. **Adapt** a useful test coupled to retired internals. **Replace** it at a boundary that can observe the failure more reliably. **Remove** it when another named test covers it or the requirement was retired. **Investigate** if the contract is unclear; resolve that before deletion. Consolidate setup only when it makes the remaining cases easier to read.
4. **Challenge significant cuts.** Omit the candidate in a disposable checkout, reintroduce a known fault (or use a mutation runner), and run the retained tests. Inspect which assertion fails. If none does, preserve the protection, write a replacement, or explicitly agree to drop it. One detected fault establishes overlap for that fault, not equivalence of entire test files.
5. **Apply and report.** Remove orphaned fixtures and helpers, then run the affected suite on the correct implementation. For each meaningful cut, report **removed case → surviving test or coverage lost**. Group unchanged tests. For a size or speed audit, compare against the same baseline and include helpers, fixtures, gross lines added/removed, or runtime as appropriate. Don't claim a percentage of possible bugs from those numbers.
