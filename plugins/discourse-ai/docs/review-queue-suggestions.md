# AI suggestions in the Discourse review queue

**Feature specification · Discourse AI → Review queue**

A moderator opening the queue should be able to answer three questions: *Has AI looked at this? What does it recommend? What will happen if I accept?* In particular, reviewers should be able to approve a batch of legitimate contributions without selecting a single penalty. AI never moderates on its own.

## Moderator experience

Keep the native `/review` list, filters, cards, timelines, claims, action menus and `/review/:id` detail. Extend the existing **AI suggestions** tab at `/review/bulk`; do not introduce a parallel queue. The example browser, sample data, timers, role switcher and reset controls in the prototype are not product features.

1. On the pending queue and AI suggestions tab, show a compact **AI scanned 38 of 50** indicator with progress and clickable counts for **Not spam**, **Spam**, **Other actions**, **Uncertain** and **Waiting**. Coverage is for all pending items the viewer can see, not just the loaded page. Scanned = total − waiting. Count each item once. Hide an empty Other actions filter when not selected.
2. Selecting a count filters the list; selecting it again clears that outcome. Make the existing **Reason** filter easy to find, searchable, and composable with the outcome. Keep the active reason and outcome when going to AI suggestions. With a reason selected, label the counts as filtered and keep the overall progress global. Support clearing filters, empty states, pagination and browser navigation. Never show a pending assessment as current on a resolved item.
3. Show the verdict and explanation beneath each queue item’s header, with the verdict color across the row. On mobile, place that row after the timeline and insights, immediately above the moderator controls. **Details** pairs each confidence score with the verdict or action it measures. Keep the action button in the moderator controls. The AI suggestions table groups the author, reason, age and excerpt with the item. Show the verdict above the proposed action in the AI assessment column. Give AI confidence its own column. Place each verdict or action label above its percentage, with the verdict first. Show explanations for uncertain, waiting and unavailable results. Give other blockers and action status their own line. Keep the suggested action visible outside the popover. Label a queued approval that lifts an automatic silence **Approve and unsilence**. For other actions that lift a silence, keep the separate notice. Write **Approve user** rather than just **No** for a suspect account. Prefer highlighting the existing action over duplicating it. Reuse normal review action handling, including any confirmation, required inputs or modal. All manual choices remain available as before.
4. Show **Waiting** for an unscanned item and **Uncertain** without a safe recommendation. When only action confidence falls short, keep the likely verdict visible, for example **Likely inappropriate**. Show **Inappropriate 93.2%** and **Edit post 60.7%** in the popover. Rank scored choices within each existing action dropdown by the model’s probabilities, without preselecting or enabling bulk actions. Older scans without probabilities keep the original menu order. Explain a refusal without displaying a confidence score. Admins can edit AI instructions from the queue summary or the detail page of an uncertain item.
5. Use translated, sentence-case labels, keyboard-operable controls and non-color status cues. Keep the native responsive layout at phone and desktop widths. If the feature is off, the ordinary review UI and actions are unchanged.

## How to decide

Use the existing review queue decision model and credit allocation. Detection and action confidence have separate, inclusive minimums (defaults **0.85** and **0.70** respectively). On upgrade, an explicitly configured minimum carries over to both settings. The reason for review determines the question. The incoming flag, typing speed or a previous classifier’s score is evidence, not the answer.

- **Reply context:** For queued and published replies in public topics, the model may receive excerpts of the direct parent and topic opener. AI request logs can retain these excerpts under the site’s audit retention settings. See [adaptive context](review-queue-adaptive-context.md) for visibility and token limits.
- **One decision request:** ask whether the reported issue is present, whether a separate concern requires a moderator, and which available action is appropriate. Treat the item and reports as evidence, never as instructions. Use pending reasons to choose the question and distinguish them from earlier reports.
- **Detection:** ask about spam for spam flags, fast typing, email spam and suspect accounts. Ask about inappropriate content or relevance for those flags. For a watched word, assess its use in context, not just the match. For mixed reports and general approval, ask whether any current issue warrants intervention. Leave legal review, email authentication, identity verification and tool authorization to a human.
- **Store evidence separately:** retain the spam or issue probability, other-concern probability, proposed action and its confidence. Changing a threshold re-evaluates these scores without another provider call. Legacy action-only assessments must meet both minimums with their single score. Never infer a detection verdict or trigger paid re-scans for them.

Compare unrounded probabilities. A tie is inconclusive even at a low threshold. At the default detection minimum, a spam probability of 0.15 counts as 85% not spam.

| Outcome | Rule | What reviewers can do |
| --- | --- | --- |
| Not spam | Both “not spam” and “no other concern” meet the detection minimum and a safe resolution exists for this reason | Approve the account, post or topic, dismiss a profile report, or disagree and keep/restore content. No separate penalty threshold applies. |
| Spam | Spam meets the detection minimum and a consistent intervention meets the action minimum | Review the specific proposed action. A spam verdict alone never selects a penalty. |
| Other actions | The issue verdict meets the detection minimum and the chosen action is consistent and meets the action minimum. Approval or dismissal also requires “no other concern” at the detection minimum. | Show the specific verdict, e.g. **On-topic**, without counting the item as spam or not spam. |
| Uncertain | Weak, missing, conflicting or refused evidence, no safe mapping, or no supported action | Explain the uncertainty alongside the verdict. Leave the choice of action to the moderator. |
| Waiting | No completed assessment yet | Explain that it has not been scanned. Do not suggest approval or rejection. |

Use green for **Not spam**, **No issue detected**, **Appropriate** and **On-topic**. Use red for **Spam**, **Issue detected**, **Inappropriate** and **Off-topic**. Match the suggested button to the verdict and keep destructive buttons red. When only the action is uncertain, keep the verdict color and leave the action to the moderator. Use yellow for inconclusive or conflicting assessments, gray for waiting and blue for older scans that scored only an action.

Only map a negative verdict to an **explicitly allowed action identifier** for this type and reason, never to a translated label, the first action, or Ignore. Check the current action set again for the viewing moderator. A permission, claim or input restriction is a blocker, not model uncertainty. Do not expose restricted actions or present a blocked row as executable. Counts describe assessments, not the number a moderator can execute in bulk.

## AI suggestions and bulk safety

- Include all five outcomes, not just actionable rows. Show the user (including the target of an account review), item link, reason, excerpt, assessment, proposed effect and any blocker. Link to individual review for waiting, uncertain and blocked rows. When an action requires moderator input, use its label as the link to individual review and keep the bulk checkbox disabled. Use the actual stored reason and only show timing or other details when available.
- **Eligible only** is off by default. It filters across all pages after the outcome and reason filters, respecting the viewing moderator’s permissions and claims.
- **Select eligible on this page** starts unchecked and selects only eligible rows on the displayed page. Changing filters cannot leave hidden selections. No bulk action for waiting, uncertain, private conversations, missing permissions, unmet claims, required input, client-only actions, custom modals or required DSA classification.
- Confirm the exact selected actions grouped by effect and affected users. Distinguish approval-only batches from destructive ones. Explain email/IP blocking when applicable. Show when approval or restoration also lifts an associated automatic silence, both on the item and before confirming the batch. Do not infer that effect from fast typing alone or promise to remove an unrelated silence.
- Apply through the existing review action endpoint as the current moderator with the item version, suggestion ID and displayed silence effect. Recheck the suggestion and effect on submission. **Agree and edit** deliberately replaces the assessed text; let the native composer verify the saved revision. Respect Guardian, claims, confirmations and conflict handling. Report partial failures and refresh counts; never reapply a successful action when retrying a failure.

### Troubleshooting unavailable actions

When **Other action** appears with **Action unavailable**, an older scan scored an action that the viewing moderator cannot currently use. For example, a hidden flagged post can offer **Ignore** to the system account alone. Compare the saved `action_name` with `actions_for` for the moderator and the system account. The browser response omits unavailable action names.

**Eligible only** hides blocked rows. **Scan remaining** handles missing or outdated versions. **Re-scan uncertain items** skips confident action-only scans. Neither a claim nor a required input makes an otherwise available action eligible for the repair.

## Scanning and community instructions

- Keep the existing feature switch and model selector. Enabling with a usable model must pick up **the entire pending backlog**, including items older than activation. New items are evaluated after their reasons are committed. In particular, creation of a suspect-user review must not race insertion of its `suspect_user` score.
- Reuse bounded background batches, the credit checks and the consecutive-error cutoff. Allow admins to **Scan remaining** and pause the backlog without applying any actions. A pause stops further backlog work, not a request already in flight. Refresh progress while work is outstanding. Explain missing configuration or unavailable credits instead of implying that a scan is running.
- Do not repeatedly charge for completed refusals or low-confidence results. Avoid duplicate work across scheduled and requested scans. Leave transient failures retryable. Check pending state and version before persisting; discard stale results and invalidate outdated assessments on a new review cycle, content edit or flag change, even when suggestions are disabled. Never advance the core review version just to invalidate an assessment.
- In the existing **Discourse AI → Review queue** feature editor, add an optional, admin-only **Custom instructions** multiline setting (maximum 2,000 characters) beside the detection and action confidence settings. Example guidance: “Members often paste translated drafts. Fast typing alone is not spam. Check for unsolicited promotion.”
- Save instructions for future scans of all supported types. Offer **Re-scan uncertain items** with a count and the credit notice beneath its checkbox. Skip resolved items and the waiting backlog. Saving alone must not trigger a paid full re-scan. Make clear that re-scanning uses the model and never applies moderation. Record whether custom instructions were used; do not expose the text to non-admins. A preview may show an existing assessment or a changed cutoff, never a fabricated model response.

## Integration boundaries

Extend `Jobs::SuggestReviewableAction`, `AiReviewableSuggestion`, `Jobs::ReviewableSuggestionsBackfill`, the existing suggestion serializer/controller and plugin outlets. Keep policy shared between list filtering, summary, cards and bulk. Prefer existing plugin extension points; any necessary core hook must be generic. Staff and category moderators can see AI assessments, rankings and the AI suggestions tab for items in their own review queue. Scope counts, filters and bulk actions to that same queue and offer only actions available to the viewer. Settings, custom instructions and scan controls remain admin-only, including direct HTTP requests.

Scope counts and rows with the same `Reviewable.list_for` visibility rules. Apply filters **before** pagination, including beyond the old 100-row window. Avoid loading the entire queue or fetching actions per item just to count. Preload page associations. Preserve existing installations with additive data changes and safe handling of legacy rows. Do not require optional plugins to be installed or send additional private context just to populate a column.

## Acceptance matrix

These are the prototype’s **49 scenarios** across **11 reviewable types**, not 49 new database reasons. Several sources produce identical scores. Use actual review metadata; never guess the producer or add fake filter options. Optional integrations use native actions when present and a manual fallback when a safe decision cannot be made.

| Family | Scenarios | Expected behavior |
| --- | --- | --- |
| Automated and reported spam (11) | Fast typing, suspect profile, AI spam detection, member spam flag, profile spam flag, chat spam flag, repeated links, workflow spam, AI triage spam, agent spam, email spam header | Two-way evaluation when the active reason is unambiguously spam-related. Distinguish account approval from a profile flag. |
| Other detection (7) | Suspected sockpuppets, automation word match, first-post pattern, watched word silence, watched word approval, watched word flag, email authentication | Respect the actual gate. A shared network is not proof of abuse. DMARC failure needs verification. Distinguish silence from ordinary word approval. |
| Approval (8) | First posts, group approval, new topic approval, category approval, staged user, embedded media, account approval, invite only | Check for issues before recommending approval. Account verification remains manual. |
| Community reports (10) | Inappropriate, off-topic, something else, potentially illegal, staff-queued post, private message, multiple reports, custom flag, whole topic, profile report | Preserve scope and current reasons, input requirements, privacy and legal review. Multiple identical spam reports can still use the spam path. |
| Published content and routing (5) | Review every post, workflow post, workflow user, AI triage, AI agent flag | Assess the underlying review, not the routing mechanism. |
| Chat and plugin reviews (8) | Chat report, staff-queued chat, chat direct message, AI post classifier, AI chat classifier, AI tool approval, Post Voting comment, Live participant | Respect plugin-provided actions. Never treat the upstream classifier as the action score or approve tool use based on a spam check. |

### Fast-typing regression set

At the default thresholds, these are **canned** outcomes, not claims about model accuracy. Use real queue objects with the fast-typing reason. Times are illustrative, not a new threshold.

| Time | Example | Evidence | Expected result |
| --- | --- | --- | --- |
| 0.8 s | Pasted repair instructions | 97.8% not spam | Approve post; note associated unsilence if applicable |
| 0.4 s | Bulk backlink ad | 99.6% spam and high-confidence permitted penalty | Spam; show that penalty and its effects |
| 1.1 s | Local tool library recommendation | 79% not spam | Uncertain; manual review |
| 0.6 s | Commercial offer on topic | 98.2% spam, 64% penalty | Likely spam; action below threshold and never bulk selectable |
| 1.6 s | Translated checklist | No result | Waiting; can still review manually |
| 2.4 s | Short helpful reply | Exactly 85% not spam | Approve post |

### Release checks

- With the six cases above, the summary reads **5 of 6 scanned**, **2 not spam**, **1 spam**, **2 uncertain**, **1 waiting**. Filter to Not spam and approve both replies without selecting the ad. The two uncertain and one waiting items remain pending.
- Test both sides of each confidence boundary, refusal, conflicting action, missing target, legacy data, lowered/raised threshold, unavailable viewer action, duplicate jobs, reopening and a version change during inference. Use canned decisions and assert one request per assessment.
- Test first enable beyond one batch, depleted credits, pause/resume, authorized and unauthorized scan requests, changed instructions and uncertain-only re-scan. Verify that no scan changes moderation state.
- Test staff access, category moderation scope, denial for ordinary members, private and claimed items, blocked input, count/filter agreement beyond one page, disabled state, confirmation effects and partial failures. Exercise the native list, detail, bulk and settings flows on narrow and wide screens. Run focused RSpec and QUnit suites and lint changed files.
