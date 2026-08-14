# Completion report (Worker → Reviewer)

Copy this block when reporting milestone completion via `send_message`.

```
✅ Mx.y completed → commit <hash>

📦 變更 / Changes (N files):
1. <file 1>: <key change>
2. <file 2>: <key change>
3. PROGRESS.md (Mx.y → [x] + 「註」)
4. docs/session-logs/<date>/sessionN/Mx.y-sessionN.md (atomic log)

🎯 實作要點 / Implementation notes:
- <design decision 1: e.g. "chose Redis cache over in-memory Map because session data must survive process restarts">
- <design decision 2>

✅ 驗收條件對照 / Acceptance criteria:
- 「<criterion 1>」→ <outcome>
- 「<criterion 2>」→ <outcome>

🔍 規則合規 / Rule compliance:
- Build 0 error ✓
- Commit message format ✓ (`Mx.y: ...`)
- Committed to `worker/<id>` branch (not session branch or main) ✓
- Didn't touch <other sessions' regions> ✓
- PROGRESS.md updated ✓
- Atomic log written ✓

🤖 Auto-pass criteria check (if dispatch included):
- [ ] Build 0 error
- [ ] Changed files match dispatched scope (PROGRESS.md + atomic log always allowed)
- [ ] Commit message regex match
- [ ] Atomic log written
(If all four ✓: I'll proceed assuming auto-pass; please send fail message if you disagree.)

⏸ 本 milestone 期間開的 decision (if any):
- D-2026-08-14-02 (reversible) → 已依 default A 自走，未停工；user 可翻案
- D-2026-08-14-01 (irreversible) → status open，M2.1 已標 blocked_on，**等裁決**

🔍 踩坑 / Pitfalls hit (if any):
- [[env-var-shadow]] — hit this one; updated the pitfall entry with my workaround.

📝 Daily summary status:
- [ ] session-N.md written (if this is my last milestone — Reviewer will block cleanup until this exists)
- [ ] Not my last milestone — will write at session close

待 review.
```

## Fields explained

- **驗收條件對照**: copy the criteria from the dispatch message verbatim; map each to "達成 (met)" / "部分達成 (partial)" / "未達成 (failed)" + brief reason if partial/failed.
- **規則合規**: explicit checkbox audit. Catching a missed rule yourself is much cheaper than Reviewer catching it.
- **踩坑**: link to `docs/pitfalls/<slug>.md` entries via wikilink. If you created a new pitfall entry, mention "new pitfall entry created" so Reviewer knows.
- **本 milestone 期間開的 decision**: list every entry you added to `DECISIONS.yml` while working, both the ones you auto-applied and the ones still open. Reversible ones matter too — the user only gets a chance to overturn a default they were told about, and the revert window is counted from when it was applied. Omit the section if you opened none.
- **Auto-pass check**: only fill in if the dispatch included auto-pass criteria. Honest reporting; lying here destroys the value of the mechanism.
