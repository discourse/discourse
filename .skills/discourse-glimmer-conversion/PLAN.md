# Glimmer conversion campaign

Use [SKILL.md](SKILL.md) for each component. This plan covers selecting targets and
shipping campaign PRs. [PROGRESS.md](PROGRESS.md) records the PRs and the components they
cover.

## Setup

The skill lives on the `0-a-skill` branch, not on `main`. Keep it checked out in its own
worktree and run its scripts from there by full path. `rank-targets.py` and
`component-history.py` read `origin/main` through git, and `analyze.sh` takes `CORE_DIR`.
Do each conversion in a separate worktree branched from `origin/main`. Commit skill changes
on `0-a-skill` from an explicit list of the files you touched.

## Pick targets

Run `git fetch origin main`, then
`.skills/discourse-glimmer-conversion/scripts/rank-targets.py`. It reads
`origin/main` directly and prints the live counts and risk ranking. It excludes files in
open `glimmer-conversion` PRs, select-kit and its subclasses (see
[scope](SKILL.md#step-0-scope)), and subclasses that convert with a listed base. Use
`--list` for the full classic inventory. The ranking weighs lifecycle and element work,
mixins, subclasses, bindings, consumers, and size. Every pick still gets the
[preflight](SKILL.md#preflight).

- **`DEAD?`** means the search found no consumer. Confirm reachability before proposing
  deletion in a separate PR, as in #43390 and #43531.
- **`fields:`** flags possible caller overrides or shared state. Check
  [who reads or writes the value](references/data-flow.md#2-find-who-reads-it-back).
- **`2way:`** needs a data-flow decision. Keep these out of mixed batches.
- **`ts`** suggests a `.gts` result. Budget for a signature, TSDoc, and a ui-kit type test.
- **`BLOCKED`** entries need a dedicated PR or a decision. Remove an entry when its blocker
  is resolved.

`scripts/component-history.py` charts the classic and Glimmer counts over time.

## Batch and open a PR

Batch five independent conversions into one commit and one PR. Work through each component
individually. Give a conversion its own PR if it is a
[shared primitive](SKILL.md#step-0-scope), or needs a data-flow or plugin-API decision,
substantial test changes, or edits to a call site another member of the batch also changes.
A hierarchy converts together and counts as one member. Group ui-kit conversions when they
can share a TypeScript review.

Before every push, the first and each review round, run these on the final diff in order:

1. `/simplify` through the Skill tool, not agents you launch yourself, and apply its fixes.
2. A test cleanup pass that follows
   [Keep tests minimal](references/consumers-and-tests.md#keep-tests-minimal).
3. Before the first push, one independent review from a fresh agent that has the code but
   not your conclusions.

Before opening or updating a batch PR, re-run the external sweep for every member on the
final diff and lead the reply with the batch's breakages outside core, one per file with
its fix (see the [report](SKILL.md#report)). Offer to make those fixes in the external
repos. A fix that works on both the classic and the Glimmer base needs no compatibility pin.

When asked to ship, branch from `origin/main` to keep unrelated commits out. If carrying over
changes from another branch, first compare the target files with `origin/main` using
`git diff origin/main HEAD -- <paths>`. Stage only the conversion and its related edits.
Use `0-glimmer-batch-<n>` for a batch or `0-glimmer-<file-name>` for a single conversion.
`<n>` is one more than the highest batch number in
`gh pr list --state all --label glimmer-conversion --json headRefName`.

Use the same subject and body for the commit and the draft PR, without attribution trailers.

- Single conversion: `DEV: Convert <ComponentName> to a glimmer component`
- Single conversion with interface changes or a small local bug fix:
  `DEV: Modernize <ComponentName> component`
- Batch: `DEV: Convert <n> components to glimmer`

Start the body with the fixed opening and list class names grouped by origin. Put core
components on one bullet and each plugin's components on its own bullet, with the plugin
directory name in parentheses. After the list, add a short sentence for each interface
change or pre-existing bug fixed. Put external follow-ups and behavior differences in the
[user report](SKILL.md#report).

```markdown
Done with the help of our glimmer conversion skill.

* AdminReportTableRow, CategoriesAndLatestTopics, CategoriesAndTopTopics
* SubscriptionsCampaign, SubscriptionsCampaignSidebar (discourse-subscriptions)
```

With `branch`, `subject`, and `body_file` set to the chosen branch, subject, and body path:

```bash
git switch -c "$branch" origin/main
git add -- path/to/component.gjs path/to/related-edit.gjs
{ printf '%s\n\n' "$subject"; cat "$body_file"; } | git commit -F -
git push -u origin "$branch"
gh pr create --draft --base main --title "$subject" --body-file "$body_file" --label glimmer-conversion
```

## Handle review feedback

Add each round of fixes as a new commit on the PR branch; the PR is squashed on merge.

- Classify each finding against the classic behavior before acting. A regression gets a
  fix in the PR. A pre-existing bug follows the [rule in Convert](SKILL.md#convert): for a
  shared primitive that means a follow-up task or its own PR, not a fix that changes
  behavior for every caller.
- Fix a regression where it is narrowest. In a shared primitive, prefer the affected caller
  or an opt-in arg over new default behavior.
- After every fix to shared code, re-sweep all its callers and subclasses as for the
  conversion itself, and repeat the independent review. A fix for one caller is the usual
  source of the next finding.

## Record the PR

Append one top-level PR link to [PROGRESS.md](PROGRESS.md), with one nested bullet per
component. Use short, unambiguous paths such as `ui-kit/d-tap-tile` or
`plugins/discourse-assign/connectors/assigned-list`. Keep `connectors/` in connector paths
to distinguish them from components with the same name.

Log a fix outside core the same way, as `[owner/repo#N](url)` with the component it
follows. It goes under "Plugins, themes and tools outside core" for repos in the `discourse`
and `discourse-org` organizations, or under "Third-party repos". Also log follow-ups the
work needed, such as groundwork, CI fixes to land a fix, or fixes the skill's checks found,
with `(follow-up)` after the link. Keep PRs that were closed without merging, marked
`(closed)`: the log counts PRs opened. A PR that deleted a dead component instead of
converting it is marked `(removed as unused)`. A PR against a branch other than the default
names the branch, as in `(d-compat/2026.11)`. Combine suffixes with a comma.

A nested bullet is a component path, except under a `(follow-up)`, where it says what the PR
did. A fix outside core can land before its conversion, so its component may have no core
entry yet.
`scripts/component-history.py` shows the counts of PRs outside core.

Run `scripts/refresh-progress.py` after appending. A merged PR gets ☑️, an approved PR gets
✅, and other entries have no mark. The script leaves merged entries alone and rechecks the
rest. Commit the log with the skill, separately from the conversion.

## Next

1. Group ui-kit targets flagged `ts` for TypeScript review.
2. Convert the `edit-category-panel` factory and its panels together.
3. Convert `search-advanced-options`, now that its blockers have merged.
4. Convert the `user-fields` hierarchy and its seven subclasses after the callback redesign.
5. Handle blocked targets individually. Start with the `getTopicFooterButtons` receiver
   contract. Revisit `discourse-root` once the cause of the earlier revert is understood
   (`27408c7e14b` → `9408ea44617`).
6. Ship the external fixes from the conversion reports. One that works on both the classic
   and the Glimmer base can land before the conversion.
