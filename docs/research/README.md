# Research journal

We track how [the goals](../goals.md) translate into application signatures and safe edits. Each entry records what changed our understanding, including failed hypotheses. A fixture result alone does not establish a change in a released version.

## Entries

### 2026

- [December](2026-12/) · [17 — When can we trust the result of `params.permit`?](2026-12/17.md)
- [December](2026-12/) · [18 — Which overrides can their own body type?](2026-12/18.md)
- [December](2026-12/) · [19 — How should derived library signatures rest on each other?](2026-12/19.md)

## How to add an entry

Use the date of the observation in Japan (JST). Create `YYYY-MM/DD.md` on the first finding of the day. Append later findings under separate headings in the same file. Add a month link here on its first entry. Link follow-ups to the earlier experiment and keep the original observation intact.

Start with the decision and the evidence that changed it. Include enough detail to repeat the comparison. Use the following outline for each question.

```markdown
## Question

**Hypothesis.** What would we expect, and under which assumptions?

**Experiment.** Identify the revision, input, settings and control.

**Result.** Give the unit, denominator, before and after, and missing observations.

**Counterexample.** What would invalidate the inference?

**Decision and next test.** What can we safely use, and what is still open?
```

Distinguish fixture experiments, conditional proofs and application measurements. Count newly typed positions and regressions separately. Record false findings and incorrect edits separately. Keep missing data visible and use synthetic examples for application code.
