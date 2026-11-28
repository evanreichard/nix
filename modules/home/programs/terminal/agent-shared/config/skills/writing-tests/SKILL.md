---
name: writing-tests
description: Use before adding tests for a feature, bug fix, or changed contract. Choose the smallest test that detects a distinct failure, extending existing coverage when possible.
---

# Writing tests

**What realistic bug would this test catch that the existing suite would miss?** Start with that answer, not a list of files or layers to test.

1. **Name the promise.** State the triggering condition, the observable outcome, and who relies on it. Look for existing assertions of that outcome across layers. If they already catch the bug, run them; zero new tests is a valid result.
2. **Choose where the failure is observable.** Test a calculation directly, a rollback against disposable storage, and a user interaction through the component or client. Use an end-to-end test when the wiring between parts is itself at risk. A mock can simulate a dependency's response; it cannot prove the dependency behaved correctly.
3. **Write the smallest readable case.** Extend an existing test when the trigger and outcome belong to the same scenario. Give distinct failures separate cases. Add a platform, role, or input variant only when it could fail for a different reason. If setup recreates much of the application, reconsider the boundary before extracting another helper.
4. **Check the whole change before adding another suite.** If test setup starts modeling unrelated parts of the app, variants keep multiplying, or gross test additions exceed implementation additions, pause. Count fixtures, helpers, and delegated work since the branch baseline. Look for a smaller existing test that can catch the same fault. Keep the larger test only if you can name what the smaller one would miss. A ratio triggers this check; it is not a reason to delete unique protection.
5. **Show that it detects the fault.** For a regression, run the test against the unfixed behavior when practical. For new behavior, try a representative incorrect implementation in isolation. Check that the intended assertion fails, not just setup or compilation, then run the correct implementation and affected suite. Say what was actually verified.

**Example:** A rejected edit has two promises: storage is unchanged, and the user keeps their draft. Read the stored record after rejection to prove the first; inspect the form to prove the second. Repeating the storage assertion against a browser mock adds no evidence.
