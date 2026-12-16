# AI suggestions in the Discourse review queue

**Feature specification · Discourse AI → Review queue**

A moderator opening the queue should be able to answer three questions: *Has AI looked at this? What does it recommend? What will happen if I accept?* In particular, staff should be able to approve a batch of legitimate contributions without selecting a single penalty. AI never moderates on its own.

## Moderator experience

Keep the native `/review` list, filters, cards, timelines, claims, action menus and `/review/:id` detail. Extend the existing **AI suggestions** tab at `/review/bulk`; do not introduce a parallel queue. The example browser, sample data, timers, role switcher and reset controls in the prototype are not product features.

1. On the pending queue and AI suggestions tab, show a compact **AI scanned 38 of 50** indicator with progress and clickable counts for **Not spam**, **Spam**, **Other actions**, **Uncertain** and **Waiting**. Coverage is for all pending items the viewer can see, not just the loaded page. Scanned = total − waiting. Count each item once. Hide an empty Other actions filter when not selected.
2. Selecting a count filters the list; selecting it again clears that outcome. Make the existing **Reason** filter easy to find, searchable, and composable with the outcome. Keep the active reason and outcome when going to AI suggestions. With a reason selected, label the counts as filtered and keep the overall progress global. Support clearing filters, empty states, pagination and browser navigation. Never show a pending assessment as current on a resolved item.
3. In the existing action area show the verdict, confidence and exact action, or an explanation for no action. Write **Approve user** rather than just **No** for a suspect account. Prefer highlighting the existing action over duplicating it. Reuse normal review action handling, including any confirmation, required inputs or modal. All manual choices remain available as before.
4. Show **Waiting** for an unscanned item, **Uncertain** for an assessment without a safe recommendation, and **Action uncertain** when spam is clear but the response is not. Show the two confidence values separately when relevant. A refusal is “No conclusion”, not 0% confidence. Include an admin link to edit AI instructions from uncertain items and the summary.
5. Use translated, sentence-case labels, keyboard-operable controls and non-color status cues. Keep the native responsive layout at phone and desktop widths. If the feature is off, the ordinary review UI and actions are unchanged.

## How to decide

Use the existing review queue decision model, credit allocation and minimum confidence (default **0.90**, inclusive). The reason for review determines the question. The incoming flag, typing speed or a previous classifier’s score is evidence, not the answer.

- **Reply context:** For queued and published replies in public topics, the model may receive excerpts of the direct parent and topic opener. AI request logs can retain these excerpts under the site’s audit retention settings. See [adaptive context](review-queue-adaptive-context.md) for visibility and token limits.
- **Spam-specific reviews:** ask a yes/no spam question and an available-action choice in **one** decision request. Include the actual subject, review reasons and applicable action descriptions. Keep reports and user content separate from trusted instructions. A suspect account is `ReviewableUser` with `suspect_user`, not a member-reported `ReviewableFlaggedProfile`. Use the current report cycle for profile reports.
- **Other reviews:** keep the action-choice path where the model has enough evidence. Do not use a spam verdict to resolve an unrelated approval, a mixed-purpose report, identity verification, legal question or tool authorization. If the evidence is insufficient or separate verification is required, leave it to a human.
- **Store evidence separately:** retain the probability of spam, proposed action and its confidence, as applicable. Keep a completed abstention distinguishable from a missing assessment. A threshold change must be reflected without another provider call. Do not infer a spam probability for existing action-only rows or treat a weak penalty choice as evidence of innocence.

For spam probability `p` and threshold `t`, use unrounded values. A tie is inconclusive even at a low threshold. Compare the negative boundary so that `p = 0.10` passes at `t = 0.90`.

| Outcome | Rule | What staff can do |
| --- | --- | --- |
| Not spam | Negative verdict wins, `1 − p ≥ t`, and a safe resolution exists for this reason | Approve the account, post or topic, dismiss a profile report, or disagree and keep/restore content. No separate penalty threshold applies. |
| Spam | Positive verdict wins, `p ≥ t`, and a consistent intervention independently meets `t` | Review the specific proposed action. A spam verdict alone never selects a penalty. |
| Other actions | A non-spam decision has a valid action with confidence ≥ `t` | Review that action in its own terms. |
| Uncertain | Weak, missing, conflicting or refused evidence, no safe mapping, or no supported action | Show why; no suggested action. For example: “Spam · 98.2% confident. Action uncertain · 64%.” |
| Waiting | No completed assessment yet | Explain that it has not been scanned. Do not suggest approval or rejection. |

Only map a negative verdict to an **explicitly allowed action identifier** for this type and reason, never to a translated label, the first action, or Ignore. Check the current action set again for the viewing moderator. A permission, claim or input restriction is a blocker, not model uncertainty. Do not expose restricted actions or present a blocked row as executable. Counts describe assessments, not the number a moderator can execute in bulk.

## AI suggestions and bulk safety

- Include all five outcomes, not just actionable rows. Show the user (including the target of an account review), item link, reason, excerpt, assessment, proposed effect and any blocker. Link to individual review for waiting, uncertain and blocked rows. Use the actual stored reason and only show timing or other details when available.
- Start unchecked. Select all applies only to eligible rows on the displayed page. Changing filters cannot leave hidden selections. No bulk action for waiting, uncertain, private conversations, missing permissions, unmet claims, required input, client-only actions, custom modals or required DSA classification.
- Confirm the exact selected actions grouped by effect and affected users. Distinguish approval-only batches from destructive ones. Explain email/IP blocking when applicable. Show when approval or restoration also lifts an associated automatic silence, both on the item and before confirming the batch. Do not infer that effect from fast typing alone or promise to remove an unrelated silence.
- Apply through the existing review action endpoint as the current moderator with the item version, suggestion ID and displayed silence effect. Recheck the suggestion and effect on submission. **Agree and edit** deliberately replaces the assessed text; let the native composer verify the saved revision. Respect Guardian, claims, confirmations and conflict handling. Report partial failures and refresh counts; never reapply a successful action when retrying a failure.

## Scanning and community instructions

- Keep the existing feature switch and model selector. Enabling with a usable model must pick up **the entire pending backlog**, including items older than activation. New items are evaluated after their reasons are committed. In particular, creation of a suspect-user review must not race insertion of its `suspect_user` score.
- Reuse bounded background batches, the credit checks and the consecutive-error cutoff. Allow admins to **Scan remaining** and pause the backlog without applying any actions. A pause stops further backlog work, not a request already in flight. Refresh progress while work is outstanding. Explain missing configuration or unavailable credits instead of implying that a scan is running.
- Do not repeatedly charge for completed refusals or low-confidence results. Avoid duplicate work across scheduled and requested scans. Leave transient failures retryable. Check pending state and version before persisting; discard stale results and invalidate outdated assessments on a new review cycle, content edit or flag change, even when suggestions are disabled. Never advance the core review version just to invalidate an assessment.
- In the existing **Discourse AI → Review queue** feature editor, add an optional, admin-only **Custom instructions** multiline setting (maximum 2,000 characters) beside the existing confidence setting. Explain that the same minimum applies to either verdict and independently to a penalty. Example guidance: “Members often paste translated drafts. Fast typing alone is not spam. Check for unsolicited promotion.”
- Save instructions for future scans of all supported types. Offer an explicit **Re-scan uncertain items** option with a count, scoped to pending uncertain assessments, not confident suggestions, resolved items or the waiting backlog. Saving alone must not trigger a paid full re-scan. Make clear that re-scanning uses the model and never applies moderation. Record whether custom instructions were used; do not expose the text to non-admins. A preview may show an existing assessment or a changed cutoff, never a fabricated model response.

## Integration boundaries

Extend `Jobs::SuggestReviewableAction`, `AiReviewableSuggestion`, `Jobs::ReviewableSuggestionsBackfill`, the existing suggestion serializer/controller and plugin outlets. Keep policy shared between list filtering, summary, cards and bulk. Prefer existing plugin extension points; any necessary core hook must be generic. Keep the current staff-only boundary for AI surfaces and admin-only authorization for settings and scan controls, including direct HTTP requests. No change to category moderators’ ordinary review permissions.

Scope counts and rows with the same `Reviewable.list_for` visibility rules. Apply filters **before** pagination, including beyond the old 100-row window. Avoid loading the entire queue or fetching actions per item just to count. Preload page associations. Preserve existing installations with additive data changes and safe handling of legacy rows. Do not require optional plugins to be installed or send additional private context just to populate a column.

## Acceptance matrix

These are the prototype’s **49 scenarios** across **11 reviewable types**, not 49 new database reasons. Several sources produce identical scores. Use actual review metadata; never guess the producer or add fake filter options. Optional integrations use native actions when present and a manual fallback when a safe decision cannot be made.

| Family | Scenarios | Expected behavior |
| --- | --- | --- |
| Automated and reported spam (11) | Fast typing, suspect profile, AI spam detection, member spam flag, profile spam flag, chat spam flag, repeated links, workflow spam, AI triage spam, agent spam, email spam header | Two-way evaluation when the active reason is unambiguously spam-related. Distinguish account approval from a profile flag. |
| Other detection (7) | Suspected sockpuppets, automation word match, first-post pattern, watched word silence, watched word approval, watched word flag, email authentication | Respect the actual gate. A shared network is not proof of abuse. DMARC failure needs verification. Distinguish silence from ordinary word approval. |
| Approval (8) | First posts, group approval, new topic approval, category approval, staged user, embedded media, account approval, invite only | Action choice or manual verification, not automatic clearance from a negative spam verdict. |
| Community reports (10) | Inappropriate, off-topic, something else, potentially illegal, staff-queued post, private message, multiple reports, custom flag, whole topic, profile report | Preserve scope and current reasons, input requirements, privacy and legal review. Multiple identical spam reports can still use the spam path. |
| Published content and routing (5) | Review every post, workflow post, workflow user, AI triage, AI agent flag | Assess the underlying review, not the routing mechanism. |
| Chat and plugin reviews (8) | Chat report, staff-queued chat, chat direct message, AI post classifier, AI chat classifier, AI tool approval, Post Voting comment, Live participant | Respect plugin-provided actions. Never treat the upstream classifier as the action score or approve tool use based on a spam check. |

### Fast-typing regression set

At `t = 0.90`, these are **canned** outcomes, not claims about model accuracy. Use real queue objects with the fast-typing reason. Times are illustrative, not a new threshold.

| Time | Example | Evidence | Expected result |
| --- | --- | --- | --- |
| 0.8 s | Pasted repair instructions | 97.8% not spam | Approve post; note associated unsilence if applicable |
| 0.4 s | Bulk backlink ad | 99.6% spam and high-confidence permitted penalty | Spam; show that penalty and its effects |
| 1.1 s | Local tool library recommendation | 79% not spam | Uncertain; manual review |
| 0.6 s | Commercial offer on topic | 98.2% spam, 64% penalty | Action uncertain; never selectable |
| 1.6 s | Translated checklist | No result | Waiting; can still review manually |
| 2.4 s | Short helpful reply | Exactly 90% not spam | Approve post |

### Release checks

- With the six cases above, the summary reads **5 of 6 scanned**, **2 not spam**, **1 spam**, **2 uncertain**, **1 waiting**. Filter to Not spam and approve both replies without selecting the ad. The two uncertain and one waiting items remain pending.
- Test both sides of each confidence boundary, refusal, conflicting action, missing target, legacy data, lowered/raised threshold, unavailable viewer action, duplicate jobs, reopening and a version change during inference. Use canned decisions and assert one request per assessment.
- Test first enable beyond one batch, depleted credits, pause/resume, authorized and unauthorized scan requests, changed instructions and uncertain-only re-scan. Verify that no scan changes moderation state.
- Test staff visibility, non-staff denial, private and claimed items, blocked input, count/filter agreement beyond one page, disabled state, confirmation effects and partial failures. Exercise the native list, detail, bulk and settings flows on narrow and wide screens. Run focused RSpec and QUnit suites and lint changed files.
