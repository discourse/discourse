# suggested-edits

Allows community members to suggest edits to first posts in configured categories or tags. Designated reviewers can accept, reject, or cherry-pick individual changes before applying them to the post.

## How it works

**Suggesting an edit** — Members of the configured suggest group see a "Suggest an edit to this post" button on eligible first posts. Clicking it opens the composer pre-filled with the original post content. After making changes (and optionally providing a reason), the user submits the suggestion. The plugin extracts individual change hunks automatically.

**Reviewing suggestions** — Reviewers (members of the review group, admins, or the post author) see a banner and badge indicating pending suggestions. Opening the review modal shows the whole post with every change marked in place, and a bar that steps through them. Other views show the changes separately, inline, side by side or as source. Reviewers can accept or reject changes individually, then apply the accepted set or dismiss the suggestion entirely. Members of the review group can also reword a change before applying it. Post authors can do so only while they are allowed to edit the post themselves, and once that window closes they can't approve a suggestion they made on their own post either. An edit applied as suggested is attributed to the suggester. A reworded one is attributed to the reviewer, with the suggester named in the edit reason.

**Revising / withdrawing** — A suggestion author can revise their pending suggestion or withdraw it before a reviewer acts on it.

**Staleness** — If the post is edited after a suggestion is created, the suggestion is marked stale and cannot be applied. A suggestion is also refused if the post changed while the composer was open.

## Configuration

The plugin ships with Discourse. Turn on `suggested_edits_enabled` under Admin > Upcoming changes, then follow the settings links on its card to include at least one category or tag. Admins and moderators can suggest edits in those topics. Add other groups to let their members suggest edits too.

| Setting | Description | Default |
|---|---|---|
| `suggested_edits_enabled` | Master toggle | `false` |
| `suggested_edits_suggest_groups` | Groups whose members can suggest edits | Admins and moderators (required) |
| `suggested_edits_review_groups` | Groups whose members can review/apply edits (post authors can always review) | — |
| `suggested_edits_included_categories` | Categories where suggesting is available | — |
| `suggested_edits_included_tags` | Tags where suggesting is available (OR with categories) | — |
| `suggested_edits_max_creates_per_minute` | Rate limit for creating suggestions | `5` |
| `suggested_edits_max_revisions_per_minute` | Rate limit for revising suggestions | `10` |
| `suggested_edits_silent_accept` | Do not bump topics when suggested edits are accepted | `false` |

## Finding suggestions

`with:suggested-edits` works in search and in topic list filters. Reviewers see every topic with a pending suggestion, and post authors see their own.

## Constraints

- Only first posts are eligible for suggestions, and not in archived topics.
- Silenced users can't suggest, revise or apply edits.
- In slow mode topics, only staff can apply suggestions once the post's grace period is over, unless `slow_mode_prevents_editing` is off.
- A user can have at most one pending suggestion per post.
- The suggested text must differ from the original and respect the `min_first_post_length` site setting.
